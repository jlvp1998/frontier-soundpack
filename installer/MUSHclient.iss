; Starfall Frontier MUSHclient installer (Inno Setup 6).
; Build with installer\build-installer.ps1 (it makes the staging folder from git HEAD).
;
; Command line used by MUSHclient's own updater (mushupdate / Help > Check for Updates):
;   MUSHclient-Setup.exe /SILENT /SUPPRESSMSGBOXES /NORESTART /RELAUNCH=1 /WAITPID=<pid> /DIR="<folder>"
;   /WAITPID=n   wait (up to 60 s) for that MUSHclient process to close first
;   /RELAUNCH=1  start MUSHclient again when a silent install is done
; A /VERYSILENT install without /RELAUNCH=1 starts nothing (used for testing).
;
; The game sounds (worlds\frontier\sounds, about 340 MB) are NOT in this installer.
; A new install downloads them at the end with updater\update.ps1 (the same thing
; spupdate does). Updates keep the sounds already there.

#define AppName "Starfall Frontier (MUSHclient)"
#ifndef AppVersion
  #define AppVersion "1.1.0"
#endif
#ifndef StagingDir
  #define StagingDir "build\stage"
#endif
#ifndef OutDir
  #define OutDir "build"
#endif

[Setup]
AppId={{DA1EFCB1-5F47-473C-AE94-E75419924B7A}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Starfall Frontier
AppPublisherURL=https://adultlife.chrisduffley.com/starfallfrontier/
; MUSHclient writes into its own folder, so not Program Files (and not OneDrive Documents)
DefaultDirName={%USERPROFILE}\Starfall Frontier MUSHclient
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DirExistsWarning=no
PrivilegesRequired=lowest
OutputDir={#OutDir}
OutputBaseFilename=MUSHclient-Setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
SetupIconFile={#StagingDir}\mushclient.ico
UninstallDisplayIcon={app}\MUSHclient.exe
UninstallDisplayName={#AppName}
CloseApplications=yes
RestartApplications=no
SetupLogging=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Messages]
WelcomeLabel2=This will install the MUSHclient game client for Starfall Frontier, with the Starfall Frontier soundpack, on your computer.%n%nIf you already have it, pick the same folder: your worlds, settings and logs are kept.

[Tasks]
Name: "desktopicon"; Description: "Make a desktop shortcut"; GroupDescription: "Shortcuts:"

[Dirs]
Name: "{app}\logs"
Name: "{app}\worlds\plugins\state"

[Files]
; Program files. Players' own settings are left out here and added below only if missing.
Source: "{#StagingDir}\*"; DestDir: "{app}"; Excludes: "\mushclient_prefs.sqlite,\worlds\world.MCL,\spell\spell.sqlite,\spell\userdict.txt"; Flags: ignoreversion recursesubdirs createallsubdirs
; Your own settings: never replaced, never removed by the uninstaller
Source: "{#StagingDir}\mushclient_prefs.sqlite"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "{#StagingDir}\worlds\world.MCL"; DestDir: "{app}\worlds"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "{#StagingDir}\spell\spell.sqlite"; DestDir: "{app}\spell"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "{#StagingDir}\spell\userdict.txt"; DestDir: "{app}\spell"; Flags: onlyifdoesntexist uninsneveruninstall

[Icons]
Name: "{autoprograms}\Starfall Frontier (MUSHclient)"; Filename: "{app}\MUSHclient.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\Starfall Frontier (MUSHclient)"; Filename: "{app}\MUSHclient.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
; New install with no sounds yet: get them now (same as spupdate). Skipped for silent updates.
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\updater\update.ps1"" -Mode update"; WorkingDir: "{app}\updater"; StatusMsg: "Downloading the game sounds (about 340 MB). This can take several minutes. A small window shows the progress."; Flags: runminimized waituntilterminated skipifsilent; Check: SoundsMissing
Filename: "{app}\MUSHclient.exe"; WorkingDir: "{app}"; Description: "Start Starfall Frontier now"; Flags: nowait postinstall skipifsilent
; Silent update from MUSHclient's updater: start MUSHclient again
Filename: "{app}\MUSHclient.exe"; WorkingDir: "{app}"; Flags: nowait runasoriginaluser; Check: WantRelaunch

[Code]
const
  SYNCHRONIZE = $00100000;

function OpenProcess(dwDesiredAccess: DWORD; bInheritHandle: BOOL; dwProcessId: DWORD): THandle;
  external 'OpenProcess@kernel32.dll stdcall';
function WaitForSingleObject(hHandle: THandle; dwMilliseconds: DWORD): DWORD;
  external 'WaitForSingleObject@kernel32.dll stdcall';
function CloseHandle(hObject: THandle): BOOL;
  external 'CloseHandle@kernel32.dll stdcall';

function InitializeSetup(): Boolean;
var
  Pid: Integer;
  H: THandle;
begin
  { MUSHclient's updater passes its process id: wait until it has closed }
  Pid := StrToIntDef(ExpandConstant('{param:WAITPID|0}'), 0);
  if Pid > 0 then
  begin
    H := OpenProcess(SYNCHRONIZE, False, Pid);
    if H <> 0 then
    begin
      WaitForSingleObject(H, 60000);
      CloseHandle(H);
    end;
  end;
  Result := True;
end;

function SoundsMissing(): Boolean;
begin
  Result := not DirExists(ExpandConstant('{app}\worlds\frontier\sounds\general'));
end;

function WantRelaunch(): Boolean;
begin
  Result := WizardSilent() and (ExpandConstant('{param:RELAUNCH|0}') = '1');
end;
