param(
    [ValidateSet("run_pack01")][string]$Task = "run_pack01"
)
$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Utf8NoBom([string]$Path, [string]$Content) {
    $parent = Split-Path -Parent $Path
    if ($parent -and !(Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Get-LowerSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

$project = Split-Path -Parent $PSScriptRoot
$run = Join-Path $project 'runs\pack01'
$ev = Join-Path $project 'evidence\pack01'
$tmpDir = Join-Path $run 'tmp'
$recDir = Join-Path $run 'recover'

$comsol = $env:P1_COMSOL_ROOT
$case = Get-Content -LiteralPath "$project\specs\resolved.json" -Raw -Encoding UTF8 | ConvertFrom-Json
if (Test-Path -LiteralPath $run) { throw 'Fresh case directory required' }
if($project -match "[\s']"){throw 'Use a new folder without spaces or apostrophes'}
$serverExe = "$comsol/bin/win64/comsolmphserver.exe"
$matlab = $env:P1_MATLAB_EXE

if (!(Test-Path -LiteralPath $serverExe)) { throw "COMSOL server binary not found: $serverExe" }
if (!(Test-Path -LiteralPath $matlab)) { throw "MATLAB binary not found: $matlab" }

New-Item -ItemType Directory -Path $run, $ev, $tmpDir, $recDir -Force | Out-Null

# Session-local temp isolation inside the run directory (no global/system changes)
$env:TMP = $tmpDir
$env:TEMP = $tmpDir
$env:COMSOL_TMPDIR = $tmpDir

$preServers = @(Get-Process -Name 'comsolmphserver' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
$preMatlabs = @(Get-Process -Name 'MATLAB' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)

$tag = $env:P1_RUN_TAG
if ($tag -notmatch '^[a-f0-9]{16}$'){throw 'Run through run_case.mjs'}
$portfile = Join-Path $run ("port-$tag.txt")
$srvOut = Join-Path $run ("mphserver-$tag.stdout.log")
$srvErr = Join-Path $run ("mphserver-$tag.stderr.log")
$srvStartedFile = Join-Path $run ("mphserver-$tag.started.txt")
$matlog = Join-Path $run ("matlab-$tag.log")
$cleanupTxt = Join-Path $run ("process-cleanup-$tag.txt")
$runReceiptPath = Join-Path $run 'process_receipt.json'
$evReceiptPath = Join-Path $ev 'execution_receipt.json'

$argv = @(
    '-port', '0',
    '-portfile', $portfile,
    '-login', 'never',
    '-silent',
    '-np', '2',
    '-tmpdir', $tmpDir,
    '-recoverydir', $recDir
)

$launchUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$server = $null
$proc = $null
$port = $null
$matlabExitCode = $null
$matlabStartIso = $null
$matlabEndIso = $null
$serverStartIso = $null
$serverKilledByLauncher = $false
$matlabTimedOut = $false
$failureMessage = $null

$server = Start-Process -FilePath $serverExe -ArgumentList $argv -WorkingDirectory $run `
    -RedirectStandardOutput $srvOut -RedirectStandardError $srvErr -PassThru -WindowStyle Hidden

try {
    $serverStartIso = $server.StartTime.ToString('o')
    Write-Utf8NoBom -Path $srvStartedFile -Content ("server_pid=$($server.Id)`nstarted=$serverStartIso`n")

    # Readiness wait <= 50s (strictly <= 55s single wait requirement)
    $deadline = (Get-Date).AddSeconds(50)
    while (!(Test-Path -LiteralPath $portfile) -and !$server.HasExited -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
    }
    if (!(Test-Path -LiteralPath $portfile)) {
        throw "COMSOL mphserver failed readiness within 50s. Check $srvOut and $srvErr."
    }

    $port = (Get-Content -LiteralPath $portfile -Raw).Trim()
    if ($port -notmatch '^\d{1,5}$') {
        throw "Invalid COMSOL port read from ${portfile}: '$port'"
    }

    $env:COMSOL_FLIPCHIP_PORT = $port
    $env:COMSOL_FLIPCHIP_MLI = "$comsol/mli"
    $env:COMSOL_FLIPCHIP_TAG = $tag

    $srcPosix = (Join-Path $project 'src').Replace('\', '/')
    $matcmd = [char]34 + "addpath('$srcPosix'); $Task" + [char]34

    $proc = Start-Process -FilePath $matlab -ArgumentList @('-wait', '-logfile', $matlog, '-batch', $matcmd) `
        -WorkingDirectory $run -PassThru -WindowStyle Hidden
    $matlabStartIso = $proc.StartTime.ToString('o')

    # Hold MATLAB process in <=50s wait slices until single solve completes (total budget 300s)
    $totalWaitMs = 0
    $budgetMs = 300000
    $sliceMs = 45000
    while (!$proc.WaitForExit($sliceMs)) {
        $totalWaitMs += $sliceMs
        if ($totalWaitMs -ge $budgetMs) {
            $matlabTimedOut = $true
            if (!$proc.HasExited) { $proc.Kill(); $proc.WaitForExit(5000) | Out-Null }
            throw "MATLAB exceeded 300s budget for pack01."
        }
    }

    $proc.Refresh()
    $matlabExitCode = $proc.ExitCode
    $matlabEndIso = (Get-Date).ToString('o')

    if (Test-Path -LiteralPath $matlog) {
        Get-Content -LiteralPath $matlog -Encoding UTF8 | Select-Object -Last 45
    }
    if ($matlabExitCode -ne 0) {
        throw "MATLAB exited with non-zero code: $matlabExitCode"
    }
    if (!(Test-Path -LiteralPath (Join-Path $ev 'balance_check.json'))) {
        throw "Missing final evidence/pack01/balance_check.json despite MATLAB exit 0."
    }
    if (!(Test-Path -LiteralPath (Join-Path $run 'flipchip_pack01.mph'))) {
        throw "Missing saved model runs/pack01/flipchip_pack01.mph."
    }
} catch {
    $failureMessage = $_.Exception.Message
} finally {
    # Clean up ONLY processes started by this launcher
    if ($proc -and !$proc.HasExited) {
        try { $proc.Kill(); $proc.WaitForExit(5000) | Out-Null } catch {}
    }
    if ($server -and !$server.HasExited) {
        try {
            $server.Kill()
            $server.WaitForExit(5000) | Out-Null
            $serverKilledByLauncher = $true
        } catch {}
    }

    Start-Sleep -Milliseconds 300
    $srvPid = if ($server) { $server.Id } else { $null }
    $matPid = if ($proc) { $proc.Id } else { $null }
    $srvAliveAfter = if ($srvPid) { [bool](Get-Process -Id $srvPid -ErrorAction SilentlyContinue) } else { $false }
    $matAliveAfter = if ($matPid) { [bool](Get-Process -Id $matPid -ErrorAction SilentlyContinue) } else { $false }

    $cleanupSummary = @(
        "run_tag=$tag"
        "isolated_port=$port"
        "server_pid=$srvPid"
        "server_exited=$($server.HasExited)"
        "server_killed_by_launcher=$serverKilledByLauncher"
        "server_alive_after_cleanup=$srvAliveAfter"
        "matlab_pid=$matPid"
        "matlab_exit_code=$matlabExitCode"
        "matlab_timed_out=$matlabTimedOut"
        "matlab_alive_after_cleanup=$matAliveAfter"
        "pre_existing_mphserver_pids_untouched=$($preServers -join ',')"
        "pre_existing_matlab_pids_untouched=$($preMatlabs -join ',')"
    ) -join "`n"
    Write-Utf8NoBom -Path $cleanupTxt -Content ($cleanupSummary + "`n")

    $receiptObj = [ordered]@{
        pack_id = "flipchip_native/pack01"
        run_tag = $tag
        timestamp_utc = $launchUtc
        completed_local = (Get-Date).ToString('o')
        executor_cwd = (Get-Location).Path
        project_root = $project.Replace('\', '/')
        binaries = [ordered]@{
            comsol_mphserver = $serverExe
            matlab_exe = $matlab
            comsol_mli = "$comsol/mli"
        }
        isolation = [ordered]@{
            port = if ($port) { [int]$port } else { $null }
            portfile = "runs/pack01/port-$tag.txt"
            tmpdir = "runs/pack01/tmp"
            recoverydir = "runs/pack01/recover"
        }
        processes = [ordered]@{
            pre_existing_mphserver_pids_untouched = $preServers
            pre_existing_matlab_pids_untouched = $preMatlabs
            spawned_mphserver_pid = $srvPid
            mphserver_started = $serverStartIso
            mphserver_exited = if ($server) { [bool]$server.HasExited } else { $false }
            mphserver_killed_by_launcher = $serverKilledByLauncher
            mphserver_alive_after_cleanup = $srvAliveAfter
            spawned_matlab_pid = $matPid
            matlab_started = $matlabStartIso
            matlab_ended = $matlabEndIso
            matlab_exit_code = $matlabExitCode
            matlab_timed_out = $matlabTimedOut
            matlab_alive_after_cleanup = $matAliveAfter
        }
        logs = [ordered]@{
            matlab_log = "runs/pack01/matlab-$tag.log"
            mphserver_stdout = "runs/pack01/mphserver-$tag.stdout.log"
            mphserver_stderr = "runs/pack01/mphserver-$tag.stderr.log"
            cleanup_receipt = "runs/pack01/process-cleanup-$tag.txt"
        }
        error = $failureMessage
    }
    $receiptJson = $receiptObj | ConvertTo-Json -Depth 6
    Write-Utf8NoBom -Path $runReceiptPath -Content ($receiptJson + "`n")
    Write-Utf8NoBom -Path $evReceiptPath -Content ($receiptJson + "`n")
}

if ($failureMessage) {
    throw $failureMessage
}

if ($srvAliveAfter -or $matAliveAfter -or $matlabTimedOut -or $matlabExitCode -ne 0) { throw 'Invalid exit or cleanup' }
& node.exe "$PSScriptRoot\finalize.mjs" $project $tag
if ($LASTEXITCODE -ne 0) { throw 'Evidence finalization failed' }
# Build run_manifest.json (simulation-experiment-discipline provenance schema) before final SHA-256 manifest
$metaObj = Get-Content -LiteralPath (Join-Path $ev 'meta.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$balObj  = Get-Content -LiteralPath (Join-Path $ev 'balance_check.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$mshObj  = Get-Content -LiteralPath (Join-Path $ev 'mesh_stats.json') -Raw -Encoding UTF8 | ConvertFrom-Json

$inputFileRecords = @()
foreach ($f in (@(Get-ChildItem -LiteralPath (Join-Path $project 'specs') -Recurse -File) + @(Get-ChildItem -LiteralPath (Join-Path $project 'src') -Recurse -File) | Sort-Object FullName)) {
    $rel = $f.FullName.Substring($project.Length + 1).Replace('\', '/')
    $inputFileRecords += [ordered]@{
        path = $rel
        sha256 = (Get-LowerSha256 -Path $f.FullName)
    }
}

$outputTargets = @(
    (Join-Path $run 'flipchip_pack01.mph'),
    (Join-Path $ev 'balance_check.json'),
    (Join-Path $ev 'zero_load_check.json'),
    (Join-Path $ev 'mesh_stats.json'),
    (Join-Path $ev 'mesh_convergence.csv'),
    (Join-Path $ev 'displacement_samples.csv'),
    (Join-Path $ev 'displacement_profile.csv'),
    (Join-Path $ev 'selections_audit.txt'),
    (Join-Path $ev 'solver.log')
)
$outputFileRecords = @()
foreach ($p in $outputTargets) {
    if (Test-Path -LiteralPath $p) {
        $rel = $p.Substring($project.Length + 1).Replace('\', '/')
        $outputFileRecords += [ordered]@{
            path = $rel
            sha256 = (Get-LowerSha256 -Path $p)
        }
    }
}

$runManifestObj = [ordered]@{
    schema_version = "0.1.0"
    run_id = "PACK01-$tag"
    timestamp_utc = $launchUtc
    tier = "engineering"
    result_label = "RAN_TWO_GRID_ESTIMATE"
    human_checked = $false
    vv_record_id = "VV-PACK01-01"
    solver_or_rig = [ordered]@{
        name = "COMSOL Multiphysics LiveLink for MATLAB"
        version = "COMSOL $($metaObj.comsol_version) / MATLAB $($metaObj.matlab_version)"
        platform = "Windows x64 ($([Environment]::OSVersion.VersionString))"
    }
    execution = [ordered]@{
        command_line = "powershell.exe -NoProfile -File src/run_local.ps1 -Task $Task"
        working_dir = "runs/pack01"
        cores = 2
        parallel_mode = "shared-memory (-np 2)"
        random_seed = $null
    }
    inputs = [ordered]@{
        geometry_or_specimen_rev = "flipchip_native/specs/case.md (2D synthetic flip-chip ref COMSOL #131051)"
        input_files = $inputFileRecords
        material_and_property_sources = @("Synthetic specification in specs/case.md: Sub(25GPa,0.28,14ppm/K), Si(130GPa,0.28,2.6ppm/K), Solder(35GPa,0.34,22ppm/K), UF(8GPa,0.32,32ppm/K)")
        units = "Geometry: mm; Physics/Solver: SI (Pa, m, K, degC); Reported displacement/chord: m and um"
        operating_conditions = "2D Plane Stress, small strain, Form Union bonded interfaces, fixed substrate left edge x=0 (y=0..$($case.H) mm), uniform cooling T_ref=125 degC -> T_load=25 degC (plus dT=0 check)"
    }
    mesh_or_discretization = [ordered]@{
        grid_id = "fine (h_thin=0.025 mm, h_outer=0.07 mm) vs coarse (h_thin=0.045 mm, h_outer=0.12 mm)"
        n_nodes = $null
        n_elements_or_cells = $mshObj.domain_tri_elements
        total_elements_all_dim = $mshObj.total_elements_all_dim
        element_types = @("2D quadratic FreeTri (tri), boundary edges (edg), vertices (vtx)")
        representative_size_h = 0.025
        time_step = $null
        quality_summary = "min_quality=$($mshObj.min_quality), mean_quality=$($mshObj.mean_quality), min_reldetjac=$($mshObj.min_reldetjac), inverted_status=$($mshObj.inverted_check_status), inverted_count=$($mshObj.inverted_count)"
        singularity_notes = "Bimaterial free-edge corners, solder/underfill/die triple points, and clamped corners (0,0),(0,$($case.H)) mm are elastic stress singularities; no corner stress peak claims made; QoI sampled strictly inside silicon die at y=$($case.sample) mm, x={2,5,8} mm."
    }
    qoi = [ordered]@{
        name = "signed_chord_height = (v2 + v8)/2 - v5"
        value = $balObj.fine_cooling.signed_chord_um
        units = "um"
        extraction_location = "Silicon die mid-plane y=$($case.sample) mm at x={2.0, 5.0, 8.0} mm"
        valid_operating_range = "Synthetic 2D linear elastic plane-stress benchmark under uniform T_ref=125 degC -> T_load=25 degC cooling with x=0 clamped substrate edge"
    }
    convergence_and_gates = [ordered]@{
        solver_convergence = "Direct linear stationary solver converged with exit_code=0 on coarse cooling, zero-load (dT=0), and fine cooling."
        balance_check = "Cross-section axial resultant residual at x=5 mm: $($balObj.fine_cooling.axial_balance_rel); zero-load |chord|=$($balObj.zero_load_consistency.abs_chord_um) um <= 0.001 um; two-mesh |diff|=$($balObj.two_mesh_comparison.chord_diff_abs_um) um <= $($balObj.two_mesh_comparison.spec_tolerance_um) um."
        gates_passed = @("units", "named_selections_partition", "mesh_quality", "inverted_elements", "zero_load_consistency", "two_mesh_chord_tolerance", "mph_reopen")
        gates_failed = @()
        gates_not_done = @("axial_force_balance_no_frozen_threshold", "gci_three_grid", "independent_validation")
    }
    outputs = [ordered]@{
        result_files = $outputFileRecords
    }
    limitations = @(
        "Two-grid refinement check only (h_thin=0.045 mm and 0.025 mm); third grid for observed order p and asymptotic range check not performed.",
        "All geometric, material, boundary, and thermal parameters are synthetic; no independent physical experiment validation performed.",
        "2D small-strain linear elastic plane stress without Heat Transfer, curing shrinkage, plasticity, creep, or 3D out-of-plane warpage."
    )
    human_reviewer = $null
    superseded_by = $null
}
Write-Utf8NoBom -Path (Join-Path $ev 'run_manifest.json') -Content (($runManifestObj | ConvertTo-Json -Depth 8) + "`n")

# Generate verifiable SHA-256 manifest covering specs, scripts, model (.mph), logs, data, and exit receipts
$manifestTargets = @()
$manifestTargets += Get-ChildItem -LiteralPath (Join-Path $project 'specs') -Recurse -File
$manifestTargets += Get-ChildItem -LiteralPath (Join-Path $project 'src') -Recurse -File
$manifestTargets += Get-ChildItem -LiteralPath $run -File
$manifestTargets += Get-ChildItem -LiteralPath $ev -Recurse -File | Where-Object { $_.Name -ne 'manifest.sha256' }

$shaLines = $manifestTargets | Sort-Object FullName | ForEach-Object {
    $hash = Get-LowerSha256 -Path $_.FullName
    $relPath = $_.FullName.Substring($project.Length + 1).Replace('\', '/')
    "$hash  $relPath"
}
Write-Utf8NoBom -Path (Join-Path $ev 'manifest.sha256') -Content (($shaLines -join "`n") + "`n")

Write-Output "LAUNCHER_DONE tag=$tag port=$port matlab_exit=$matlabExitCode server_pid=$($receiptObj.processes.spawned_mphserver_pid) matlab_pid=$($receiptObj.processes.spawned_matlab_pid)"
