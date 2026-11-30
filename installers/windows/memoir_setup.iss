; MEMOIR Windows Installer — Inno Setup 6 script
; Builds: MEMOIR-Windows-Setup-v2.0.0.exe
; Requires: Inno Setup 6.x  https://jrsoftware.org/isinfo.php
;
; To compile:
;   iscc installers\windows\memoir_setup.iss
; Or open this file in the Inno Setup IDE and press Compile.
;
; Prerequisites: build the Windows release first:
;   flutter build windows --release
;   --dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_ID=...
;   --dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_SECRET=...

#define MyAppName       "MEMOIR"
#define MyAppVersion    "2.0.0"
#define MyAppPublisher  "MEMOIR"
#define MyAppURL        "https://github.com/thottadijaswanth/Memoir"
#define MyAppExeName    "memoir.exe"
#define MyAppId         "F3B2A1D0-9E8C-4F7B-B6A5-C3D4E5F60718"
#define BuildDir        "..\..\build\windows\x64\runner\Release"
#define OutDir          "..\..\dist\v2.0.0-final"

[Setup]
AppId={{{#MyAppId}}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
LicenseFile=..\..\LICENSE
OutputDir={#OutDir}
OutputBaseFilename=MEMOIR-Windows-Setup-v{#MyAppVersion}
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
; Require Windows 10 or later
MinVersion=10.0
ArchitecturesInstallIn64BitMode=x64
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional icons:"; Flags: unchecked

[Files]
; Include every file in the Release folder (the app + Flutter runtime DLLs)
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"
Name: "{group}\Uninstall {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch {#MyAppName}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Clean up Flutter cache on uninstall (user data is in AppData, not here)
Type: filesandordirs; Name: "{app}"
