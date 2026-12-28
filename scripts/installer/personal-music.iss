; personal-music Windows installer (Inno Setup 7.1.1, S5-03).
; Compiled by scripts/package-windows.ps1, which supplies every release value as
; an ISCC --define. There are deliberately no release defaults in this file:
; AppVersion, BuildNumber, VersionQuad, StagingDir, OutputDir and
; OutputBaseName must all be passed by the caller.

#ifndef AppVersion
  #error AppVersion define is required (numeric X.Y.Z; no leading v)
#endif
#ifndef BuildNumber
  #error BuildNumber define is required (numeric build)
#endif
#ifndef VersionQuad
  #error VersionQuad define is required (X.Y.Z.Build)
#endif
#ifndef StagingDir
  #error StagingDir define is required (staged install tree)
#endif
#ifndef OutputDir
  #error OutputDir define is required (compile output directory)
#endif
#ifndef OutputBaseName
  #error OutputBaseName define is required (asset base name, no .exe)
#endif
#ifndef Compression
  #define Compression "lzma2/max"
#endif

[Setup]
; Stable AppId: upgrades append to the same uninstall log and reuse the install
; directory. Keep this GUID for all future versions.
AppId={{6F1C7B5E-3D2A-4E9B-9C7D-2A4E8F1B6C3D}
AppName=personal-music
AppVersion={#AppVersion}
AppVerName=personal-music {#AppVersion}
AppPublisher=a845742985
AppPublisherURL=https://github.com/a845742985/personal-music
AppSupportURL=https://github.com/a845742985/personal-music/issues
AppUpdatesURL=https://github.com/a845742985/personal-music/releases
AppCopyright=Copyright (C) 2026 a845742985
; Per-user install: no UAC/admin rights, matching the per-user
; %LOCALAPPDATA%\personal-music data directory. PRD/plan fix Inno Setup as the
; installer but do not mandate Program Files; see docs/release/WINDOWS_PACKAGING.md.
DefaultDirName={localappdata}\Programs\personal-music
DefaultGroupName=personal-music
DisableProgramGroupPage=yes
DisableDirPage=no
UsePreviousAppDir=yes
UsePreviousGroup=yes
UsePreviousTasks=yes
PrivilegesRequired=lowest
; V1 target is Windows 11 x64 (not Arm64, not 32-bit x86).
ArchitecturesAllowed=x64compatible and not arm64
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.22000
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseName}
SetupIconFile=..\..\apps\pc\windows\runner\resources\app_icon.ico
UninstallDisplayName=personal-music
UninstallDisplayIcon={app}\personal_music_pc.exe
Compression={#Compression}
SolidCompression=yes
VersionInfoVersion={#VersionQuad}
VersionInfoTextVersion={#AppVersion}+{#BuildNumber}
VersionInfoProductVersion={#VersionQuad}
VersionInfoProductTextVersion={#AppVersion}+{#BuildNumber}
VersionInfoCompany=a845742985
VersionInfoDescription=personal-music {#AppVersion} Windows x64 installer
VersionInfoCopyright=Copyright (C) 2026 a845742985
VersionInfoOriginalFileName={#OutputBaseName}.exe
CloseApplications=yes
RestartApplications=no
; Shows the unsigned-build disclosure, install/uninstall data-retention notes,
; license locations and update policy before installation starts.
InfoBeforeFile={#StagingDir}\licenses\install-notes.txt
#ifdef SignToolName
SignTool={#SignToolName}
SignedUninstaller=yes
#endif

[Languages]
Name: "chs"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; The staging tree is assembled and verified by scripts/package-windows.ps1.
; Excludes are a second line of defense: PDBs, import libraries and linker
; intermediates are never shipped. Test caches never enter the Release runner.
Source: "{#StagingDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "*.pdb,*.lib,*.exp,*.ilk,*.iobj,*.ipdb"

[Icons]
Name: "{group}\personal-music"; Filename: "{app}\personal_music_pc.exe"; WorkingDir: "{app}"; IconFilename: "{app}\personal_music_pc.exe"
Name: "{group}\Uninstall personal-music"; Filename: "{uninstallexe}"
Name: "{userdesktop}\personal-music"; Filename: "{app}\personal_music_pc.exe"; WorkingDir: "{app}"; IconFilename: "{app}\personal_music_pc.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\personal_music_pc.exe"; Description: "{cm:LaunchProgram,personal-music}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent

; Intentionally no [UninstallDelete] and no [InstallDelete] entries.
; The uninstaller removes only files it installed, its shortcuts and itself.
; It never removes:
;   - %LOCALAPPDATA%\personal-music (library.sqlite, covers, preferences,
;     update-check state)
;   - the user's music library files, upload destination files, or tag
;     write-back backups/temporary files (*.pm-writeback-*)
; Upgrades reuse the same AppId/install directory and overwrite application
; files; user data outside {app} is preserved.
