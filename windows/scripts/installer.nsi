Unicode true
SetCompressor /SOLID lzma
SetCompressorDictSize 32
!define INSTALL_KEY "Software\Feaulle EQ Inform"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\FeaulleEQInform"
!define RUN_KEY "Software\Microsoft\Windows\CurrentVersion\Run"
!define APP_ID "Feaulle.EQInform"
Name "${PRODUCT}"
OutFile "${OUTPUT}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\${PRODUCT}"
InstallDirRegKey HKCU "${INSTALL_KEY}" "InstallDir"
Icon "${PAYLOAD}/resources/app/app.ico"
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${PRODUCT}"
VIAddVersionKey "FileDescription" "${PRODUCT} Setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "${PRODUCT} contributors"
!include MUI2.nsh
!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"
!macro MigratePreviousName PREVIOUS
 ${If} $0 == '"$INSTDIR\${PREVIOUS}.exe"'
 ${OrIf} $0 == "$INSTDIR\${PREVIOUS}.exe"
   WriteRegStr HKCU "${RUN_KEY}" "${APP_ID}" '"$INSTDIR\${PRODUCT}.exe"'
 ${EndIf}
 Delete "$INSTDIR\${PREVIOUS}.exe"
 Delete "$SMPROGRAMS\${PREVIOUS}.lnk"
!macroend

Section
 SetShellVarContext current
 SetOutPath "$INSTDIR"
 File /r "${PAYLOAD}/*"
 WriteUninstaller "$INSTDIR\Uninstall.exe"
 CreateShortcut "$SMPROGRAMS\${PRODUCT}.lnk" "$INSTDIR\${PRODUCT}.exe"
 WriteRegStr HKCU "${INSTALL_KEY}" "InstallDir" "$INSTDIR"
 WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "${PRODUCT}"
 WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION}"
 WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'

 ; Preserve the user's startup approval and remove obsolete names from earlier releases.
 SetRegView 64
 ReadRegStr $0 HKCU "${RUN_KEY}" "${APP_ID}"
 !insertmacro MigratePreviousName "Feaulle EQ Inform"
 !insertmacro MigratePreviousName "Feaulle EQhub inform"
 SetRegView lastused
SectionEnd
Section "Uninstall"
 SetShellVarContext current
 !include "${MANIFEST}"
 Delete "$INSTDIR\Uninstall.exe"
 RMDir "$INSTDIR"
 Delete "$SMPROGRAMS\${PRODUCT}.lnk"
 SetRegView 64
 ReadRegStr $0 HKCU "${RUN_KEY}" "${APP_ID}"
 ${If} $0 == '"$INSTDIR\${PRODUCT}.exe"'
 ${OrIf} $0 == "$INSTDIR\${PRODUCT}.exe"
   DeleteRegValue HKCU "${RUN_KEY}" "${APP_ID}"
 ${EndIf}
 SetRegView lastused
 DeleteRegKey HKCU "${UNINSTALL_KEY}"
 DeleteRegKey HKCU "${INSTALL_KEY}"
SectionEnd
