[Setup]
AppId={{D4A7C9E2-88B1-4F2A-9C3D-7E5F6A1B2C3D}
AppName=Slot-CD MP3 Player
AppVersion=1.0.0
AppPublisher=Slot-CD Audio
DefaultDirName={autopf}\SlotCDPlayer
DefaultGroupName=Slot-CD MP3 Player
DisableProgramGroupPage=yes
OutputDir=..\build\installer
OutputBaseFilename=SlotCDPlayer_Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Slot-CD MP3 Player"; Filename: "{app}\slot_cd_player.exe"
Name: "{autodesktop}\Slot-CD MP3 Player"; Filename: "{app}\slot_cd_player.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\slot_cd_player.exe"; Description: "{cm:LaunchProgram,Slot-CD MP3 Player}"; Flags: nowait postinstall skipifsilent
