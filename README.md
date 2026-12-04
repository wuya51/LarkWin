# LarkWin

English | [简体中文](README.zh-CN.md)

**LarkWin** is an **unofficial** native Windows build of the Ladybird browser — not affiliated with or endorsed by the Ladybird Browser Initiative. Upstream [Ladybird Browser](https://github.com/LadybirdBrowser/ladybird) ships builds for macOS and Linux only; this repository provides a **native Windows x64 build** and a reproducible pipeline that prepares the toolchain, compiles, and produces slim MSI / EXE installers with a custom install path.

> The native Windows build was created with the help of [WorkBuddy](https://www.workbuddy.cn).

> **Tested on Windows 11 Pro for Workstations only.** Other Windows versions have not been tested.

---

## Simple localization (incomplete)

One installer ships both languages. The wizard defaults to **English** and offers **简体中文**; the browser UI can be switched at any time in Settings, no restart needed. Localization is a side feature, not the purpose of this project.

| | |
| --- | --- |
| EXE installer | Language page, English by default, 简体中文 selectable |
| MSI installer | English wizard (Windows Installer decides the wizard language) |
| First launch | Uses the language chosen at install time |
| After install | Settings → Interface language: English ↔ 简体中文, no restart |
| Scope | Settings pages, Qt menus, buttons, tooltips, session restore card |

Upstream C++ / HTML sources stay in English; Simplified Chinese exists only as data (`assets/QtI18n.h`, `assets/locales/zh-CN.js`) injected by `apply-zh.ps1`.

---

## Download

[GitHub Releases](https://github.com/wuya51/LarkWin/releases/tag/v1.0.2):

- `Ladybird-1.0.2-x64-setup.exe` — NSIS, language page, custom path
- `Ladybird-1.0.2-x64.msi` — WiX, English wizard, custom path

The installer removes any previous version before installing, bundles the VC++ runtime (default selected), and needs no build toolchain. Ladybird Browser is developed by the Ladybird Browser Initiative; `wuya51` only builds the native Windows version, with a simple, incomplete Chinese localization.

---

## Build from source

```powershell
git clone https://github.com/LadybirdBrowser/ladybird.git repo
git -C repo checkout 830fbef69775299be78de87a2fe9dc99faed0442
git clone https://github.com/wuya51/LarkWin.git LarkWin
cd LarkWin
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.2
```

The pinned commit comes from `overlay-manifest.json` → `upstream.base_commit` and guarantees a reproducible build. The script auto-detects and installs missing tools (MSVC, Windows SDK, LLVM, CMake, Ninja, Python, Git, WiX, NSIS). Paths are drive-independent; use `-RepoDir` for a different source location. `-SkipBuild` only repackages.

Output: `installer\out\`. The build log shows elapsed time and a percentage progress bar.

---

## Following upstream

The upstream repo changes daily; this project follows monthly with **minimal changes**. All touchpoints live in one file, `overlay-manifest.json` (base commit, patch list, asset mapping, HTML anchor rules), read by both `apply-zh.ps1` and `windows/overlay.py`.

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1 -Fetch -ShowDiff
# Fix only the patches / anchors named in the report
powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Repo ..\repo
powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1 -Action verify
python .\windows\overlay.py sync --target HEAD
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.2
```

The report grades each touchpoint `SAFE / PATCH_OK / REVIEW / ANCHOR_MISSING`. It does not promise zero changes on a major upstream refactor — it narrows the work down to the few affected spots and leaves everything else untouched.

---

## Known limitations

- **Security:** this is an alpha, unofficial Windows build with **no process sandboxing** (upstream only implements sandboxes for Linux and macOS). Do not use it for banking, email, or other sensitive accounts. We recommend testing it in a Windows virtual machine rather than using it as your daily browser.
- Windows is still an **experimental** upstream target; official builds are macOS / Linux. Port fixes for this machine are pinned, but a different VS / SDK version may hit new compile issues.
- Localization covers the settings pages (including "About this build"), Qt menus and the session restore card. Other about pages (history, downloads, bookmarks) stay English.
- No browser extension API — see upstream issue [#477](https://github.com/LadybirdBrowser/ladybird/issues/477).

---

## License

[BSD-2-Clause](LICENSE), same as upstream Ladybird.
