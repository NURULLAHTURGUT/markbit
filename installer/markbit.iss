; Markbit Windows installer (Inno Setup 6).
;
; Build the app first, then compile this script from the repository root:
;   flutter build windows --release
;   iscc /DAppVersion=2.2.1 installer\markbit.iss
; The installer is written to installer\Output\.

#ifndef AppVersion
  #define AppVersion "2.2.1"
#endif

#define AppName "Markbit"
#define AppExe "markbit.exe"
#define AppPublisher "Nurullah Turgut"
#define AppUrl "https://github.com/NURULLAHTURGUT/markbit"
#define BuildDir "..\build\windows\x64\runner\Release"
; Must match lib/application/reminders.dart so task reminders show as
; Markbit notifications and clicking one opens the app.
#define AppUserModelId "Markbit.Markbit.Desktop"
#define ToastActivatorClsid "186ad914-d194-42b4-a54f-a39be7dba016"

[Setup]
; Never change AppId: Windows uses it to recognise upgrades and uninstalls.
AppId={{91F52378-1E6D-4632-B75F-7F1B355513A7}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}/issues
AppUpdatesURL={#AppUrl}/releases
AppCopyright=Copyright (C) 2026 {#AppPublisher}
VersionInfoVersion={#AppVersion}
VersionInfoProductName={#AppName}
VersionInfoDescription={#AppName} Setup

; Install for the current user without administrator rights by default
; (%LocalAppData%\Programs\Markbit). The first page lets the user choose
; "all users" instead, which installs to Program Files.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
UsePreviousAppDir=yes

ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0

LicenseFile=..\LICENSE
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
WizardStyle=modern
ShowLanguageDialog=auto
UsePreviousLanguage=yes

; Close a running Markbit before files are replaced during an upgrade.
CloseApplications=yes
RestartApplications=no

OutputDir=Output
OutputBaseFilename=Markbit-Setup-{#AppVersion}-x64
Compression=lzma2/max
SolidCompression=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "italian"; MessagesFile: "compiler:Languages\Italian.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"
; Inno Setup ships no official Chinese translation, so setup runs in English
; there; AppLanguageCode then leaves the language to the app, which follows
; the system language and offers Simplified Chinese.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"; AppUserModelID: "{#AppUserModelId}"; AppUserModelToastActivatorCLSID: "{#ToastActivatorClsid}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
; Markbit's own updater runs setup silently with /RELAUNCH=1 (see
; lib/application/app_updater.dart); open the new version afterwards, as the
; user who started the update rather than as administrator.
Filename: "{app}\{#AppExe}"; Flags: nowait runasoriginaluser; Check: RelaunchAfterUpdate

[UninstallDelete]
Type: files; Name: "{app}\setup-language"

[Code]
{ Markbit reads this file on its first launch and starts in the language
  chosen here (see lib/data/installer_language.dart). Notes and settings live
  in the user's AppData folder, so uninstalling never deletes them. }
function AppLanguageCode(): String;
begin
  if ActiveLanguage = 'turkish' then
    Result := 'tr'
  else if ActiveLanguage = 'german' then
    Result := 'de'
  else if ActiveLanguage = 'spanish' then
    Result := 'es'
  else if ActiveLanguage = 'french' then
    Result := 'fr'
  else if ActiveLanguage = 'brazilianportuguese' then
    Result := 'pt'
  else if ActiveLanguage = 'italian' then
    Result := 'it'
  else if ActiveLanguage = 'russian' then
    Result := 'ru'
  else if ActiveLanguage = 'japanese' then
    Result := 'ja'
  else if ActiveLanguage = 'korean' then
    Result := 'ko'
  { On a Chinese system English is only the fallback for setup's own
    screens, not a choice: write nothing so the app follows the system. }
  else if (GetUILanguage and $3FF) = $04 then
    Result := ''
  else
    Result := 'en';
end;

function RelaunchAfterUpdate(): Boolean;
begin
  Result := ExpandConstant('{param:RELAUNCH|0}') = '1';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Marker, Code: String;
begin
  if CurStep = ssPostInstall then
  begin
    Marker := ExpandConstant('{app}\setup-language');
    Code := AppLanguageCode();
    if Code = '' then
      DeleteFile(Marker)
    else
      SaveStringToFile(Marker, Code, False);
  end;
end;
