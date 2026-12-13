param([Parameter(Mandatory)][string]$Model)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=[IO.Compression.ZipFile]::OpenRead($Model)
try {
  $entry=$zip.GetEntry('dmodel.xml')
  if(!$entry -or $entry.Length -gt 16777216){throw 'unsupported archive'}
  $reader=[IO.StreamReader]::new($entry.Open())
  try { $text=$reader.ReadToEnd() } finally { $reader.Dispose() }
  $xml=[Xml.XmlDocument]::new()
  $xml.XmlResolver=$null
  if($text -match '<!DOCTYPE'){throw 'unexpected doctype'}
  $xml.LoadXml($text)
  $values=[ordered]@{}
  foreach($key in @('H_sub','y_sample','T_load','T_ref','d_plane')){
    $nodes=$xml.SelectNodes("//expressions[@name='$key']")
    if($nodes.Count -ne 1){throw "ambiguous parameter $key"}
    $values[$key]=$nodes[0].GetAttribute('expr')
  }
  foreach($key in @('d','order_displacement','Type2D')){
    $nodes=$xml.SelectNodes("//PhysicsProp/param[@param='$key']")
    if($nodes.Count -ne 1){throw "ambiguous property $key"}
    $values[$key]=$nodes[0].GetAttribute('value')
  }
  $values | ConvertTo-Json -Compress
} finally {$zip.Dispose()}
