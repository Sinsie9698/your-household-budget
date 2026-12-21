' Opens Your Household Budget with no command window: starts the small local server hidden; it opens the app window itself.
' "/afterupdate" (used by the updater) lets an already-open window reconnect instead of opening a second one.
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
extra = ""
If WScript.Arguments.Count > 0 Then
  If LCase(WScript.Arguments(0)) = "/afterupdate" Then extra = " -AfterUpdate"
End If
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & dir & "\budget-server.ps1"" -App" & extra, 0, False
