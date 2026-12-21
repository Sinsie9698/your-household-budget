# Saves a logo for every merchant website listed in your budgets (merchantLogos) into the data folder's logos folder.
# Only downloads logos that aren't there yet (or shipped with the app), so it's quick after the first run.
param([string]$DataDir)
$ErrorActionPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $DataDir) {
  if (Test-Path (Join-Path $root 'portable.txt')) { $DataDir = Join-Path $root 'data' } else { $DataDir = Join-Path $env:APPDATA 'Your Household Budget' }
}
$dir = Join-Path $DataDir 'logos'
$shipped = Join-Path $root 'logos'
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
$domains = @()
foreach ($f in (Get-ChildItem (Join-Path $DataDir 'budgets') -Filter '*.json')) {
  $data = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
  if ($data.merchantLogos) { $domains += @($data.merchantLogos.PSObject.Properties | ForEach-Object { [string]$_.Value }) }
}
$domains = @($domains | Where-Object { $_ -match '^[a-z0-9][a-z0-9.\-]{1,80}\.[a-z]{2,24}$' -and $_ -notlike '*.local' } | Sort-Object -Unique)
Add-Type -AssemblyName System.Drawing
$got = 0; $have = 0; $missing = @()
foreach ($d in $domains) {
  $f = Join-Path $dir "$d.png"
  if ((Test-Path $f) -or (Test-Path (Join-Path $shipped "$d.png"))) { $have++; continue }
  $saved = $false
  foreach ($src in @("https://www.google.com/s2/favicons?domain=$d&sz=128", "https://icons.duckduckgo.com/ip3/$d.ico")) {
    try {
      $bytes = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Uri $src).Content
      if ($bytes -is [string]) { continue }
      $ms = New-Object System.IO.MemoryStream(,$bytes)
      $img = [System.Drawing.Image]::FromStream($ms)
      if ($img.Width -gt 16) { $img.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $saved = $true }
      $img.Dispose()
      if ($saved) { break }
    } catch {}
  }
  if ($saved) { $got++; Write-Host "  saved $d" } else { $missing += $d }
}
Write-Host ''
Write-Host ("  Logos: {0} new, {1} already saved, {2} not found" -f $got, $have, $missing.Count) -ForegroundColor Green
if ($missing.Count) { Write-Host ('  Not found: ' + ($missing -join ', ')) }
