; Windows installer for FluidTransfer (Inno Setup 6).
;   iscc /DVersion=0.1.0 windows\packaging\installer.iss
#ifndef Version
  #define Version "0.0.0"
#endif

[Setup]
AppId={{5B1D1C8E-8F3A-4F0E-9A51-3F6C2A7E1D47}
AppName=FluidTransfer
AppVersion={#Version}
AppPublisher=Lin8x
AppPublisherURL=https://github.com/Lin8x/FluidTransfer
DefaultDirName={autopf}\FluidTransfer
DefaultGroupName=FluidTransfer
DisableProgramGroupPage=yes
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\..\out
OutputBaseFilename=FluidTransfer_{#Version}_windows-x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\fluidtransfer.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\..\LICENSE

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\FluidTransfer"; Filename: "{app}\fluidtransfer.exe"; AppUserModelID: "Lin8x.FluidTransfer"
Name: "{autodesktop}\FluidTransfer"; Filename: "{app}\fluidtransfer.exe"; Tasks: desktopicon; AppUserModelID: "Lin8x.FluidTransfer"

[Run]
Filename: "{app}\fluidtransfer.exe"; Description: "{cm:LaunchProgram,FluidTransfer}"; Flags: nowait postinstall skipifsilent
