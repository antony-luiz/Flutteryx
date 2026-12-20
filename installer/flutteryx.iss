; Flutteryx installer (Inno Setup 6). Build it with tool/build_installer.ps1,
; which passes AppVersion (from pubspec.yaml) and the release folder.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef FileVersion
  #define FileVersion AppVersion
#endif
#ifndef ReleaseDir
  #define ReleaseDir "..\build\windows\x64\runner\Release"
#endif
#ifndef RuntimeDir
  #define RuntimeDir "..\build\installer\runtime"
#endif

#define AppName "Flutteryx"
#define AppExe "flutteryx.exe"
#define AppPublisher "Antony Luiz"

[Setup]
ShowLanguageDialog=no
; Never change AppId: upgrades and the uninstaller find the app by it.
AppId={{6D1B6E7A-2F7B-4C55-9E2B-4C6E1A7F0B11}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
VersionInfoVersion={#FileVersion}
VersionInfoDescription={#AppName} — instalador
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
; Installs for the current user (no admin); the user may choose all users.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=..\build\installer
OutputBaseFilename=Flutteryx-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; The app holds this mutex (single instance): setup asks to close it first.
AppMutex=Flutteryx.SingleInstance
CloseApplications=yes
RestartApplications=no

[Languages]
; English unless Windows is in Portuguese (same rule as the app).
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[CustomMessages]
en.DesktopIcon=Create a desktop shortcut
en.Shortcuts=Shortcuts:
en.OpenApp=Open {#AppName}
ptbr.DesktopIcon=Criar atalho na área de trabalho
ptbr.Shortcuts=Atalhos:
ptbr.OpenApp=Abrir o {#AppName}

[Tasks]
Name: "desktopicon"; Description: "{cm:DesktopIcon}"; GroupDescription: "{cm:Shortcuts}"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Visual C++ runtime next to the exe, so no separate redistributable is needed.
Source: "{#RuntimeDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion

[InstallDelete]
; Old Dart/Flutter assets of a previous version.
Type: filesandordirs; Name: "{app}\data"

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:OpenApp}"; Flags: nowait postinstall skipifsilent
; Silent update started by the app itself: reopen it when done.
Filename: "{app}\{#AppExe}"; Flags: nowait; Check: WizardSilent

; Settings, versions and backups in %APPDATA%\Flutteryx are kept on uninstall.
