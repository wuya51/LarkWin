; Ladybird Windows installer (NSIS 3)
; One installer ships BOTH languages. The wizard defaults to English and
; offers Simplified Chinese; the chosen language becomes the browser's first
; -run UI language (all chrome: WebUI settings pages + native Qt menus).
; Built with: makensis.exe /DAPP_VERSION=x.y.z ladybird.nsi

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "Sections.nsh"
!include "x64.nsh"

; ---------------- Metadata ----------------
Name "Ladybird Browser"
!ifndef APP_VERSION
  !define APP_VERSION "1.0.2"
!endif
!define APP_NAME "Ladybird"
!define APP_EXE "Ladybird.exe"
!define REG_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Ladybird"
!define LANG_ZH 2052     ; Simplified Chinese
!define LANG_EN 1033     ; English

OutFile "..\out\Ladybird-${APP_VERSION}-x64-setup.exe"

; ---------------- Default install dir + remember custom path ----------------
InstallDir "$PROGRAMFILES64\Ladybird"
InstallDirRegKey HKLM "${REG_KEY}" "InstallLocation"
RequestExecutionLevel admin
SetCompressor /SOLID lzma

; ---------------- Interface ----------------
!define MUI_ABORTWARNING
!define MUI_ICON "..\assets\ladybird.ico"
!define MUI_UNICON "..\assets\ladybird.ico"

; Show every declared language in the language dialog, not only the OS language.
; No registry memory: every install starts from the English default, so a
; previous Chinese choice can never silently override it.
!define MUI_LANGDLL_ALLLANGUAGES

; Finish page offers to launch the browser right after setup.
; Launch via explorer.exe so Ladybird runs unelevated even though this
; installer itself is elevated (RequestExecutionLevel admin) — running a
; browser as Administrator would defeat its process isolation.
!define MUI_FINISHPAGE_RUN "$WINDIR\explorer.exe"
!define MUI_FINISHPAGE_RUN_PARAMETERS "$\"$INSTDIR\bin\${APP_EXE}$\""
; MUI checks this box by default; only MUI_FINISHPAGE_RUN_NOTCHECKED would uncheck it.
!define MUI_FINISHPAGE_RUN_TEXT "$(FINISH_RUN_TEXT)"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "..\assets\LICENSE.txt"
!insertmacro MUI_PAGE_DIRECTORY      ; <-- custom install path page
!insertmacro MUI_PAGE_COMPONENTS     ; <-- optional components (VC++ runtime)
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

; Declare English FIRST so a fresh install defaults to it (see .onInit).
; Simplified Chinese stays selectable in the language dialog.
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"

; ---------------- Localized strings ----------------
LangString SEC_MAIN_NAME ${LANG_ZH} "Ladybird 浏览器（必需）"
LangString SEC_MAIN_NAME ${LANG_EN} "Ladybird Browser (required)"
LangString SEC_VC_NAME ${LANG_ZH} "Microsoft Visual C++ 2015-2022 运行库 (x64)"
LangString SEC_VC_NAME ${LANG_EN} "Microsoft Visual C++ 2015-2022 Runtime (x64)"
LangString DESC_MAIN ${LANG_ZH} "浏览器主程序、资源文件与 Qt 插件。安装后可在设置中切换中英文界面。"
LangString DESC_MAIN ${LANG_EN} "Ladybird browser, resources and Qt plugins. The UI language can be switched in Settings later."
LangString DESC_VC ${LANG_ZH} "Ladybird 启动所需的 C++ 运行库。全新系统请保持勾选；已安装时本项会灰色锁定。"
LangString DESC_VC ${LANG_EN} "Required C++ runtime libraries. Keep selected on a clean Windows installation. Greyed out when already installed."
LangString FINISH_RUN_TEXT ${LANG_ZH} "运行 Ladybird"
LangString FINISH_RUN_TEXT ${LANG_EN} "Run Ladybird"

; ---------------- Install ----------------
Section "$(SEC_MAIN_NAME)" SEC_MAIN
    SectionIn RO
    SetOutPath "$INSTDIR"
    ; Payload = Ladybird.exe + Qt/vcpkg DLLs + share resources.
    ; vcruntime\ is excluded here; it is its own optional component below.
    File /r /x "vcruntime" /x "vcruntime\*.*" "..\payload\*.*"
    ; App icon shipped in install dir so shortcuts can reference it
    File "..\assets\ladybird.ico"

    ; ---- Record the wizard language as the browser's first-run UI language. ----
    ; The browser reads HKLM\Software\Ladybird\UILanguage (and bin\ui-language.conf)
    ; only while its own uiLanguage setting is still "auto"; afterwards the user's
    ; choice in Settings takes precedence.
    ${If} $LANGUAGE == ${LANG_ZH}
        StrCpy $0 "zh-CN"
    ${Else}
        StrCpy $0 "en"
    ${EndIf}
    WriteRegStr HKLM "Software\Ladybird" "UILanguage" "$0"
    FileOpen $1 "$INSTDIR\bin\ui-language.conf" w
    FileWrite $1 "$0"
    FileClose $1

    ; The wizard's language wins over any uiLanguage persisted by a previous
    ; installation (user profiles survive delete-then-install).
    File "..\src\set-ui-language.ps1"
    ExecWait 'powershell -NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\set-ui-language.ps1" -Language "$0"'
    Delete "$INSTDIR\set-ui-language.ps1"

    ; Fit the first browser window to the target screen (upstream defaults to
    ; 1200x900 without clamping, which overflows scaled displays).
    File "..\src\set-window-size.ps1"
    ExecWait 'powershell -NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\set-window-size.ps1"'
    Delete "$INSTDIR\set-window-size.ps1"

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
; Checked by default so a clean Windows machine works out of the box. When the
; runtime is already installed, .onInit makes this section read-only (greyed
; out, cannot be unchecked); otherwise it stays checked but can be unchecked.
Section "$(SEC_VC_NAME)" SEC_VC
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
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_MAIN} "$(DESC_MAIN)"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_VC} "$(DESC_VC)"
!insertmacro MUI_FUNCTION_DESCRIPTION_END

; ---------------- Uninstall ----------------
Section "Uninstall"
    Delete "$INSTDIR\Uninstall.exe"
    Delete "$INSTDIR\bin\ui-language.conf"
    RMDir /r "$INSTDIR"
    Delete "$SMPROGRAMS\Ladybird\Ladybird.lnk"
    Delete "$SMPROGRAMS\Ladybird\Uninstall Ladybird.lnk"
    RMDir "$SMPROGRAMS\Ladybird"
    Delete "$DESKTOP\Ladybird.lnk"
    DeleteRegKey HKLM "${REG_KEY}"
    DeleteRegValue HKLM "Software\Ladybird" "UILanguage"
SectionEnd

; ---------------- Delete-then-install ----------------
; Every release removes the previous installation BEFORE copying any new file.
; This is deliberate: an old Ladybird.exe left next to a new one (or an MSI
; file-cache upgrade) is the classic cause of "double-click does nothing".
; Runs in .onInit so silent installs are covered too. User data lives in
; %LOCALAPPDATA%\Ladybird and is never touched here.
Function RemovePreviousInstall
    Push $R0
    Push $R1

    ; Resolve the previous install directory (custom paths are remembered).
    ReadRegStr $R0 HKLM "${REG_KEY}" "InstallLocation"
    ${If} $R0 == ""
        StrCpy $R0 "$PROGRAMFILES64\Ladybird"
    ${EndIf}

    ; 1) Prefer the previous uninstaller: it also clears old shortcuts/registry.
    IfFileExists "$R0\Uninstall.exe" have_uninstaller no_uninstaller
  have_uninstaller:
    ; _?= keeps the uninstaller in place so ExecWait can actually wait for it.
    ExecWait '"$R0\Uninstall.exe" /S _?=$R0' $R1
    Delete "$R0\Uninstall.exe"
    RMDir "$R0"
  no_uninstaller:

    ; 2) Wipe whatever is left of the old program directory, but only when it
    ;    really looks like a Ladybird install (never an unrelated directory).
    IfFileExists "$R0\bin" wipe
    IfFileExists "$R0\Uninstall.exe" wipe
    IfFileExists "$R0\Ladybird.exe" wipe
    Goto no_wipe
  wipe:
    RMDir /r "$R0"
  no_wipe:

    ; 3) Drop stale shortcuts / uninstall records from partial removals.
    Delete "$SMPROGRAMS\Ladybird\Ladybird.lnk"
    Delete "$SMPROGRAMS\Ladybird\Uninstall Ladybird.lnk"
    RMDir "$SMPROGRAMS\Ladybird"
    Delete "$DESKTOP\Ladybird.lnk"
    DeleteRegKey HKLM "${REG_KEY}"

    Pop $R1
    Pop $R0
FunctionEnd

; ---------------- Init: language dialog + grey-out logic ----------------
; Kept AFTER the MUI_LANGUAGE / Section declarations because NSIS resolves
; ${MUI_LANGDLL_*} and ${SEC_VC} at compile time, in source order.
Function .onInit
    ; Upgrade policy: delete the old build first, then install this one.
    Call RemovePreviousInstall

    ; No remembered choice yet -> default to English; the dialog offers
    ; Simplified Chinese as the alternative.
    StrCpy $LANGUAGE ${LANG_EN}
    !insertmacro MUI_LANGDLL_DISPLAY

    ; Detect whether VC++ 2015-2022 x64 runtime is already installed.
    StrCpy $0 0
    ClearErrors
    ReadRegDWORD $0 HKLM "SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\X64" "Installed"
    IfErrors 0 +2
    StrCpy $0 0
    ; Registry may be absent on older setups; fall back to the System32 DLL.
    ${If} $0 != 1
        IfFileExists "$SYSDIR\vcruntime140.dll" 0 +2
        StrCpy $0 1
    ${EndIf}

    ${If} $0 == 1
        ; Already installed: keep it selected, but lock the checkbox (grey).
        SectionGetFlags ${SEC_VC} $1
        IntOp $1 $1 | ${SF_SELECTED}
        IntOp $1 $1 | ${SF_RO}
        SectionSetFlags ${SEC_VC} $1
    ${EndIf}
FunctionEnd
