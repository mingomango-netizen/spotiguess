; Windows installer for Spotiguess (built by GitHub Actions with Inno Setup)
#define AppVersion GetEnv("APP_VERSION")

[Setup]
AppId={{6B1E2F4A-6E3B-4C2D-9C0A-5F1D7A2B9E11}
AppName=Spotiguess
AppVersion={#AppVersion}
AppPublisher=Spotiguess
DefaultDirName={localappdata}\Programs\Spotiguess
DefaultGroupName=Spotiguess
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=Spotiguess-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\spotiguess.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
CloseApplications=force

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\Spotiguess"; Filename: "{app}\spotiguess.exe"
Name: "{userdesktop}\Spotiguess"; Filename: "{app}\spotiguess.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\spotiguess.exe"; Description: "Start Spotiguess"; Flags: nowait postinstall skipifsilent
; After an in-app update (silent install), start the new version again.
Filename: "{app}\spotiguess.exe"; Flags: nowait; Check: WizardSilent
