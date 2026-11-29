; Ladybird Windows installer (NSIS 3)
; Supports DEFAULT install dir + CUSTOM path selection via MUI directory page.
; Built with: makensis.exe /DAPP_VERSION=x.y.z ladybird.nsi

!include "MUI2.nsh"
!include "x64.nsh"

; ---------------- Metadata ----------------
Name "Ladybird Browser"
!ifndef APP_VERSION
  !define APP_VERSION "1.0.0"
!endif
!define APP_NAME "Ladybird"
!define APP_EXE "Ladybird.exe"
!define REG_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Ladybird"

OutFile "..\out\Ladybird-${APP_VERSION}-x64-setup.exe"

; ---------------- Default install dir + remember custom path ----------------
; Default: C:\Program Files\Ladybird (64-bit). User can change it in the wizard.
InstallDir "$PROGRAMFILES64\Ladybird"
; If installed before, remember the custom path the user chose.
InstallDirRegKey HKLM "${REG_KEY}" "InstallLocation"
RequestExecutionLevel admin
SetCompressor /SOLID lzma

; ---------------- Interface ----------------
!define MUI_ABORTWARNING
!define MUI_ICON "..\assets\ladybird.ico"
!define MUI_UNICON "..\assets\ladybird.ico"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "..\assets\LICENSE.txt"
!insertmacro MUI_PAGE_DIRECTORY      ; <-- custom install path page
!insertmacro MUI_PAGE_COMPONENTS     ; <-- optional components (VC++ runtime)
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"

; ---------------- Install ----------------
; Main browser is mandatory (SectionIn RO = read-only, always installed).
Section "Ladybird Browser (required)" SEC_MAIN
    SectionIn RO
    SetOutPath "$INSTDIR"
    ; Payload = Ladybird.exe + Qt/vcpkg DLLs + share resources.
    ; vcruntime\ is excluded here; it is its own optional component below.
    File /r /x "vcruntime" /x "vcruntime\*.*" "..\payload\*.*"
    ; App icon shipped in install dir so shortcuts can reference it
    File "..\assets\ladybird.ico"

    ; Write uninstall info (records InstallLocation so custom path is remembered)
    WriteRegStr HKLM "${REG_KEY}" "DisplayName" "Ladybird Browser"
    WriteRegStr HKLM "${REG_KEY}" "DisplayVersion" "${APP_VERSION}"
    WriteRegStr HKLM "${REG_KEY}" "Publisher" "Ladybird Browser"
    WriteRegStr HKLM "${REG_KEY}" "InstallLocation" "$INSTDIR"
    WriteRegStr HKLM "${REG_KEY}" "UninstallString" "$INSTDIR\Uninstall.exe"
    WriteRegStr HKLM "${REG_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
    WriteRegDWORD HKLM "${REG_KEY}" "NoModify" 1
    WriteRegDWORD HKLM "${REG_KEY}" "NoRepair" 1

    ; Start Menu shortcuts
    CreateDirectory "$SMPROGRAMS\Ladybird"
    CreateShortcut "$SMPROGRAMS\Ladybird\Ladybird.lnk" "$INSTDIR\bin\${APP_EXE}" "" "$INSTDIR\ladybird.ico"
    CreateShortcut "$SMPROGRAMS\Ladybird\Uninstall Ladybird.lnk" "$INSTDIR\Uninstall.exe"
    ; Desktop shortcut
    CreateShortcut "$DESKTOP\Ladybird.lnk" "$INSTDIR\bin\${APP_EXE}" "" "$INSTDIR\ladybird.ico"

    WriteUninstaller "$INSTDIR\Uninstall.exe"
SectionEnd

; VC++ 2015-2022 runtime (x64): required for Ladybird.exe / Qt6 DLLs to start.
; Checked by default so a clean Windows machine works out of the box.
Section "Microsoft Visual C++ 2015-2022 Runtime (x64) - required" SEC_VC
    SetOutPath "$INSTDIR\bin"
    File "..\payload\vcruntime\vcruntime140.dll"
    File "..\payload\vcruntime\vcruntime140_1.dll"
    File "..\payload\vcruntime\msvcp140.dll"
    File "..\payload\vcruntime\msvcp140_1.dll"
    File "..\payload\vcruntime\msvcp140_2.dll"
    File "..\payload\vcruntime\concrt140.dll"
SectionEnd

; ---------------- Component descriptions ----------------
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_MAIN} "Ladybird browser, resources and Qt plugins."
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_VC} "Required C++ runtime libraries. Keep selected on a clean Windows installation."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

; ---------------- Uninstall ----------------
Section "Uninstall"
    Delete "$INSTDIR\Uninstall.exe"
    RMDir /r "$INSTDIR"
    Delete "$SMPROGRAMS\Ladybird\Ladybird.lnk"
    Delete "$SMPROGRAMS\Ladybird\Uninstall Ladybird.lnk"
    RMDir "$SMPROGRAMS\Ladybird"
    Delete "$DESKTOP\Ladybird.lnk"
    DeleteRegKey HKLM "${REG_KEY}"
SectionEnd
