; Instalador do oDavyy Cam. Instala só para o usuário atual, sem pedir administrador.
; makensis /DORIGEM=pasta-do-app /DSAIDA=arquivo.exe /DVERSAO=1.0.0 instalador.nsi
Unicode true
!include MUI2.nsh

!define CHAVE "Software\Microsoft\Windows\CurrentVersion\Uninstall\oDavyyCam"

Name "oDavyy Cam"
OutFile "${SAIDA}"
InstallDir "$LOCALAPPDATA\Programs\oDavyy Cam"
InstallDirRegKey HKCU "${CHAVE}" "InstallLocation"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!define MUI_ICON "..\app\windows\runner\resources\app_icon.ico"
!define MUI_UNICON "..\app\windows\runner\resources\app_icon.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\odavyy_cam.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Abrir o oDavyy Cam"
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "PortugueseBR"

VIProductVersion "${VERSAO}.0"
VIAddVersionKey /LANG=${LANG_PORTUGUESEBR} "ProductName" "oDavyy Cam"
VIAddVersionKey /LANG=${LANG_PORTUGUESEBR} "CompanyName" "odavyyy"
VIAddVersionKey /LANG=${LANG_PORTUGUESEBR} "FileDescription" "Instalador do oDavyy Cam"
VIAddVersionKey /LANG=${LANG_PORTUGUESEBR} "FileVersion" "${VERSAO}"
VIAddVersionKey /LANG=${LANG_PORTUGUESEBR} "LegalCopyright" "© 2026 odavyyy"

Section
  ; com o app aberto o .exe não pode ser trocado
  espera:
    IfFileExists "$INSTDIR\odavyy_cam.exe" 0 livre
    ClearErrors
    FileOpen $0 "$INSTDIR\odavyy_cam.exe" a
    IfErrors aberto
    FileClose $0
    Goto livre
  aberto:
    MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "Feche o oDavyy Cam para continuar." /SD IDCANCEL IDRETRY espera
    Abort
  livre:

  SetOutPath "$INSTDIR"
  File /r "${ORIGEM}\*"
  WriteUninstaller "$INSTDIR\Desinstalar.exe"
  CreateShortcut "$SMPROGRAMS\oDavyy Cam.lnk" "$INSTDIR\odavyy_cam.exe"
  CreateShortcut "$DESKTOP\oDavyy Cam.lnk" "$INSTDIR\odavyy_cam.exe"
  WriteRegStr HKCU "${CHAVE}" "DisplayName" "oDavyy Cam"
  WriteRegStr HKCU "${CHAVE}" "DisplayVersion" "${VERSAO}"
  WriteRegStr HKCU "${CHAVE}" "Publisher" "odavyyy"
  WriteRegStr HKCU "${CHAVE}" "DisplayIcon" "$INSTDIR\odavyy_cam.exe"
  WriteRegStr HKCU "${CHAVE}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${CHAVE}" "UninstallString" '"$INSTDIR\Desinstalar.exe"'
  WriteRegDWORD HKCU "${CHAVE}" "NoModify" 1
  WriteRegDWORD HKCU "${CHAVE}" "NoRepair" 1
SectionEnd

; apaga só o que o instalador pôs: nada de apagar a pasta inteira
Section "Uninstall"
  Delete "$INSTDIR\odavyy_cam.exe"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\native_assets.json"
  RMDir /r "$INSTDIR\data"
  Delete "$INSTDIR\Desinstalar.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\oDavyy Cam.lnk"
  Delete "$DESKTOP\oDavyy Cam.lnk"
  DeleteRegKey HKCU "${CHAVE}"
SectionEnd
