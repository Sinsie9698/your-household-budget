; Installer for Your Household Budget (Inno Setup 6).
; GitHub builds this automatically for each release (see .github/workflows/release.yml) and passes the version in.
; Local build: ISCC.exe "installer\Your Household Budget.iss"  (setup .exe lands in installer\Output)
;
; Installs for the current Windows user (no administrator prompt) into %LOCALAPPDATA%\Programs\Your Household Budget,
; with desktop and Start menu icons. Each user's budgets live in %APPDATA%\Your Household Budget,
; so installing an update or uninstalling never touches them.
; The app updates itself by running this installer silently with /UPDATE=1.

#define AppName "Your Household Budget"
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{7C1E3B52-4F7A-4D0B-9C21-5A3F6E8B2D41}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppName}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=Output
OutputBaseFilename=YourHouseholdBudget-Setup-{#AppVersion}
SetupIconFile=..\app\app.ico
UninstallDisplayIcon={app}\app.ico
UninstallDisplayName={#AppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=no

[Tasks]
Name: "desktopicon"; Description: "Put an icon on the desktop"; GroupDescription: "Icons:"

[Files]
Source: "..\app\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autodesktop}\{#AppName}"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\Your Household Budget.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\app.ico"; Tasks: desktopicon
Name: "{group}\{#AppName}"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\Your Household Budget.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\app.ico"

[Run]
; normal install: offer to open it at the end
Filename: "{sys}\wscript.exe"; Parameters: """{app}\Your Household Budget.vbs"""; Description: "Open {#AppName} now"; Flags: postinstall nowait skipifsilent
; silent update from inside the app: start the new version; the window that was open reconnects to it
Filename: "{sys}\wscript.exe"; Parameters: """{app}\Your Household Budget.vbs"" /afterupdate"; Flags: nowait; Check: IsAppUpdate

[UninstallRun]
; removes the local-hosting permission if it was ever given (asks Windows only when there is something to remove)
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""{app}\allow-network.ps1"" -Remove"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveNetwork"

[Code]
function IsAppUpdate: Boolean;
begin
  Result := ExpandConstant('{param:UPDATE|0}') = '1';
end;
