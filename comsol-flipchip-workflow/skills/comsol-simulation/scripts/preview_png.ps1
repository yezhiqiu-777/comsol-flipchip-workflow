param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Output,[ValidateRange(800,1024)][int]$Width=960)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$img=[System.Drawing.Image]::FromFile((Resolve-Path -LiteralPath $Source).Path)
try {
  $w=[Math]::Min($img.Width,$Width)
  $h=[Math]::Max(1,[int]($img.Height*$w/$img.Width))
  $bmp=[System.Drawing.Bitmap]::new($w,$h)
  try {
    $g=[System.Drawing.Graphics]::FromImage($bmp)
    try {
      $g.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
      $g.DrawImage($img,0,0,$w,$h)
    } finally { $g.Dispose() }
    $file=[IO.File]::Open($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output),[IO.FileMode]::CreateNew)
    try { $bmp.Save($file,[System.Drawing.Imaging.ImageFormat]::Png) } finally { $file.Dispose() }
    "preview $w x $h"
  } finally { $bmp.Dispose() }
} finally { $img.Dispose() }
