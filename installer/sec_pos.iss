; SEC POS Windows kurulum sihirbazı (Inno Setup 6).
; GitHub Actions "Windows derle" işi derler: ISCC /DAppVersion=x.y.z installer\sec_pos.iss
; Kurulum yönetici izni istemez (kullanıcının kendi Program dosyalarına kurar).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
; AppId değişmemeli: güncellemeler eski kurulumun üzerine yazılır.
AppId={{8C1D7F52-3B9E-4E8A-9C61-5E2B7A4D9F10}
AppName=SEC POS
AppVersion={#AppVersion}
AppVerName=SEC POS {#AppVersion}
AppPublisher=SEC POS
DefaultDirName={autopf}\SEC POS
DefaultGroupName=SEC POS
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=SEC-POS-Kurulum-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sec_pos.exe
UninstallDisplayName=SEC POS
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"

[Tasks]
; Varsayılan işaretli: masaüstüne kısayol.
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\SEC POS"; Filename: "{app}\sec_pos.exe"
Name: "{autodesktop}\SEC POS"; Filename: "{app}\sec_pos.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\sec_pos.exe"; Description: "{cm:LaunchProgram,SEC POS}"; Flags: nowait postinstall skipifsilent
