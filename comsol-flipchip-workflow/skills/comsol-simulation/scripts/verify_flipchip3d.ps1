#requires -Version 7.0
# Supplement to both existing L0 checks for the pinned 3D strip profile. Read only.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Project,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$RunTag,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$ReceiptSHA256,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$ManifestSHA256
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = (Resolve-Path -LiteralPath $Project).Path
$run = Join-Path $root "runs/pack01/$RunTag"
$ev = Join-Path $root 'evidence/pack01'
$pin = '4be7e7fd6cc87fbc96171b19a6a04887e599408312cd2be44ac3859bc7d26554'
$manifest = Join-Path $ev 'manifest.sha256'
if ((Get-FileHash -LiteralPath "$root/specs/thresholds.json").Hash -ne $pin) {throw 'Unsupported 3D profile'}
if ((Get-FileHash -LiteralPath $manifest).Hash -ne $ManifestSHA256) {throw 'Unexpected manifest hash'}
if ((Get-FileHash -LiteralPath "$run/execution_receipt.json").Hash -ne $ReceiptSHA256) {throw 'Unexpected run receipt'}
$issues = [Collections.Generic.List[string]]::new()
function Test-Consistency([bool]$Ok,[string]$Problem) {
    if (!$Ok) { $issues.Add($Problem) }
}
function Read-ArchiveText([string]$File) { [IO.File]::ReadAllText($File) }
function Read-ArchiveJson([string]$File) { (Read-ArchiveText $File) | ConvertFrom-Json }
$ids = @('coarse_cooling','fine_zeroload','fine_cooling')
$table = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
foreach ($line in [IO.File]::ReadAllLines($manifest)) {
    if ($line -cnotmatch '^([a-fA-F0-9]{64}) [ *](.+)$') { throw 'Invalid manifest record' }
    $table.Add($Matches[2],$Matches[1])
}
# Only read fixed paths. The original preflight independently verifies the whole manifest.
$base = "runs/pack01/$RunTag"
$required = @("$base/execution_receipt.json",'specs/thresholds.json','ops/check_3d.ps1','ops/launch.ps1')
foreach ($leaf in 'meta.json','execution_receipt.json','geometry_mesh_audit.json','balance_check.json','mesh_stats.json','mesh_convergence.csv','selections_audit.txt','solver.log') {
    $required += "evidence/pack01/$leaf"
}
foreach ($id in $ids) {
    $required += @("$base/$id/process_receipt.json","$base/flipchip_3d_$id.mph","$base/case_result_$id.mat","$base/$id/matlab.log","evidence/pack01/solver_$id.log")
}
foreach ($key in $required) {
    $path = Join-Path $root $key
    $listed = $table.ContainsKey($key) -and (Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Item -LiteralPath $path).Length -gt 0
    Test-Consistency ($listed -and (Get-FileHash -LiteralPath $path).Hash -eq $table[$key]) "missing, changed or unlisted $key"
}
$policy = Read-ArchiveJson "$root/specs/thresholds.json"
$meta = Read-ArchiveJson "$ev/meta.json"
$raw = Read-ArchiveJson "$run/execution_receipt.json"
$geom = Read-ArchiveJson "$ev/geometry_mesh_audit.json"
$stats = Read-ArchiveJson "$ev/mesh_stats.json"
$rows = @(Import-Csv -LiteralPath "$ev/mesh_convergence.csv")
foreach ($name in 'meta','execution_receipt','geometry_mesh_audit','balance_check') {
    $tag = (Read-ArchiveJson "$ev/$name.json").run_tag
    Test-Consistency ($tag -ceq $RunTag) "$name tag = $tag"
}
Test-Consistency ($raw.run_tag -ceq $RunTag -and $null -eq $raw.error -and $raw.processes.matlab_exit_code -eq 0) 'raw run failed or wrong identifier'
Test-Consistency ((Get-FileHash -LiteralPath "$run/execution_receipt.json").Hash -eq (Get-FileHash -LiteralPath "$ev/execution_receipt.json").Hash) 'receipt copies disagree'
foreach ($seq in @(($policy.expected_cases -join ','), ($meta.cases_completed -join ','), ($raw.cases.case_id -join ','), ($rows.case_id -join ','))) {
    Test-Consistency ($seq -ceq ($ids -join ',')) "unexpected case sequence $seq"
}
$audit = Read-ArchiveText "$ev/selections_audit.txt"
foreach ($key in $policy.selections.PSObject.Properties.Name) {
    $dim = if ($key -in @('sel_left_clamp','actual_fixed')) { 2 } else { 3 }
    $lines = @($audit -split '\r?\n' | Where-Object { ($_ -split '\|',2)[0].Trim() -ceq $key })
    $dims = [regex]::Matches(($lines -join '|'),'(?:^|\|)\s*dim\s*=\s*([^|]+)')
    Test-Consistency ($lines.Count -eq 1 -and $dims.Count -eq 1 -and $dims[0].Groups[1].Value.Trim() -ceq [string]$dim) "$key expected dim=$dim"
}
$logs = foreach ($id in $ids) { (Read-ArchiveText "$ev/solver_$id.log").TrimEnd() }
Test-Consistency (((Read-ArchiveText "$ev/solver.log").TrimEnd()) -ceq ($logs -join ([char]10 + [string][char]10))) 'combined log differs from three native logs'
$meshHashes = @{}
foreach ($id in $ids) {
    $row = @($rows | Where-Object case_id -CEQ $id)
    if ($row.Count -ne 1) { $issues.Add("missing or duplicate CSV row $id"); continue }
    $level = $id.Split('_')[0]
    try {
        $geo = $geom.mesh_levels.$level
        $mesh = $stats.levels.$level
        $csv = $row[0]
        $log = Read-ArchiveText "$ev/solver_$id.log"
        $dofs = [regex]::Matches($log,'求解的自由度数：\s*(\d+)（加上\s*(\d+)\s*个内部自由度）')
        Test-Consistency ($dofs.Count -eq 1 -and $csv.dof -cmatch '^[1-9]\d*$' -and ([long]$dofs[0].Groups[1].Value + [long]$dofs[0].Groups[2].Value) -eq [long]$csv.dof) "$id native DOF"
        $compare = @($mesh)
        if ($id -eq 'fine_cooling') { $compare += $stats }
        foreach ($item in $compare) {
            foreach ($key in 'dof','domain_elements','min_quality','mean_quality') {
                $aliasKey = if ($key -eq 'domain_elements') { 'num_elem' } else { $key }
                $value = [double]::Parse($csv.$key,[Globalization.CultureInfo]::InvariantCulture)
                Test-Consistency ($item.$aliasKey -eq $value -and $geo.$key -eq $value) "$id inconsistent $key"
            }
        }
    } catch { $issues.Add("$id mesh data incomplete: $($_.Exception.Message)") }
    try {
        $stage = Read-ArchiveJson "$run/$id/process_receipt.json"
        $record = @($raw.cases | Where-Object case_id -CEQ $id)
        Test-Consistency ($record.Count -eq 1 -and ($stage | ConvertTo-Json -Compress) -ceq ($record[0] | ConvertTo-Json -Compress)) "$id case receipt differs"
    } catch { $issues.Add("$id missing or unreadable process receipt") }
    try {
        $mph = "runs/pack01/$RunTag/flipchip_3d_$id.mph"
        Test-Consistency ($meta.mph_files.$id -ceq $mph) "$id model naming"
        $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $root $mph))
        try {
            foreach ($part in 'model.xml','mesh1.mphbin','xmesh1.mphbin','solution1.mphbin','solutionstatic1.mphbin') {
                $entries = @($zip.Entries | Where-Object FullName -CEQ $part)
                Test-Consistency ($entries.Count -eq 1 -and $entries[0].Length -gt 0) "$id missing or duplicate $part"
                if ($entries.Count -eq 1 -and $part -ne 'mesh1.mphbin') {
                    $data = $entries[0].Open()
                    try { $data.CopyTo([IO.Stream]::Null) } finally { $data.Dispose() }
                }
            }
            $stream = $zip.GetEntry('mesh1.mphbin').Open()
            try { $meshHashes[$id] = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
            finally { $stream.Dispose() }
        } finally { $zip.Dispose() }
    } catch { $issues.Add("$id unreadable model container") }
}
Test-Consistency ($meshHashes.Count -eq 3 -and $meshHashes.fine_cooling -eq $meshHashes.fine_zeroload) 'fine mesh parity not established'
Test-Consistency ((Get-FileHash -LiteralPath $manifest).Hash -eq $ManifestSHA256) 'manifest changed during checks'
[ordered]@{run=$RunTag; supplemental_pass=($issues.Count -eq 0); manifest_sha256=$ManifestSHA256; receipt_sha256=$ReceiptSHA256; mesh_hashes=$meshHashes; issues=@($issues | Select-Object -Unique); scope='supplement only, no solver or review authorization'} | ConvertTo-Json -Depth 5
if ($issues.Count) {exit 2}
