; 관리자 권한 없이 현재 사용자에게만 설치한다. build.ps1이 부른다.
#define App "..\build\win\EKRadio.exe"
#define Version GetStringFileInfo(App, "ProductVersion")

[Setup]
AppId=EKRadio
AppName=EKRadio - ETS2 Korea Radio
AppVersion={#Version}
AppPublisher=YUCHANOH
AppPublisherURL=https://github.com/YUCHANOH/EKRadio
DefaultDirName={autopf}\EKRadio
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
AppMutex=EKRadio
OutputDir=..\build
OutputBaseFilename=EKRadio-{#Version}-Setup
SetupIconFile=EKRadio.ico
UninstallDisplayIcon={app}\EKRadio.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes

[Languages]
Name: "ko"; MessagesFile: "compiler:Languages\Korean.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[Files]
Source: "..\build\win\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\EKRadio"; Filename: "{app}\EKRadio.exe"
Name: "{autodesktop}\EKRadio"; Filename: "{app}\EKRadio.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\EKRadio.exe"; Description: "{cm:LaunchProgram,EKRadio}"; Flags: nowait postinstall skipifsilent
