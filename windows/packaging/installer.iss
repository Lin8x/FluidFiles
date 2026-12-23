; Windows installer for FluidFiles (Inno Setup 6).
;   iscc /DVersion=0.1.0 windows\packaging\installer.iss
#ifndef Version
  #define Version "0.0.0"
#endif

[Setup]
AppId={{5B1D1C8E-8F3A-4F0E-9A51-3F6C2A7E1D47}
AppName=FluidFiles
AppVersion={#Version}
AppPublisher=Lin8x
AppPublisherURL=https://github.com/Lin8x/FluidFiles
DefaultDirName={autopf}\FluidFiles
DefaultGroupName=FluidFiles
DisableProgramGroupPage=yes
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\..\out
OutputBaseFilename=FluidFiles_{#Version}_windows-x64-setup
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

; Shortcuts made before the app was renamed in 0.3.0.
[InstallDelete]
Type: files; Name: "{autoprograms}\FluidTransfer.lnk"
Type: files; Name: "{autodesktop}\FluidTransfer.lnk"

[Icons]
Name: "{autoprograms}\FluidFiles"; Filename: "{app}\fluidtransfer.exe"; AppUserModelID: "Lin8x.FluidTransfer"
Name: "{autodesktop}\FluidFiles"; Filename: "{app}\fluidtransfer.exe"; Tasks: desktopicon; AppUserModelID: "Lin8x.FluidTransfer"

[Run]
Filename: "{app}\fluidtransfer.exe"; Description: "{cm:LaunchProgram,FluidFiles}"; Flags: nowait postinstall skipifsilent
