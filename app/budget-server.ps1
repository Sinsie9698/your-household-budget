# Your Household Budget - small local server.
# Serves budget.html at http://localhost:5179 and keeps each budget as a JSON file in the data folder:
#   installed:  %APPDATA%\Your Household Budget   (portable: a "data" folder next to this file, if portable.txt exists)
# Network sharing is OFF until it's switched on from the app (network button in the top-right).
# Started with -App (the desktop icon), it opens the app window and stops by itself a few minutes after the last window closes.

param([switch]$App, [switch]$AfterUpdate)

$ErrorActionPreference = 'Stop'
$root      = Split-Path -Parent $MyInvocation.MyCommand.Path
$appFile   = Join-Path $root 'budget.html'
$appVersion = '0.0.0'; try { $appVersion = (Get-Content (Join-Path $root 'version.txt') -Raw).Trim() } catch {}
$updateRepo = ''; try { $updateRepo = [string](Get-Content (Join-Path $root 'update.json') -Raw | ConvertFrom-Json).repo } catch {}
$utf8      = New-Object System.Text.UTF8Encoding $false

if ($env:BUDGET_DATA)                                   { $dataDir = $env:BUDGET_DATA }
elseif (Test-Path (Join-Path $root 'portable.txt'))     { $dataDir = Join-Path $root 'data' }
else                                                    { $dataDir = Join-Path $env:APPDATA 'Your Household Budget' }
$budgetDir  = Join-Path $dataDir 'budgets'
$backupRoot = Join-Path $dataDir 'backups'
$logoDir    = Join-Path $dataDir 'logos'
$configFile = Join-Path $dataDir 'config.json'
$logFile    = Join-Path $dataDir 'server.log'
foreach ($d in @($dataDir, $budgetDir, $backupRoot, $logoDir)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }

function Log([string]$msg) {
  try {
    if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 512KB) { Remove-Item $logFile }
    Add-Content -Path $logFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $msg) -Encoding UTF8
  } catch {}
}

$config = @{ lan = $false; pin = ''; port = 5179; sandbox = $false }
if (Test-Path $configFile) {
  try { $c = Get-Content $configFile -Raw | ConvertFrom-Json; $config.lan = [bool]$c.lan; $config.pin = [string]$c.pin; $config.sandbox = [bool]$c.sandbox; if ($c.port) { $config.port = [int]$c.port } } catch {}
}
. (Join-Path $root 'license.ps1')   # locks the app until a license key is entered
function Save-Config { [System.IO.File]::WriteAllText($configFile, (@{ lan = $config.lan; pin = $config.pin; port = $config.port; sandbox = $config.sandbox } | ConvertTo-Json), $utf8) }
$port     = $config.port
$localUrl = "http://localhost:$port/"
$lanPrefix = "http://+:$port/"

function Open-AppWindow {
  # its own window (Edge or Chrome "app" mode, no tabs or address bar); falls back to the default browser
  $cands = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
             "$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")
  $exe = $cands | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
  if ($exe) { Start-Process -FilePath $exe -ArgumentList "--app=$localUrl", '--new-window' } else { Start-Process $localUrl }
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($localUrl)
try { $listener.Start() }
catch { if ($App -or $env:BUDGET_NO_BROWSER -ne '1') { Open-AppWindow }; exit }   # already running: just open it

function LanUrls {
  $ips = @()
  try {
    $ips = @(Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | ForEach-Object { $_.IPv4Address.IPAddress })
    if (-not $ips.Count) { $ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -match '^(192\.168|10\.|172\.(1[6-9]|2\d|3[01]))' } | ForEach-Object { $_.IPAddress }) }
  } catch {}
  return @($ips | Where-Object { $_ } | Select-Object -Unique | ForEach-Object { "http://{0}:{1}/" -f $_, $port })
}
function Set-Lan([bool]$on) {
  # returns '' when it worked, or an error code
  if ($on) {
    if (-not $listener.Prefixes.Contains($lanPrefix)) {
      try { $listener.Prefixes.Add($lanPrefix) }
      catch { try { $listener.Prefixes.Remove($lanPrefix) | Out-Null } catch {}; Log ('LAN on failed: ' + $_.Exception.Message); return 'needs-permission' }
    }
  } else {
    if ($listener.Prefixes.Contains($lanPrefix)) { try { $listener.Prefixes.Remove($lanPrefix) | Out-Null } catch {} }
  }
  $config.lan = $on; Save-Config; return ''
}
if ($config.lan -and $config.pin) { if (Set-Lan $true) { $config.lan = $false } } elseif ($config.lan) { $config.lan = $false }

$Host.UI.RawUI.WindowTitle = 'Your Household Budget server (close to stop)'
Log "Started on $localUrl (data: $dataDir)"
Write-Host "  Your Household Budget is running at $localUrl" -ForegroundColor Green
Write-Host "  Data folder: $dataDir"

# fetch any missing merchant logos in the background (quiet)
try { Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'download-logos.ps1'), '-DataDir', $dataDir } catch {}

if ($AfterUpdate) { $openIfQuietAt = (Get-Date).AddSeconds(25) }   # the window that was open reloads itself; open one only if none checks in
elseif ($App -or $env:BUDGET_NO_BROWSER -ne '1') { Open-AppWindow }

function Send($res, [int]$code, [byte[]]$bytes, [string]$type) {
  $res.StatusCode = $code
  $res.ContentType = $type
  $res.Headers.Add('Cache-Control', 'no-store')
  $res.ContentLength64 = $bytes.Length
  $res.OutputStream.Write($bytes, 0, $bytes.Length)
}
function SendText($res, [int]$code, [string]$text, [string]$type = 'application/json') { Send $res $code ($utf8.GetBytes($text)) "$type; charset=utf-8" }
function J($o) { ConvertTo-Json $o -Compress -Depth 5 }
function ReadBody($req) { $r = New-Object System.IO.StreamReader($req.InputStream, $utf8); $b = $r.ReadToEnd(); $r.Close(); return $b }
# throws if the text isn't complete, valid JSON. (ConvertFrom-Json isn't used: it refuses names that differ only in capitals, like "Taco Bell" and "taco bell")
function Assert-Json([string]$text) {
  if ($PSVersionTable.PSVersion.Major -ge 6) { ([System.Text.Json.JsonDocument]::Parse($text)).Dispose(); return }
  Add-Type -AssemblyName System.Web.Extensions
  $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue; $js.RecursionLimit = 200
  $null = $js.DeserializeObject($text)
}
function BudgetFile([string]$id) { if ($id -notmatch '^[a-z0-9-]{1,40}$') { throw 'bad budget id' }; Join-Path $budgetDir "$id.json" }
function DataVersion([string]$f) { if (Test-Path $f) { [string](Get-Item $f).LastWriteTimeUtc.Ticks } else { '0' } }
function Backup-Today([string]$id, [string]$f) {
  if (-not (Test-Path $f)) { return }
  $dir = Join-Path $backupRoot $id; if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
  $dest = Join-Path $dir ('budget-' + (Get-Date -Format 'yyyy-MM-dd') + '.json')
  if (-not (Test-Path $dest)) { Copy-Item $f $dest }
  $old = Get-ChildItem $dir -Filter 'budget-*.json' | Sort-Object Name
  if ($old.Count -gt 60) { $old | Select-Object -First ($old.Count - 60) | Remove-Item }
}
function BudgetList {
  @(Get-ChildItem $budgetDir -Filter '*.json' | Sort-Object LastWriteTime -Descending | ForEach-Object {
    $name = ''
    try {
      $head = [System.IO.File]::ReadAllText($_.FullName, $utf8)
      $m = [regex]::Match($head, '"household"\s*:\s*\{\s*"name"\s*:\s*"((?:[^"\\]|\\.)*)"')
      if ($m.Success) { $name = [regex]::Unescape($m.Groups[1].Value) }
    } catch {}
    @{ id = $_.BaseName; name = $name; updated = $_.LastWriteTimeUtc.ToString('o') }
  })
}
# ---- logo lookup for merchants the app doesn't know: official site from DuckDuckGo, then its icon ----
$lookupFile = Join-Path $dataDir 'logo-lookups.json'
$lookups = @{}
if (Test-Path $lookupFile) { try { (Get-Content $lookupFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $lookups[$_.Name] = [string]$_.Value } } catch {} }
function Save-Icon([string]$domain) {
  $f = Join-Path $logoDir "$domain.png"
  if ((Test-Path $f) -or (Test-Path (Join-Path (Join-Path $root 'logos') "$domain.png"))) { return $true }
  try {
    Add-Type -AssemblyName System.Drawing
    $bytes = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 6 -Uri "https://www.google.com/s2/favicons?domain=$domain&sz=128").Content
    if ($bytes -is [string]) { return $false }
    $img = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream(,$bytes)))
    $ok = $img.Width -gt 16; if ($ok) { $img.Save($f, [System.Drawing.Imaging.ImageFormat]::Png) }; $img.Dispose(); return $ok
  } catch { return $false }
}
function Find-Logo([string]$name, [string]$town = '') {
  # with a town (from Towns Frequented), a local business the plain name doesn't find is searched again as "name town"
  $key = $name.Trim().ToLowerInvariant(); if ($town) { $key += '|' + $town.Trim().ToLowerInvariant() }
  if ($lookups.ContainsKey($key)) { return $lookups[$key] }
  $domain = ''
  try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    foreach ($query in @($name) + @($(if ($town) { "$name $town" }))) {
    if ($domain) { break }
    $q = [uri]::EscapeDataString($query)
    $c = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 6 -UserAgent 'YourHouseholdBudget/1.0' -Uri "https://api.duckduckgo.com/?q=$q&format=json&no_html=1&skip_disambig=1&no_redirect=1").Content
    if ($c -is [byte[]]) { $c = [System.Text.Encoding]::UTF8.GetString($c) }
    $r = $c | ConvertFrom-Json
    $site = @($r.Results | Where-Object { $_.Text -match 'official' } | Select-Object -First 1)
    if ($site -and $site[0].FirstURL) {
      $hostName = ([uri]$site[0].FirstURL).Host -replace '^www\.', ''
      # only accept it when the site's name looks like the merchant's name (avoids a wrong company's logo)
      $label = ($hostName -split '\.')[-2] -replace '[^a-z0-9]', ''
      $words = @(($name.ToLowerInvariant() -replace "[^a-z0-9 ]", '') -split '\s+' | Where-Object { $_.Length -ge 3 })
      $compact = ($name.ToLowerInvariant() -replace '[^a-z0-9]', '')
      $match = ($label.Length -ge 3) -and (($compact.Contains($label)) -or ($words | Where-Object { $label.Contains($_) }).Count -gt 0)
      if ($match -and (Save-Icon $hostName)) { $domain = $hostName }
    }
    }
  } catch { Log ('Logo lookup failed for ' + $name + ': ' + $_.Exception.Message); return '' }   # not cached, so it's tried again next time
  $lookups[$key] = $domain
  try { [System.IO.File]::WriteAllText($lookupFile, ($lookups | ConvertTo-Json -Compress), $utf8) } catch {}
  return $domain
}
# ---- updates: newest release (checked at most every 6 hours). With licensing on, the license server answers, which also checks the license ----
$updateCache = $null; $updateCheckedAt = [datetime]::MinValue
function Compare-Version([string]$a, [string]$b) { try { return ([version]$a).CompareTo([version]$b) } catch { return 0 } }
function Get-UpdateInfo([bool]$force) {
  if (-not $updateRepo -and -not (Lic-On)) { return @{ current = $appVersion; newer = $false } }
  if ($force -or -not $script:updateCache -or ((Get-Date) - $script:updateCheckedAt).TotalHours -gt 6) {
    try {
      [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
      if (Lic-On) {
        $r = Lic-Call 'latest' @{}
        if ([string]$r.error -in 'revoked', 'removed', 'unknown-key') { Lock-License ([string]$r.error); return @{ current = $appVersion; newer = $false; locked = $true } }
        if (-not $r.ok) { throw ('license server said ' + $r.error) }   # any other trouble never locks the app
        $script:updateCache = @{ latest = [string]$r.latest; page = ''; notes = [string]$r.notes; installer = $(if ($r.canInstall) { "$licServer/api/installer" } else { '' }) }
      } else {
      $rel = Invoke-RestMethod -TimeoutSec 8 -UserAgent 'YourHouseholdBudget' -Uri "https://api.github.com/repos/$updateRepo/releases/latest"
      $asset = @($rel.assets | Where-Object { $_.name -like '*Setup*.exe' }) | Select-Object -First 1
      $script:updateCache = @{ latest = ([string]$rel.tag_name).TrimStart('v', 'V', '.'); page = [string]$rel.html_url; notes = [string]$rel.body; installer = $(if ($asset) { [string]$asset.browser_download_url } else { '' }) }
      }
      $script:updateCheckedAt = Get-Date
    } catch { Log ('Update check failed: ' + $_.Exception.Message); return @{ current = $appVersion; newer = $false; error = 'offline' } }
  }
  $u = $script:updateCache
  return @{ current = $appVersion; latest = $u.latest; newer = ((Compare-Version $u.latest $appVersion) -gt 0); page = $u.page; notes = $u.notes; canInstall = [bool]$u.installer }
}
# The download runs in the background so the server can keep answering; the app asks /api/update-progress how far along it is.
$upd = $null
function Start-Update {
  if ($script:upd -and $script:upd.stage -ne 'failed') { return '' }   # already running
  $u = Get-UpdateInfo $true
  if (-not $u.newer -or -not $script:updateCache.installer) { return 'no-update' }
  $url = $script:updateCache.installer
  if ($url -notmatch '^https://github\.com/' -and -not ((Lic-On) -and $url -eq "$licServer/api/installer")) { return 'bad-source' }   # only ever install from GitHub or the license server
  $dest = Join-Path $env:TEMP ('YourHouseholdBudget-Setup-' + $u.latest + '.exe')
  $resp = $null; $out = $null
  try {
    $rq = [System.Net.HttpWebRequest]::Create($url); $rq.UserAgent = 'YourHouseholdBudget'; $rq.Timeout = 30000
    if (Lic-On) { $rq.Method = 'POST'; $rq.ContentLength = 0; $rq.Headers.Add('Authorization', 'Bearer ' + $licState.token); $rq.Headers.Add('X-App-Version', $appVersion) }
    $resp = $rq.GetResponse()
    $out = [System.IO.File]::Create($dest)
    $task = $resp.GetResponseStream().CopyToAsync($out)
    $script:upd = @{ stage = 'downloading'; version = $u.latest; dest = $dest; resp = $resp; out = $out; task = $task; got = [long]0; total = [long]$resp.ContentLength; movedAt = (Get-Date); readyAt = $null; seen = $false; error = '' }
  } catch {
    Log ('Update download failed: ' + $_.Exception.Message)
    if ($out) { try { $out.Dispose() } catch {} }
    if ($resp) { try { $resp.Close() } catch {} }
    return 'download-failed'
  }
  Log ('Downloading update ' + $u.latest)
  return ''
}
function Stop-Update([string]$code, [string]$why) {
  Log ('Update failed (' + $code + '): ' + $why)
  try { $script:upd.resp.Close() } catch {}
  try { $script:upd.out.Dispose() } catch {}
  $script:upd.stage = 'failed'; $script:upd.error = $code
}
# moves a running update along; returns $true once the installer has started and this server should close
function Step-Update {
  $x = $script:upd
  try {
    if ($x.stage -eq 'downloading') {
      if ($x.task.IsCompleted) {
        if ($x.task.IsFaulted -or $x.task.IsCanceled) { Stop-Update 'download-failed' ([string]$x.task.Exception); return $false }
        $x.out.Dispose(); $x.resp.Close()
        $x.got = [long](Get-Item $x.dest).Length
        if ($x.got -lt 1 -or ($x.total -gt 0 -and $x.got -ne $x.total)) { Stop-Update 'download-failed' ('got ' + $x.got + ' of ' + $x.total + ' bytes'); return $false }
        $x.stage = 'installing'; $x.readyAt = Get-Date
      } else {
        $now = [long]$x.out.Position
        if ($now -gt $x.got) { $x.got = $now; $x.movedAt = Get-Date }
        elseif (((Get-Date) - $x.movedAt).TotalSeconds -gt 60) { Stop-Update 'download-failed' 'no data for 60 seconds' }
      }
    }
    elseif ($x.stage -eq 'installing' -and ($x.seen -or ((Get-Date) - $x.readyAt).TotalSeconds -gt 3)) {
      # the app window has been told; start the installer, which starts the new version when it's done
      Log ('Installing update ' + $x.version)
      Start-Process -FilePath $x.dest -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/UPDATE=1'
      return $true
    }
  } catch { Stop-Update $(if ($x.stage -eq 'installing') { 'install-failed' } else { 'download-failed' }) $_.Exception.Message }
  return $false
}
function LoginPage([string]$msg) {
@"
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Your Household Budget</title>
<style>body{margin:0;min-height:100vh;display:grid;place-items:center;font:15px system-ui,'Segoe UI',sans-serif;background:#f3f5f2;color:#1d2b4f}
form{background:#fff;padding:32px;border-radius:12px;border:1px solid #dbe2dd;width:300px;text-align:center}
h1{font-size:20px;margin:0 0 18px}input{width:100%;box-sizing:border-box;font-size:22px;text-align:center;letter-spacing:.3em;padding:10px;border:1px solid #c3cec7;border-radius:8px}
button{margin-top:14px;width:100%;padding:10px;border:0;border-radius:8px;background:#1d2b4f;color:#fff;font-size:15px;font-weight:600;cursor:pointer}.err{color:#b3261e;margin-top:10px}</style></head>
<body><form method="post" action="login"><h1>Your Household Budget</h1>
<input name="pin" type="password" inputmode="numeric" autofocus autocomplete="current-password" placeholder="PIN"><button>Open</button><div class="err">$msg</div></form></body></html>
"@
}
function IsLocal($req) { $req.IsLocal -and $env:BUDGET_TEST_REMOTE -ne '1' }
function IsAuthed($req) {
  if (IsLocal $req) { return $true }
  $ck = $req.Cookies['budget_pin']
  return ($ck -ne $null -and $config.pin -and $ck.Value -eq $config.pin)
}

$failed = @{}
$lastPing = Get-Date; $pinged = $false
$ctxTask = $listener.BeginGetContext($null, $null)
while ($listener.IsListening) {
  if ($upd -and $upd.stage -ne 'failed') { if (Step-Update) { Log 'Stopping for update.'; break } }
  if (-not $ctxTask.AsyncWaitHandle.WaitOne(1000)) {
    if ($openIfQuietAt -and (Get-Date) -gt $openIfQuietAt) { $openIfQuietAt = $null; if (-not $pinged) { Open-AppWindow } }
    # app mode: stop once no window has checked in for 3 minutes (minimized windows only check in about once a minute)
    if ($App -and $pinged -and ((Get-Date) - $lastPing).TotalSeconds -gt 180) { Log 'No app window open; stopping.'; break }
    continue
  }
  try { $ctx = $listener.EndGetContext($ctxTask) } catch { $ctxTask = $listener.BeginGetContext($null, $null); continue }
  $ctxTask = $listener.BeginGetContext($null, $null)
  $req = $ctx.Request
  $res = $ctx.Response
  try {
    $path = $req.Url.AbsolutePath
    $ip = $req.RemoteEndPoint.Address.ToString()
    $bid = $req.QueryString['b']
    if ($path -eq '/login' -and $req.HttpMethod -eq 'POST') {
      $body = ReadBody $req
      $pin = [System.Uri]::UnescapeDataString(($body -replace '^.*?pin=', '' -replace '&.*$', '').Replace('+', ' '))
      if ($failed[$ip] -ge 10) { SendText $res 429 (LoginPage 'Too many tries. Ask the budget owner to restart the app.') 'text/html' }
      elseif ($config.pin -and $pin -eq $config.pin) {
        $res.Headers.Add('Set-Cookie', "budget_pin=$($config.pin); Path=/; Max-Age=31536000; HttpOnly; SameSite=Strict")
        $res.Redirect('/'); $failed[$ip] = 0
      } else { $failed[$ip] = 1 + [int]$failed[$ip]; SendText $res 401 (LoginPage 'Wrong PIN') 'text/html' }
    }
    elseif (-not (IsAuthed $req)) {
      if ($path -eq '/' -or $path -eq '/budget.html' -or $path -eq '/login') { SendText $res 200 (LoginPage '') 'text/html' }
      else { SendText $res 401 '{"error":"login required"}' }
    }
    elseif ($path -eq '/api/ping') { $lastPing = Get-Date; $pinged = $true; SendText $res 200 '{"ok":true}' }
    elseif ($path -eq '/api/license') {
      if ($req.HttpMethod -ne 'POST') { SendText $res 200 (J @{ ok = [bool](Licensed); why = $licWhy }) }
      elseif (-not (IsLocal $req) -or $req.Headers['X-Budget-App'] -ne '1') { SendText $res 403 '{"error":"only on the budget computer"}' }
      else {
        $o = (ReadBody $req) | ConvertFrom-Json
        if ($o.remove) { $err = Remove-License; SendText $res 200 (J @{ ok = (-not $err); error = $err }) }
        else { $a = Unlock-License ([string]$o.key); SendText $res 200 (J @{ ok = (-not $a.error); error = $a.error; limit = $a.limit }) }
      }
    }
    elseif (-not (Licensed)) {
      # nothing else is served without a license: no app, no budget data
      if ($path -eq '/' -or $path -eq '/budget.html') {
        if (IsLocal $req) { Send $res 200 ([System.IO.File]::ReadAllBytes((Join-Path $root 'license.html'))) 'text/html; charset=utf-8' }
        else { SendText $res 200 'Enter the license key on the computer that runs Your Household Budget.' 'text/plain' }
      } else { SendText $res 402 '{"error":"license"}' }
    }
    elseif ($path -eq '/' -or $path -eq '/budget.html') {
      Send $res 200 ([System.IO.File]::ReadAllBytes($appFile)) 'text/html; charset=utf-8'
    }
    elseif ($path -match '^/logos/([a-z0-9][a-z0-9.\-]{1,80}\.[a-z]{2,24})\.png$') {
      $f = Join-Path $logoDir "$($Matches[1]).png"
      if (-not (Test-Path $f)) { $f = Join-Path (Join-Path $root 'logos') "$($Matches[1]).png" }
      if (Test-Path $f) { Send $res 200 ([System.IO.File]::ReadAllBytes($f)) 'image/png' } else { SendText $res 404 '{"error":"no logo"}' }
    }
    elseif ($path -eq '/api/info') {
      SendText $res 200 (J @{ version = $appVersion; user = $env:USERNAME; local = [bool](IsLocal $req); lan = $config.lan; hasPin = [bool]$config.pin; sandbox = [bool]$config.sandbox; license = $(if (Lic-On) { @{ name = $licState.name; key = $licState.key } } else { $null }); urls = @(if ($config.lan) { LanUrls }); port = $port })
    }
    elseif ($path -eq '/api/sandbox-made' -and $req.HttpMethod -eq 'POST') {
      # the app builds the made-up Sandbox budget once per computer; remember that so it isn't re-made if deleted
      if ($req.Headers['X-Budget-App'] -ne '1') { SendText $res 403 '{"error":"forbidden"}' } else { $config.sandbox = $true; Save-Config; SendText $res 200 '{"ok":true}' }
    }
    elseif ($path -eq '/api/logo-find') {
      $n = [string]$req.QueryString['name']; $tw = [string]$req.QueryString['town']; if ($tw.Length -gt 60) { $tw = '' }
      if (-not $n -or $n.Length -gt 60) { SendText $res 400 '{"error":"bad name"}' } else { SendText $res 200 (J @{ domain = (Find-Logo $n $tw) }) }
    }
    elseif ($path -eq '/api/update-info') { SendText $res 200 (J (Get-UpdateInfo ([bool]$req.QueryString['force']))) }
    elseif ($path -eq '/api/update' -and $req.HttpMethod -eq 'POST') {
      if (-not (IsLocal $req) -or $req.Headers['X-Budget-App'] -ne '1') { SendText $res 403 '{"error":"only on the budget computer"}' }
      else {
        $err = Start-Update
        if ($err) { SendText $res 200 (J @{ ok = $false; error = $err }) }
        else { SendText $res 200 '{"ok":true}' }
      }
    }
    elseif ($path -eq '/api/update-progress') {
      if (-not $upd) { SendText $res 200 '{"stage":"none"}' }
      else { SendText $res 200 (J @{ stage = $upd.stage; got = $upd.got; total = $upd.total; error = $upd.error }); if ($upd.stage -eq 'installing') { $upd.seen = $true } }
    }
    elseif ($path -eq '/api/allow-network' -and $req.HttpMethod -eq 'POST') {
      # one-time Windows permission for local hosting; Windows shows its own "allow changes?" prompt
      if (-not (IsLocal $req) -or $req.Headers['X-Budget-App'] -ne '1') { SendText $res 403 '{"error":"forbidden"}' }
      else {
        try { $p = Start-Process powershell -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $root 'allow-network.ps1') + '"'), '-Port', $port
              SendText $res 200 (J @{ ok = ($p.ExitCode -eq 0) }) }
        catch { SendText $res 200 '{"ok":false,"error":"declined"}' }
      }
    }
    elseif ($path -eq '/api/fetch-image') {
      # picture from a link the user pasted (for a merchant logo); images only, up to 3 MB
      $u = [string]$req.QueryString['url']
      if ($u -notmatch '^https?://[^\s/]+') { SendText $res 400 '{"error":"bad link"}' }
      else {
        try {
          [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
          $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 3 -UserAgent 'Mozilla/5.0 YourHouseholdBudget' -Uri $u
          $type = [string]$r.Headers['Content-Type']
          $bytes = $r.RawContentStream.ToArray()
          if ($type -notmatch '^image/' -or $bytes.Length -gt 3MB -or $bytes.Length -lt 50) { SendText $res 415 '{"error":"not an image"}' }
          else { Send $res 200 $bytes $type }
        } catch { SendText $res 502 '{"error":"could not download"}' }
      }
    }
    elseif ($path -eq '/api/budgets') { SendText $res 200 (J @{ budgets = @(BudgetList) }) }
    elseif ($path -eq '/api/lan' -and $req.HttpMethod -eq 'POST') {
      if (-not (IsLocal $req)) { SendText $res 403 '{"error":"only on the budget computer"}' }
      elseif ($req.Headers['X-Budget-App'] -ne '1') { SendText $res 403 '{"error":"forbidden"}' }
      else {
        $o = (ReadBody $req) | ConvertFrom-Json
        if ($o.pin) { if ([string]$o.pin -notmatch '^\d{4,12}$') { SendText $res 400 '{"error":"bad-pin"}'; continue }; $config.pin = [string]$o.pin }
        if ($o.on -and -not $config.pin) { SendText $res 400 '{"error":"needs-pin"}' }
        else {
          $err = Set-Lan ([bool]$o.on)
          if ($err) { SendText $res 200 (J @{ ok = $false; error = $err }) }
          else { Log ('Network sharing ' + $(if ($o.on) { 'on' } else { 'off' })); SendText $res 200 (J @{ ok = $true; lan = $config.lan; urls = @(if ($config.lan) { LanUrls }) }) }
        }
      }
    }
    elseif ($path -eq '/api/version') { SendText $res 200 ('{"version":"' + (DataVersion (BudgetFile $bid)) + '"}') }
    elseif ($path -eq '/api/backups') {
      # the daily backups of this budget, newest first (each is the budget as it was before that day's first save)
      $null = BudgetFile $bid; $dir = Join-Path $backupRoot $bid
      $list = @(if (Test-Path $dir) { Get-ChildItem $dir -Filter 'budget-*.json' | Sort-Object Name -Descending | ForEach-Object { @{ file = $_.Name; bytes = $_.Length; saved = $_.LastWriteTime.ToString('s'); count = [regex]::Matches([System.IO.File]::ReadAllText($_.FullName, $utf8), '"desc"\s*:\s*"').Count } } })
      SendText $res 200 (J @{ backups = $list })
    }
    elseif ($path -eq '/api/restore' -and $req.HttpMethod -eq 'POST') {
      $name = [string]$req.QueryString['f']; $f = BudgetFile $bid; $src = Join-Path (Join-Path $backupRoot $bid) $name
      if ($req.Headers['X-Budget-App'] -ne '1') { SendText $res 403 '{"error":"forbidden"}' }
      elseif ($name -notmatch '^budget-[0-9A-Za-z-]{10,40}\.json$' -or -not (Test-Path $src)) { SendText $res 404 '{"error":"no such backup"}' }
      else {
        try {
          Assert-Json ([System.IO.File]::ReadAllText($src, $utf8))   # never restore a broken file
          # keep the current version first, so a restore can itself be undone from the same list
          if (Test-Path $f) { Copy-Item $f (Join-Path (Join-Path $backupRoot $bid) ('budget-' + (Get-Date -Format 'yyyy-MM-dd') + '-before-restore-' + (Get-Date -Format 'HHmmss') + '.json')) }
          Copy-Item $src $f -Force; Log ('Restored ' + $bid + ' from ' + $name)
          SendText $res 200 '{"ok":true}'
        } catch { SendText $res 500 (J @{ error = $_.Exception.Message }) }
      }
    }
    elseif ($path -eq '/api/data' -and $req.HttpMethod -eq 'GET') {
      $f = BudgetFile $bid
      if (Test-Path $f) { $res.Headers.Add('X-Data-Version', (DataVersion $f)); Send $res 200 ([System.IO.File]::ReadAllBytes($f)) 'application/json; charset=utf-8' }
      else { SendText $res 404 '{"error":"no data file yet"}' }
    }
    elseif ($path -eq '/api/data' -and $req.HttpMethod -eq 'PUT') {
      # Custom header blocks other websites from writing here (they can't send it cross-origin).
      $f = BudgetFile $bid
      if ($req.Headers['X-Budget-App'] -ne '1') { SendText $res 403 '{"error":"forbidden"}' }
      elseif ($req.Headers['X-Base-Version'] -and $req.Headers['X-Base-Version'] -ne (DataVersion $f)) {
        SendText $res 409 ('{"error":"changed elsewhere","version":"' + (DataVersion $f) + '"}')   # someone else saved first
      }
      else {
        $body = ReadBody $req
        Assert-Json $body   # throws if the JSON is broken, so a bad save never replaces good data
        Backup-Today $bid $f
        $tmp = $f + '.tmp'
        [System.IO.File]::WriteAllText($tmp, $body, $utf8)
        Move-Item -Force $tmp $f
        SendText $res 200 ('{"ok":true,"version":"' + (DataVersion $f) + '"}')
      }
    }
    else { SendText $res 404 '{"error":"not found"}' }
  }
  catch {
    Log ('Error: ' + $_.Exception.Message)
    try { SendText $res 500 ('{"error":' + (ConvertTo-Json $_.Exception.Message) + '}') } catch {}
  }
  finally { try { $res.Close() } catch {} }
}
try { $listener.Stop() } catch {}
