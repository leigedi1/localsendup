#define AppName "localsendup"
#define AppRelease "1.0.5"
#define ExeName "localsendup.exe"
#ifndef ReleaseDir
#define ReleaseDir "..\..\app\build\windows\x64\runner\Release"
#endif

[Setup]
#ifdef SignInstaller
SignTool=MySignTool
SignedUninstaller=yes
#endif
AppId={{39A84162-3D20-44F1-B1AF-204B9C95C73A}
AppName={#AppName}
AppVersion={#AppRelease}
AppVerName={#AppName} {#AppRelease}
VersionInfoVersion=1.0.5.10005
VersionInfoProductVersion=1.0.5.10005
VersionInfoProductTextVersion={#AppRelease}
PrivilegesRequired=lowest
DefaultDirName={code:DefaultPath}
UsePreviousAppDir=yes
DisableDirPage=no
DisableWelcomePage=yes
DisableReadyPage=yes
DisableProgramGroupPage=yes
DisableFinishedPage=yes
ShowLanguageDialog=no
WizardStyle=modern
OutputDir=..\..\test
OutputBaseFilename=localsendup-{#AppRelease}-windows-x64-setup
SetupIconFile=..\..\app\assets\packaging\logo.ico
UninstallDisplayIcon={app}\{#ExeName}
Compression=lzma2/ultra64
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
CloseApplicationsFilter={#ExeName},*.dll
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimplified"; MessagesFile: "..\build\windows\inno\ChineseSimplified.isl"

[Messages]
chinesesimplified.SelectDirLabel3=安装 localsendup {#AppRelease}
english.SelectDirDesc=Choose where to install localsendup.
english.SelectDirLabel3=Install localsendup {#AppRelease}
chinesesimplified.SelectDirDesc=确认安装位置后，点击“安装”。
english.SelectDirBrowseLabel=Installation folder
chinesesimplified.SelectDirBrowseLabel=安装位置
english.ButtonNext=&Install
chinesesimplified.ButtonNext=安装(&I)

[CustomMessages]
english.DesktopLink=Create a desktop shortcut
chinesesimplified.DesktopLink=创建桌面快捷方式

[Files]
Source: "{#ReleaseDir}\localsend_app.exe"; DestDir: "{app}"; DestName: "{#ExeName}"; Flags: ignoreversion
Source: "{#ReleaseDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#ReleaseDir}\driver\*"; DestDir: "{app}\driver"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\build\windows\x64\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\{#AppName}"; Filename: "{app}\{#ExeName}"
Name: "{userdesktop}\{#AppName}"; Filename: "{app}\{#ExeName}"; Check: CreateDesktopLink

[Run]
Filename: "{app}\{#ExeName}"; Flags: nowait skipifsilent; WorkingDir: "{app}"

[Code]
function GetDriveType(Root: String): Cardinal;
  external 'GetDriveTypeW@kernel32.dll stdcall';

var
  PreferredPath: String;
  DesktopLink: TNewCheckBox;

procedure InitializeWizard;
begin
  WizardForm.DiskSpaceLabel.Font.Color := clGrayText;
  WizardForm.SelectDirLabel.Font.Style := [fsBold];
  DesktopLink := TNewCheckBox.Create(WizardForm);
  DesktopLink.Parent := WizardForm.SelectDirPage;
  DesktopLink.Left := WizardForm.DirEdit.Left;
  DesktopLink.Top := WizardForm.DirEdit.Top + WizardForm.DirEdit.Height + ScaleY(16);
  DesktopLink.Width := WizardForm.DirEdit.Width;
  DesktopLink.Caption := CustomMessage('DesktopLink');
  DesktopLink.Visible := not FileExists(ExpandConstant('{userdesktop}\{#AppName}.lnk'));
  DesktopLink.Checked := not RegKeyExists(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{39A84162-3D20-44F1-B1AF-204B9C95C73A}_is1') or FileExists(ExpandConstant('{userdesktop}\{#AppName}.lnk'));
end;

function CreateDesktopLink: Boolean;
begin
  Result := DesktopLink.Checked;
end;

function CanCreateFolder(Root: String): Boolean;
var
  Probe: String;
begin
  Probe := Root + '.localsendup-probe-' + IntToStr(Random(1000000000));
  Result := CreateDir(Probe);
  if Result then RemoveDir(Probe);
end;

function DefaultPath(Param: String): String;
var
  Letter: Integer;
  Root, Folder: String;
  FreeBytes, TotalBytes, Best: Int64;
begin
  if PreferredPath = '' then
  begin
    PreferredPath := ExpandConstant('{localappdata}\Programs\{#AppName}');
    Best := 128 * 1024 * 1024;
    for Letter := 65 to 90 do
    begin
      Root := Chr(Letter) + ':\';
      if (Letter <> 67) and (GetDriveType(Root) = 3) then
      begin
        Folder := Root + '{#AppName}';
        if GetSpaceOnDisk64(Root, FreeBytes, TotalBytes) and (FreeBytes > Best) then
        begin
          if (DirExists(Folder) and CanCreateFolder(Folder + '\')) or
             (not DirExists(Folder) and not FileExists(Folder) and CanCreateFolder(Root)) then
          begin
            PreferredPath := Folder;
            Best := FreeBytes;
          end;
        end;
      end;
    end;
    Log('Recommended folder: ' + PreferredPath);
  end;
  Result := PreferredPath;
end;

function RegisterWindowMessageW(lpString: String): Cardinal;
  external 'RegisterWindowMessageW@user32.dll stdcall';

function PostMessageW(hWnd: HWND; Msg: Cardinal; wParam: LongInt; lParam: LongInt): Boolean;
  external 'PostMessageW@user32.dll stdcall';

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  MsgId: Cardinal;
  I: Integer;
begin
  MsgId := RegisterWindowMessageW('localsendup_shutdown_request');
  if MsgId <> 0 then
    PostMessageW(HWND_BROADCAST, MsgId, 0, 0);
  // Give the running app up to 2s to exit gracefully.
  for I := 0 to 39 do
  begin
    if FindWindowByWindowName('{#AppName}') = 0 then
      Break;
    Sleep(50);
  end;
  Result := '';
end;

function NeedsAoaDriver: Boolean;
var
  ResultCode: Integer;
begin
  Result := True;
  if Exec(ExpandConstant('{app}\driver\lsu_aoa_driver.exe'), '--check', '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
    Result := (ResultCode <> 0);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
begin
  if (CurStep = ssPostInstall) and (not WizardSilent) and NeedsAoaDriver then
  begin
    ShellExec('runas', ExpandConstant('{app}\driver\lsu_aoa_driver.exe'), '--install', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  Command, LinkPath, ExePath: String;
  Shell, Shortcut: Variant;
begin
  if Step <> usPostUninstall then Exit;
  ExePath := ExpandConstant('{app}\{#ExeName}');
  if RegQueryStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', '{#AppName}', Command) then
    if (CompareText(RemoveQuotes(Command), ExePath) = 0) or
       (CompareText(Command, '"' + ExePath + '" --hidden') = 0) then
      RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', '{#AppName}');
  LinkPath := ExpandConstant('{sendto}\{#AppName}.lnk');
  if FileExists(LinkPath) then
  begin
    try
      Shell := CreateOleObject('WScript.Shell');
      Shortcut := Shell.CreateShortcut(LinkPath);
      if CompareText(Shortcut.TargetPath, ExePath) = 0 then DeleteFile(LinkPath);
    except
      Log(GetExceptionMessage);
    end;
  end;
end;
