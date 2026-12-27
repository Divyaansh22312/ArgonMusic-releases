; =====================================================================
; ArgonMusic Windows Installer Script (Inno Setup 6)
; =====================================================================
#define MyAppName "ArgonMusic"
#ifndef MyAppVersion
  #ifdef AppVersion
    #define MyAppVersion AppVersion
  #else
    #define MyAppVersion "2.14.5"
  #endif
#endif
#define MyAppPublisher "ArgonMusic Project"
#define MyAppURL "https://argonmusic.vercel.app"
#define MyAppExeName "argonmusic.exe"
#define MyAppId "{600CE294-87A4-48FE-9507-6B101E90E9B0}"

[Setup]
AppId={{#MyAppId}}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
CloseApplications=force
CloseApplicationsFilter=argonmusic.exe
LicenseFile=..\..\docs\LICENSE.txt
OutputDir=..\..\dist
OutputBaseFilename=ArgonMusic-Setup-x64-v{#MyAppVersion}
SetupIconFile=..\..\app\windows\runner\resources\app_icon.ico
Compression=zip
SolidCompression=no
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
ArchitecturesAllowed=x64compatible
UninstallDisplayIcon={app}\{#MyAppExeName}
ChangesAssociations=yes
VersionInfoVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Installer
VersionInfoCopyright=Copyright (C) 2026 {#MyAppPublisher}
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "associate_lossless"; Description: "Associate Lossless Audio Formats (.flac, .wav, .alac)"; GroupDescription: "File Associations:"; Flags: checkedonce
Name: "associate_compressed"; Description: "Associate Common Audio Formats (.mp3, .m4a, .ogg, .opus, .aac)"; GroupDescription: "File Associations:"; Flags: unchecked

[Files]
; Main Flutter application and native DLLs (rust_core.dll, flutter_windows.dll, sqlite3.dll, etc.)
Source: "..\..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "webview_window_WebView2,webview_window_WebView2\*,logs,logs\*"

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

; File associations for high-fidelity audio types
[Registry]
; .flac association
Root: HKA; Subkey: "Software\Classes\.flac"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_lossless
; .wav association
Root: HKA; Subkey: "Software\Classes\.wav"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_lossless
; .alac association
Root: HKA; Subkey: "Software\Classes\.alac"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_lossless
; .mp3 association
Root: HKA; Subkey: "Software\Classes\.mp3"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_compressed
; .m4a association
Root: HKA; Subkey: "Software\Classes\.m4a"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_compressed
; .ogg association
Root: HKA; Subkey: "Software\Classes\.ogg"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_compressed
; .opus association
Root: HKA; Subkey: "Software\Classes\.opus"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_compressed
; .aac association
Root: HKA; Subkey: "Software\Classes\.aac"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic.AudioFile"; Flags: uninsdeletevalue; Tasks: associate_compressed

; Class definition and shell verb
Root: HKA; Subkey: "Software\Classes\ArgonMusic.AudioFile"; ValueType: string; ValueName: ""; ValueData: "ArgonMusic Audio File"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\ArgonMusic.AudioFile\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName},0"
Root: HKA; Subkey: "Software\Classes\ArgonMusic.AudioFile\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""
Root: HKA; Subkey: "Software\Classes\ArgonMusic.AudioFile\shell\play"; ValueType: string; ValueName: ""; ValueData: "Play in ArgonMusic"
Root: HKA; Subkey: "Software\Classes\ArgonMusic.AudioFile\shell\play\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall
