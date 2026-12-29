; Medixmart Plus — Windows Installer Script (Inno Setup 6)
; Invoked automatically by deployment/windows/build-release.ps1 when ISCC.exe is installed,
; or compiled manually after `flutter build windows --release`:
;   ISCC.exe /DMyAppVersion=1.0.0 /DMyAppBuild=1 /DBuildOutputDir=..\..\medixmart_app\build\windows\x64\runner\Release /DOutputDir=..\..\output\releases\windows medixmart-plus.iss

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

#ifndef MyAppBuild
  #define MyAppBuild "1"
#endif

#ifndef BuildOutputDir
  #define BuildOutputDir "..\..\medixmart_app\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\..\output\releases\windows"
#endif

#ifndef IconFile
  #define IconFile "..\..\medixmart_app\windows\runner\resources\app_icon.ico"
#endif

#define MyAppName "Medixmart Plus"
#define MyAppPublisher "MedixMart Pharmacy"
#define MyAppExeName "MedixmartPlus.exe"

[Setup]
; Fixed GUID preserves in-place upgrades and Windows DPAPI settings across 1.x releases.
AppId={{7E8C1E3A-6A52-4F4F-9C9F-1B42A9F8D301}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion} (Build {#MyAppBuild})
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir={#OutputDir}
OutputBaseFilename=MedixmartPlus-Setup-v{#MyAppVersion}-build{#MyAppBuild}-x64
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes
RestartApplications=no
VersionInfoVersion={#MyAppVersion}.{#MyAppBuild}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Installer
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildOutputDir}\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BuildOutputDir}\*"; DestDir: "{app}"; Excludes: "{#MyAppExeName}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
function HasVCRedistX64(): Boolean;
var
  Installed: Cardinal;
begin
  Result :=
    (RegQueryDWordValue(HKLM, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) and (Installed = 1)) or
    (RegQueryDWordValue(HKLM, 'SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) and (Installed = 1));
end;

function InitializeSetup(): Boolean;
begin
  Result := True;
  if not HasVCRedistX64() then
  begin
    if SuppressibleMsgBox(
      'Microsoft Visual C++ 2015-2022 Redistributable (x64) was not detected on this computer.' + #13#10 + #13#10 +
      'Medixmart Plus requires the x64 Visual C++ runtime to launch on a clean Windows PC. ' +
      'You can download vc_redist.x64.exe from Microsoft Support.' + #13#10 + #13#10 +
      'Continue installing Medixmart Plus anyway?',
      mbConfirmation, MB_YESNO, IDYES) = IDNO then
    begin
      Result := False;
    end;
  end;
end;
