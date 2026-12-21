# One-time Windows permission so Your Household Budget can share itself with other devices on your home network.
# Needs administrator rights: the app runs it the first time local hosting is turned on, and Windows asks to allow it.
# -Remove takes the permission away again (the uninstaller runs that).
param([switch]$Remove, [int]$Port = 5179)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($Remove -and -not ((netsh http show urlacl url="http://+:$Port/") -match 'Reserved URL') -and -not (Get-NetFirewallRule -DisplayName 'Your Household Budget' -ErrorAction SilentlyContinue)) { exit 0 }   # nothing to remove
if (-not $isAdmin) {
  $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Port', $Port); if ($Remove) { $a += '-Remove' }
  Start-Process powershell -Verb RunAs -ArgumentList $a; exit
}
$url = "http://+:$Port/"
$rule = 'Your Household Budget'
netsh http delete urlacl url=$url 2>$null | Out-Null
Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue | Remove-NetFirewallRule
if (-not $Remove) {
  # allow any signed-in user to listen on the port (SDDL "WD" = Everyone, works in every Windows language)
  netsh http add urlacl url=$url sddl='D:(A;;GX;;;WD)' | Out-Null
  New-NetFirewallRule -DisplayName $rule -Direction Inbound -Protocol TCP -LocalPort $Port -Profile Private -Action Allow | Out-Null
}
