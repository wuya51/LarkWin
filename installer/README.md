# LarkWin Windows Installers

English | [简体中文](README.zh-CN.md)

This directory contains two Windows installer scripts. **Both support the default install directory plus a custom path chosen during setup.**

| Script | Output | Default path | Custom path mechanism |
|--------|--------|--------------|-----------------------|
| `src/ladybird.nsi` (NSIS 3) | `Ladybird-<version>-x64-setup.exe` | `C:\Program Files\Ladybird` | MUI directory page + `InstallDirRegKey` remembers the last path |
| `src/ladybird.wxs` (WiX 3) | `Ladybird-<version>-x64.msi` | `C:\Program Files\Ladybird\` | `WIXUI_INSTALLDIR` → `INSTALLFOLDER`, "Choose destination location" page |

Both include Start Menu shortcuts, a desktop shortcut, an uninstaller, and uninstall registry entries. The NSIS wizard offers English and Simplified Chinese; the MSI wizard is English.

## Layout

```
installer/
  src/
    ladybird.nsi            # NSIS script (EXE)
    ladybird.wxs            # WiX script (MSI)
    payload-components.wxs  # heat-generated payload manifest (refreshed at build time)
  assets/
    ladybird.ico            # installer icon
    LICENSE.txt / LICENSE.rtf
  payload/                  # Ladybird build output to be packaged (exe + DLLs + resources)
  out/                      # generated installers
  package.ps1               # one-shot packaging script
```

## Packaging (after a successful build)

```powershell
powershell -ExecutionPolicy Bypass -File .\package.ps1 -Version 1.0.0
```

All paths are derived from the script location (the Ladybird source defaults to `..\repo` next to this directory; the vcpkg directory is inferred from `BuildDir`). Override them only if the source lives elsewhere:

```powershell
powershell -ExecutionPolicy Bypass -File .\package.ps1 `
  -Version 1.0.0 `
  -BuildDir "D:\ladybird-official\Build\release\bin"
```

You can also run the top-level one-shot script, which locates these paths automatically: `windows\build-windows.ps1`.

The script first verifies that the build output contains the localization overlay (`settings.html` injection marker + `i18n.js`), locates `Ladybird.exe`, then collects **only the minimal runtime set** into `payload/`:

- exe / DLL / resource files next to the executable (copied one by one, skipping `.pdb/.lib/.exp/.obj/...`)
- DLLs from vcpkg `bin/` not already copied next to the executable
- Qt runtime plugin DLLs from `plugins/` (`qwindows.dll`, imageformats, tls, etc.)

Finally it refreshes the WiX manifest with `heat` → builds the MSI → builds the EXE. This keeps the packages around 60–100 MB instead of packing the whole 1.2 GB build directory.

## How custom install paths work

- **Default**: both scripts install to `C:\Program Files\Ladybird` (64-bit).
- **Custom**: the wizard shows a directory page where any path (e.g. `D:\Apps\Ladybird`) can be selected.
- **Remembered**: the NSIS build writes the chosen path to the registry as `InstallLocation`, so upgrades pre-fill the last path.

## Verification status (placeholder-file test)

Verified with a placeholder `Ladybird.exe` plus a DLL:

- NSIS: `makensis.exe /DAPP_VERSION=1.0.0 ladybird.nsi` → EXE produced ✅
- WiX: `candle` + `light -b payload -sice:ICE80 -ext WixUIExtension` → MSI produced ✅

## Build notes

- The installer scripts have been verified to compile with placeholder files: NSIS produces an EXE, WiX produces an MSI.
- Two common native-build environment issues were fixed locally:
  1. The Windows SDK version is forced to the installed `10.0.19041.0`, avoiding detection of the unavailable `22631`;
  2. `CMAKE_MT` points explicitly to the installed SDK `mt.exe`, avoiding an invalid `/x64/mt.exe` path.
- Security software may block `reg.exe` registry side-probes during the build; this does not affect the compiler / linker path — rely on the CMake / vcpkg logs.
- Ladybird's official native Windows build remains **experimental** (WSL2 is the upstream recommendation); native builds may be incomplete or fail, and this is stated as-is.

Once a real `Ladybird.exe` is produced, run `package.ps1` above to get an MSI / EXE with a custom install path.
