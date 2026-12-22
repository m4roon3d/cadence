; Cadence for Windows installer, built by Inno Setup in CI.
#define AppVersion GetEnv("CADENCE_VERSION")
[Setup]
AppId={{6F1C2C4E-9A51-4C1B-9E7E-CADE0CE0A001}
AppName=Cadence
AppVersion={#AppVersion}
AppPublisher=m4roon3d
DefaultDirName={autopf}\Cadence
DefaultGroupName=Cadence
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\out
OutputBaseFilename=CadenceSetup
SetupIconFile=assets\app_icon.ico
UninstallDisplayIcon={app}\cadence_desktop.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Cadence"; Filename: "{app}\cadence_desktop.exe"
Name: "{autodesktop}\Cadence"; Filename: "{app}\cadence_desktop.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Put Cadence on the desktop"; Flags: unchecked

[Run]
Filename: "{app}\cadence_desktop.exe"; Description: "Open Cadence now"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "taskkill"; Parameters: "/im cadence_desktop.exe /f"; Flags: runhidden; RunOnceId: "StopCadence"
