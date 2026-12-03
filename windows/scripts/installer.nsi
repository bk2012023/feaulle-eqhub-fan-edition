Unicode true
SetCompressor /SOLID lzma
SetCompressorDictSize 32
Name "Feaulle EQ Inform"
OutFile "${OUTPUT}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\Feaulle EQ Inform"
InstallDirRegKey HKCU "Software\Feaulle EQ Inform" "InstallDir"
Icon "${PAYLOAD}/resources/app/app.ico"
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "Feaulle EQ Inform"
VIAddVersionKey "FileDescription" "Feaulle EQ Inform Setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Feaulle EQ Inform contributors"
!include MUI2.nsh
!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"
Section
 SetShellVarContext current
 SetOutPath "$INSTDIR"
 File /r "${PAYLOAD}/*"
 WriteUninstaller "$INSTDIR\Uninstall.exe"
 CreateShortcut "$SMPROGRAMS\Feaulle EQ Inform.lnk" "$INSTDIR\Feaulle EQ Inform.exe"
 WriteRegStr HKCU "Software\Feaulle EQ Inform" "InstallDir" "$INSTDIR"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\FeaulleEQInform" "DisplayName" "Feaulle EQ Inform"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\FeaulleEQInform" "DisplayVersion" "${VERSION}"
 WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\FeaulleEQInform" "UninstallString" '"$INSTDIR\Uninstall.exe"'
SectionEnd
Section "Uninstall"
 SetShellVarContext current
 !include "${MANIFEST}"
 Delete "$INSTDIR\Uninstall.exe"
 RMDir "$INSTDIR"
 Delete "$SMPROGRAMS\Feaulle EQ Inform.lnk"
 DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\FeaulleEQInform"
 DeleteRegKey HKCU "Software\Feaulle EQ Inform"
SectionEnd
