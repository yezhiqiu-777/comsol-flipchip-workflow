param([Parameter(Mandatory)][string]$PostRoot)
$ErrorActionPreference='Stop'
$hostRoot = $env:P1_COMSOL_ROOT
$matlab = $env:P1_MATLAB_EXE
$scratch=Join-Path $PostRoot 'scratch'
$portFile=Join-Path $scratch 'port.txt'
$env:TEMP=$env:TMP=$env:COMSOL_TMPDIR=Join-Path $scratch 'tmp'
$recovery=Join-Path $scratch 'recovery'
New-Item -ItemType Directory -Path $env:TEMP,$recovery | Out-Null
$env:P1C_POST_ROOT=$PostRoot
$env:P1C_MLI=Join-Path $hostRoot 'mli'
$server = $null
$process = $null
$matlabExit = $null
$errorMessage = $null
$timeout = $false
$cleanup = @()
try {
    $server = Start-Process -FilePath "$hostRoot\bin\win64\comsolmphserver.exe" -ArgumentList @(
        '-port','0','-portfile',$portFile,'-login','never','-silent','-np','2','-tmpdir',$env:TEMP,'-recoverydir',$recovery
    ) -WorkingDirectory $scratch -WindowStyle Hidden -PassThru -RedirectStandardOutput "$PostRoot\server.stdout.log" -RedirectStandardError "$PostRoot\server.stderr.log"
    $deadline = (Get-Date).AddSeconds(55)
    while (!(Test-Path -LiteralPath $portFile) -and !$server.HasExited -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
    }
    $env:P1C_PORT = (Get-Content -LiteralPath $portFile -Raw).Trim()
    if ($env:P1C_PORT -notmatch '^\d{1,5}$') { throw 'No valid server port' }
    $folder = $PSScriptRoot.Replace("'", "''").Replace('\','/')
    $matlabCommand = [char]34 + "addpath('$folder'); export_saved_profile" + [char]34
    $process = Start-Process -FilePath $matlab -ArgumentList @('-wait','-logfile',"$PostRoot\matlab-post.log",'-batch',$matlabCommand) -WorkingDirectory $scratch -WindowStyle Hidden -PassThru
    if (!$process.WaitForExit(150000)) {
        $timeout = $true
        throw 'Postprocessing timed out'
    }
    $matlabExit = $process.ExitCode
    if ($matlabExit -ne 0) { throw "MATLAB postprocessing failed with code $matlabExit" }
} catch {
    $errorMessage = $_.Exception.Message
} finally {
    foreach($owned in @($process,$server)){
        if ($owned -and !$owned.HasExited) {
            try {
                $current = Get-Process -Id $owned.Id -ErrorAction Stop
                if ($current.StartTime -ne $owned.StartTime -or $owned.HasExited) {
                    throw 'Process identity changed'
                }
                $killOutput = & "$env:SystemRoot\System32\taskkill.exe" /PID $owned.Id /T /F
                $cleanup += [ordered]@{ pid=$owned.Id; tree_exit_code=$LASTEXITCODE }
                if ($LASTEXITCODE -ne 0 -and !$owned.HasExited) { throw ($killOutput -join ' ') }
                [void]$owned.WaitForExit(8000)
            } catch {
                $errorMessage = "Cleanup failed. $errorMessage"
            }
        }
    }
    $receipt = [ordered]@{
        matlab_pid = if($process){$process.Id}else{$null}
        mphserver_pid = if($server){$server.Id}else{$null}
        matlab_exit_code = $matlabExit
        matlab_exited = [bool]($process -and $process.HasExited)
        mphserver_exited = [bool]($server -and $server.HasExited)
        matlab_timed_out = $timeout
        cleanup = @($cleanup)
        error = $errorMessage
    }
    [IO.File]::WriteAllText("$PostRoot\post_process_receipt.json", ($receipt | ConvertTo-Json),[Text.UTF8Encoding]::new($false))
}
if ($errorMessage -or !$receipt.matlab_exited -or !$receipt.mphserver_exited) { throw "Postprocessing failed: $errorMessage" }
