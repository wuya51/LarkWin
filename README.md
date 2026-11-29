# Ladybird 设置页汉化（Windows MSI / EXE）

给 [Ladybird Browser](https://github.com/LadybirdBrowser/ladybird) 的**设置页**加上简体中文界面，并提供一条**可复现**的 Windows 原生构建流水线：自动注入汉化 → 自动准备构建环境 → 编译 Ladybird → 打包成**精简**的 MSI / EXE 安装包（支持自定义安装路径）。

官方源码仓库保持干净，所有汉化与 Windows 构建修复都放在本仓库里，通过脚本幂等注入。

> 范围说明：目前只汉化 `about:settings` 设置页。Qt 菜单、标签页工具栏、其他内部页面（历史 / 下载 / 书签等）仍为英文。

---

## 目录结构

```
ladybird-zh/                       ← 本仓库（Windows 汉化 + 构建 + 打包）
├── README.md
├── LICENSE                        ← BSD-2-Clause（与 Ladybird 一致）
├── apply-zh.ps1                   ← 幂等注入 / 撤销汉化（Windows）
├── assets/                        ← 汉化前端资源
│   ├── i18n.js                    ← 翻译引擎
│   ├── ui-language.js             ← 下拉框联动
│   └── locales/zh-CN.js           ← 简体中文词库
├── patches/
│   ├── backend-i18n.patch         ← C++：uiLanguage 设置持久化
│   └── cmake-resources.patch      ← CMake：注册新增资源 + locales 子目录
├── snippets/
│   ├── language-select.html       ← 语言下拉框 HTML 片段
│   └── script-tags.html           ← i18n 脚本引入片段
├── windows/                       ← Windows 原生构建 + 复现工具链
│   ├── build-windows.ps1          ← 一键构建 + 打包入口
│   ├── apply_build_fixes.py       ← 幂等注入 overlay ports + vcpkg 工具链修复
│   └── overlay-ports/             ← 7 个 Windows 修复 port
└── installer/                     ← 精简 MSI / EXE 打包脚本
    ├── package.ps1                ← 只打包运行时文件（排除 PDB / 静态库）
    └── src/                       ← NSIS / WiX 模板
```

---

## 前置要求

- **Visual Studio 2022**（Community / Build Tools 均可，需勾选 C++ 桌面开发组件）
- **Windows 10 SDK**（脚本自动探测已安装版本，推荐 `10.0.19041.0`）
- **LLVM / clang-cl**（`clang-cl.exe`、`llvm-rc.exe`，需在 PATH 中）
- **CMake 3.30+**、**Ninja**、**Python 3**、**Git**
- 打包额外需要 **WiX Toolset v3.14** 和 **NSIS 3**（仅需打包时）

---

## 快速开始

### 1. clone 两个仓库

```powershell
git clone https://github.com/LadybirdBrowser/ladybird.git
git clone https://github.com/wuya51/ladybird.git ladybird-zh
```

推荐把两个仓库放在同级目录：

```
你的工作目录/
├── ladybird/           ← 官方源码（保持干净）
└── ladybird-zh/        ← 本仓库
```

### 2. 一键构建 + 打包

```powershell
cd ladybird-zh
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.0
```

脚本默认使用同级的 `..\repo` 作为 Ladybird 源码目录；如果你的源码在别处，用 `-RepoDir` 指定即可（任意盘符都行）：

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 `
  -RepoDir D:\ladybird-official -Version 1.0.0
```

输出在 `installer\out\`：

- `Ladybird-1.0.0-x64-setup.exe`（NSIS，支持自定义安装路径）
- `Ladybird-1.0.0-x64.msi`（WiX，支持自定义安装路径）

### 3. 只重新打包（已有构建产物）

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -SkipBuild
```

---

## 一键脚本做了什么

`build-windows.ps1` 会依次：

1. 用 `apply-zh.ps1` 把本仓库的汉化资源（设置页语言选择框、`assets/`、`snippets/`、`patches/`）幂等注入 Ladybird 源码树；
2. 用 `vswhere` 定位 VS，进入 `vcvars64` 环境；
3. `apply_build_fixes.py` 把本仓库固化的 7 个 **overlay ports**（harfbuzz / qtbase / pthreads / openssl / skia / icu / ffmpeg 的 Windows 修复）合并进源码树，并向 vcpkg 工具链注入 SDK / MT / INCLUDE / LIBPATH 修复——**全部自动探测本机环境，无硬编码路径，且幂等**；
4. 首次运行先 bootstrap vcpkg，再正式构建 `ladybird` 目标；
5. `package.ps1` 从构建产物自动推导路径，校验汉化标记后采集**运行时最小集**打包。

可单独重跑环境准备（幂等）：

```powershell
python .\windows\apply_build_fixes.py --ladybird ..\repo
```

---

## 安装包为什么小

上游 vcpkg 安装目录超过 1 GB，但绝大多数是构建期中间产物。打包脚本只保留运行时必需文件：

| 类别 | 体积 | 是否打包 |
| --- | --- | --- |
| 运行时 DLL（80 个） | 94 MB | ✅ |
| Qt 运行时插件（15 个 DLL） | 3.4 MB | ✅ |
| Ladybird.exe + 资源 | ~20 MB | ✅ |
| PDB 调试符号（78 个） | 432 MB | ❌ |
| 静态库 / 构建工具 / 头文件 | 650 MB+ | ❌ |

LZMA solid 压缩后安装包约 **60–100 MB**，与主流浏览器同量级。

---

## 跟随上游更新

```powershell
# 1. 撤销汉化，让官方源码恢复干净
powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Repo ..\repo -Revert

# 2. 拉取上游
git -C ..\repo pull

# 3. 重新注入汉化
powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Repo ..\repo

# 4. 重新构建 + 打包
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.1
```

`apply-zh.ps1` 幂等：重复运行不会重复注入；`git apply --3way` 会在上游改动时尽量自动合并。

---

## 已知限制

- Windows 原生构建在上游仍是 **experimental**，官方主推 WSL2。本仓库已固化本机能跑通所需的全部 port 修复；不同机器（VS / SDK 版本差异）仍可能遇到新的上游编译问题，脚本会在锚点缺失时明确告警，而不是静默失败。
- 环境变量注入补丁定位在 vcpkg 工具链脚本上；若上游 vcpkg 大改这些文件，`apply_build_fixes.py` 会报"已打补丁"或跳过，需人工核对。
- 仅汉化 `about:settings` 设置页，不含 Qt 原生界面层与其他 about 页面。

---

## 许可证

本项目采用 [BSD-2-Clause](LICENSE)，与 Ladybird 上游许可证一致。汉化内容基于 Ladybird 的 `about:settings` 页面派生，版权归原作者及贡献者所有。
