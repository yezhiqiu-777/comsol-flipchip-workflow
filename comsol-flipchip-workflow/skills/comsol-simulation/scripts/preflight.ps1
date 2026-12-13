param(
 [Parameter(Mandatory)][string]$Project,
 [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$FrozenSHA256,
 [string]$RunTag='-', [string]$ReceiptSHA256='-', [string]$LegacyPolicy=''
)
$ErrorActionPreference='Stop'
$checker=Join-Path $PSScriptRoot 'check_evidence.mjs'
$pin='04fa5638e86b15d99aca715b1e72a2528db0b704dcc57dfc17f55bd7ab69a3d6'
if((Get-Item -LiteralPath $checker).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Checker must be a regular file'}
if((Get-FileHash -LiteralPath $checker -Algorithm SHA256).Hash -ne $pin){throw 'Checker digest changed'}
$root=(Resolve-Path -LiteralPath $Project).Path
$policy=Join-Path $root 'specs\thresholds.json'
if($LegacyPolicy){
  if(Test-Path -LiteralPath $policy){throw 'Legacy override forbidden on a project with frozen thresholds'}
  $policy=(Resolve-Path -LiteralPath $LegacyPolicy).Path
}
if((Get-FileHash -LiteralPath $policy).Hash -ne $FrozenSHA256){throw 'Frozen policy digest changed'}
$node=(Get-Command node.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$env:NODE_OPTIONS=''
& $node $checker $root $policy $FrozenSHA256.ToLowerInvariant() $pin $RunTag $ReceiptSHA256.ToLowerInvariant()
exit $LASTEXITCODE
