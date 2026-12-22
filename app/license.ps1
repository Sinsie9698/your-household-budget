# Licensing. The license server signs a small file saying "this key was unlocked on this PC"; this checks it with the public key, so the app also opens offline.
# These three lines are filled in by license-server\setup.mjs. While they are empty, licensing is off.
$licServer = ''
$licX = ''
$licY = ''

$licFile  = Join-Path $dataDir 'license.txt'
$licState = $null       # what the signed file says, once checked
$licWhy   = ''          # why the app was locked, shown on the key screen

function From-B64([string]$s) { $s = $s.Replace('-', '+').Replace('_', '/'); while ($s.Length % 4) { $s += '=' }; , [Convert]::FromBase64String($s) }
function Lic-On { [bool]($licServer -and $licX -and $licY) }
$licPc = $null
function Lic-Pc {
  if (-not $script:licPc) {
    $id = ''
    try { $id = [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop).MachineGuid } catch {}
    if (-not $id) { try { $id = [System.IO.File]::ReadAllText('/etc/machine-id').Trim() } catch { $id = [Environment]::MachineName } }
    $sha = [System.Security.Cryptography.SHA256]::Create()   # only this scrambled form ever leaves the PC
    $script:licPc = -join ($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes('your-household-budget:' + $id))[0..15] | ForEach-Object { $_.ToString('x2') })
  }
  $script:licPc
}
function Read-License([string]$token) {
  # the signed contents, or nothing if it was changed, isn't ours or belongs to another PC
  try {
    $a = $token.Trim().Split('.'); if ($a.Count -ne 2) { return $null }
    $p = New-Object System.Security.Cryptography.ECParameters
    $p.Curve = [System.Security.Cryptography.ECCurve]::CreateFromFriendlyName('nistP256')
    $q = New-Object System.Security.Cryptography.ECPoint; $q.X = From-B64 $licX; $q.Y = From-B64 $licY; $p.Q = $q
    $ec = [System.Security.Cryptography.ECDsa]::Create($p)
    if (-not $ec.VerifyData([System.Text.Encoding]::UTF8.GetBytes($a[0]), (From-B64 $a[1]), [System.Security.Cryptography.HashAlgorithmName]::SHA256)) { return $null }
    $o = [System.Text.Encoding]::UTF8.GetString((From-B64 $a[0])) | ConvertFrom-Json
    if ([string]$o.pc -ne (Lic-Pc)) { return $null }
    return @{ key = [string]$o.key; name = [string]$o.name; token = $token.Trim() }
  } catch { Log ('License file could not be read: ' + $_.Exception.Message); return $null }
}
function Licensed {
  if (-not (Lic-On)) { return $true }
  if ($script:licState) { return $true }
  if (Test-Path $licFile) { $script:licState = Read-License ([System.IO.File]::ReadAllText($licFile)) }
  return [bool]$script:licState
}
function Lock-License([string]$why) {
  Log ('License locked: ' + $why); $script:licState = $null; $script:licWhy = $why
  if (Test-Path $licFile) { Remove-Item $licFile -Force }
}
function Lic-Call([string]$what, $body) {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $h = @{ 'X-App-Version' = $appVersion }; if ($script:licState) { $h['Authorization'] = 'Bearer ' + $script:licState.token }
  $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 12 -Method Post -Uri "$licServer/api/$what" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ($utf8.GetBytes((ConvertTo-Json $body -Compress)))
  $utf8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json
}
function Unlock-License([string]$key) {
  # returns '' when it worked, or an error code
  try { $r = Lic-Call 'activate' @{ key = $key; pc = (Lic-Pc); label = [Environment]::MachineName; version = $appVersion } }
  catch { Log ('License server: ' + $_.Exception.Message); return @{ error = 'offline' } }
  if (-not $r.ok) { return @{ error = [string]$r.error; limit = [int]$r.limit } }
  $s = Read-License ([string]$r.token); if (-not $s) { return @{ error = 'bad-signature' } }
  [System.IO.File]::WriteAllText($licFile, $s.token, $utf8)
  $script:licState = $s; $script:licWhy = ''; $script:updateCache = $null; Log 'License unlocked'
  return @{ error = '' }
}
function Remove-License {
  try { $r = Lic-Call 'release-pc' @{} } catch { return 'offline' }
  if (-not $r.ok -and $r.error -notin 'revoked', 'removed', 'unknown-key') { return 'offline' }
  Lock-License ''; return ''
}
