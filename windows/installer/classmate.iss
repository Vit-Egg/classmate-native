; Instalátor Classmate pro Windows (Inno Setup 6).
; Sestavení: tool\package_windows.ps1 (nejdřív flutter build windows --release).
; Instaluje se jen pro aktuálního uživatele – nepotřebuje práva správce.

#ifndef AppVersion
  #define AppVersion "2.0.0"
#endif
#define AppName "Classmate"
#define Source "..\..\build\windows\x64\runner\Release"

[Setup]
AppId={{8C2F4E61-3B7A-4C1D-9E55-6A0D2B9F7C13}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=vitegg
AppPublisherURL=https://classmate.buzz
DefaultDirName={localappdata}\Programs\Classmate
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\dist
OutputBaseFilename=Classmate-Setup-{#AppVersion}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\classmate.exe
UninstallDisplayName={#AppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "cs"; MessagesFile: "compiler:Languages\Czech.isl"

[Tasks]
Name: "desktopicon"; Description: "Vytvořit zástupce na ploše"; GroupDescription: "Zástupci:"

[Files]
Source: "{#Source}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\classmate.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\classmate.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\classmate.exe"; Description: "Spustit Classmate"; Flags: nowait postinstall skipifsilent
; aktualizace z aplikace (tichá instalace) Classmate po dokončení znovu otevře
Filename: "{app}\classmate.exe"; Flags: nowait; Check: WizardSilent
