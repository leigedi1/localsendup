#define AppName "localsendup"
#define AppRelease "0.0.3-beta.1"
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
VersionInfoVersion=0.0.3.6
VersionInfoProductVersion=0.0.3.6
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
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimplified"; MessagesFile: "..\build\windows\inno\ChineseSimplified.isl"

[Messages]
english.SelectDirDesc=Install localsendup or choose a different folder.
chinesesimplified.SelectDirDesc=点击“安装”即可开始，也可以先更改安装位置。
english.SelectDirBrowseLabel=Use the suggested location or browse for another folder.
chinesesimplified.SelectDirBrowseLabel=已为你推荐安装位置。如需更改，请点击“浏览”。
english.ButtonNext=&Install
chinesesimplified.ButtonNext=安装(&I)

[Files]
Source: "{#ReleaseDir}\localsend_app.exe"; DestDir: "{app}"; DestName: "{#ExeName}"; Flags: ignoreversion
Source: "{#ReleaseDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\build\windows\x64\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\{#AppName}"; Filename: "{app}\{#ExeName}"
Name: "{userdesktop}\{#AppName}"; Filename: "{app}\{#ExeName}"

[Run]
Filename: "{app}\{#ExeName}"; Flags: nowait skipifsilent; WorkingDir: "{app}"

[Code]
function GetDriveType(Root: String): Cardinal;
  external 'GetDriveTypeW@kernel32.dll stdcall';

var
  PreferredPath: String;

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
