; Inno Setup script for the DishBoard counter.
; Build:  iscc /DAppVersion=0.2.0 /DSourceDir=..\build\windows\x64\runner\Release dishboard.iss
;
; Installs for the current user only, so updates run silently with no
; administrator prompt. The database lives in %APPDATA%, outside this folder,
; so installing or uninstalling never touches restaurant data.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif

[Setup]
; Never change this id: it is how Windows recognises an update of the same app.
AppId={{6F3B1D52-8C0E-4C1A-9D57-5B0E2D9A1F44}
AppName=DishBoard
AppVersion={#AppVersion}
AppPublisher=WellnocTech
AppPublisherURL=https://wellnoctech.github.io/dishboard/
AppSupportURL=https://wellnoctech.github.io/dishboard/
SetupIconFile=..\windows\runner\resources\app_icon.ico
WizardImageFile=wizard-large.bmp
WizardSmallImageFile=wizard-small.bmp
DefaultDirName={localappdata}\Programs\DishBoard
DefaultGroupName=DishBoard
PrivilegesRequired=lowest
OutputDir=Output
OutputBaseFilename=DishBoard-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\dishboard_counter.exe
CloseApplications=yes
RestartApplications=no

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{autoprograms}\DishBoard"; Filename: "{app}\dishboard_counter.exe"
Name: "{autodesktop}\DishBoard"; Filename: "{app}\dishboard_counter.exe"

[Run]
; Runs after a silent update too, so the counter comes back by itself.
Filename: "{app}\dishboard_counter.exe"; Description: "Open DishBoard"; Flags: nowait postinstall
