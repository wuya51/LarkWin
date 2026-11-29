# Ladybird 中文设置页（可持续更新 Overlay）

给 [Ladybird Browser](https://github.com/LadybirdBrowser/ladybird) 的**设置页**加上简体中文界面，并且**不修改上游源码仓库本身**——以后每 3～6 个月拉取官方更新，汉化可以直接重新套用，不需要手动合并冲突。

![中文设置页](docs/screenshots/preview-zh.png)

<details>
<summary>切换到英文后的原始界面（可无损还原）</summary>

![英文设置页](docs/screenshots/preview-en.png)

</details>

---

## 它解决什么问题

直接 fork 官方仓库再改源码，会带来三个麻烦：

1. 上游有新提交时，`git pull` 因为本地有改动而被拒绝；
2. Ladybird 的 CMake 使用**显式资源列表**，新增的 JS 不注册就打不进安装包；
3. 重复注入 HTML 会产生重复代码。

本项目用 **overlay（覆盖层）** 方式解决：官方源码仓库保持干净，所有汉化内容放在本仓库里，通过脚本**幂等注入**。

## 功能

- 设置页新增「界面语言」下拉框：`跟随系统 / English / 简体中文`。
- 选择中文后，设置页文本、按钮 title、placeholder 等就地翻译；切回英文**无损还原**原文。
- 语言偏好同时写入 `localStorage` 和 Ladybird 设置文件（`uiLanguage`），重启后保持。
- 用 `MutationObserver` 捕获动态插入的内容（搜索引擎列表、站点例外等）。
- 包含 CMake 资源注册补丁，确保新增文件真正进入构建产物。

> **范围说明**：目前只汉化 `about:settings` 设置页。Qt 菜单、标签页工具栏、其他内部页面（历史/下载/书签等）仍为英文。

---

## 目录结构

```
ladybird/                          ← 你 clone 的本仓库（overlay）
├── README.md
├── LICENSE                        ← BSD-2-Clause（与 Ladybird 一致）
├── apply-zh.ps1                   ← Windows：幂等注入 / 撤销
├── update.ps1                     ← Windows：一键更新
├── apply-zh.sh                    ← Linux/macOS/WSL2：幂等注入 / 撤销
├── update.sh                      ← Linux/macOS/WSL2：一键更新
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
│   ├── build-windows.ps1          ← 一键构建+打包入口（自适应探测环境）
│   ├── apply_build_fixes.py       ← 幂等注入 overlay ports + vcpkg 工具链修复
│   ├── overlay-ports/             ← 7 个 Windows 修复 port（harfbuzz/qtbase/...）
│   └── patches/ports/             ← 通用源码补丁
├── installer/                     ← 精简 MSI/EXE 打包脚本
│   ├── package.ps1                ← 只打包运行时文件（排除 PDB/静态库）
│   └── src/                       ← NSIS / WiX 模板
└── docs/screenshots/              ← 效果截图
```

---

## 快速开始（第一次使用）

### 前置要求

- Git
- **Windows**：PowerShell 5.1 或 PowerShell 7
- **Linux/macOS/WSL2**：bash、Python 3、Perl
- 一个能正常构建 Ladybird 的开发环境（见 [官方构建文档](https://github.com/LadybirdBrowser/ladybird#building)）

### 第 1 步：clone 两个仓库

```bash
# 官方源码（保持干净，只用来跟随上游）
git clone https://github.com/LadybirdBrowser/ladybird.git

# 本 overlay（汉化内容）
git clone https://github.com/wuya51/ladybird.git ladybird-zh
```

clone 后目录结构是兄弟关系：

```
你的工作目录/
├── ladybird/           ← 官方源码
└── ladybird-zh/        ← 本仓库（overlay）
```

### 第 2 步：注入汉化

**Windows（PowerShell）：**

```powershell
cd ladybird-zh
powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Repo ..\ladybird
```

**Linux / macOS / WSL2：**

```bash
cd ladybird-zh
bash ./apply-zh.sh --repo ../ladybird
```

成功后会看到类似输出：

```
[完成] settings.html 已注入语言选择框与 i18n 脚本
[完成] 已复制 3 个汉化资源文件
[完成] 已应用 backend-i18n.patch
[完成] 已应用 cmake-resources.patch
```

### 第 3 步：构建 Ladybird

按官方流程配置并构建。**注意：因为新增了资源文件，CMake 需要重新配置**（如果之前配置过，删掉 build 目录重新 configure 最省事）。构建完成后打开「设置」，就能看到「界面语言」下拉框。

> Windows 原生构建目前是 experimental，官方主推 WSL2。本仓库同时提供 NSIS/WiX 安装包脚本（`installer/`），可把构建产物打包成带自定义安装路径的 EXE/MSI。

---

## Windows 原生构建 + 安装包（一键）

本仓库提供一条**可复现**的 Windows 原生构建流水线：自动探测本机 VS / Windows SDK / LLVM，注入构建修复，编译 Ladybird 本体，最后打包成**精简**的 MSI / EXE。

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.0
```

脚本默认使用与本仓库同级的 `..\repo` 作为 Ladybird 源码目录；如果你的源码在别处，用 `-RepoDir` 指定即可（任意盘符都行）：

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 `
  -RepoDir D:\ladybird-official -Version 1.0.0
```

只想重新打包（已有 `Build\release\bin\Ladybird.exe`）：

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -SkipBuild
```

输出（`installer\out\`）：

- `Ladybird-1.0.0-x64-setup.exe`（NSIS，支持自定义安装路径）
- `Ladybird-1.0.0-x64.msi`（WiX，支持自定义安装路径）

### 前置要求

- **Visual Studio 2022**（Community / Build Tools 均可，需勾选 C++ 桌面开发组件）
- **Windows 10 SDK**（脚本自动探测已安装版本，推荐 `10.0.19041.0`）
- **LLVM / clang-cl**（`clang-cl.exe`、`llvm-rc.exe`，需在 PATH 中）
- **CMake 3.30+**、**Ninja**、**Python 3**、**Git**
- 打包额外需要 **WiX Toolset v3.14** 和 **NSIS 3**（仅需打包时）

### 它做了什么

`build-windows.ps1` 会依次：

1. 用 `apply-zh.ps1` 把本仓库的汉化资源（设置页语言选择框、`assets/`、`snippets/`、`patches/`）幂等注入 Ladybird 源码树；
2. 用 `vswhere` 定位 VS，进入 `vcvars64` 环境；
3. `apply_build_fixes.py` 把本仓库固化的 7 个 **overlay ports**（harfbuzz / qtbase / pthreads / openssl / skia / icu / ffmpeg 的 Windows 修复）合并进 Ladybird 源码树，并向 vcpkg 工具链注入 SDK / MT / INCLUDE / LIBPATH 修复——**全部自动探测本机环境，无硬编码路径，且幂等**；
4. 首次运行先 bootstrap vcpkg，再正式构建 `ladybird` 目标；
5. `package.ps1` 从构建产物自动推导路径，采集**运行时最小集**打包。

可单独重跑环境准备（幂等）：

```powershell
python .\windows\apply_build_fixes.py --ladybird ..\repo
```

### 安装包为什么小

上游 vcpkg 安装目录超过 1 GB，但其中绝大多数是构建期中间产物。打包脚本只保留运行时必需文件：

| 类别 | 体积 | 是否打包 |
| --- | --- | --- |
| 运行时 DLL（80 个） | 94 MB | ✅ |
| Qt 运行时插件（15 个 DLL） | 3.4 MB | ✅ |
| Ladybird.exe + 资源 | ~20 MB | ✅ |
| PDB 调试符号（78 个） | 432 MB | ❌ |
| 静态库 / 构建工具 / 头文件 | 650 MB+ | ❌ |

LZMA solid 压缩后安装包约 **60–100 MB**，与主流浏览器同量级。

### 已知限制

- Windows 原生构建在上游仍是 **experimental**，官方主推 WSL2。本仓库已固化本机能跑通所需的全部 port 修复，但不同机器（VS / SDK 版本差异）仍可能遇到新的上游编译问题；脚本会在锚点缺失时明确告警，而不是静默失败。
- 环境变量注入补丁定位在 vcpkg 工具链脚本上；若上游 vcpkg 大改这些文件，`apply_build_fixes.py` 会报"已打补丁"或跳过，需人工核对。
- 仅汉化 `about:settings` 设置页（见上文范围说明）。

> 如果你只想要一个能用的浏览器、不追求 `.exe` 安装包，官方 WSL2 路线更稳；汉化 overlay 的 `apply-zh.sh` 在 WSL2/Linux 下同样可用。

---

## 日常更新（每 3～6 个月拉一次官方）

一条命令完成「撤销汉化 → 拉取上游 → 重新注入」：

**Windows：**

```powershell
powershell -ExecutionPolicy Bypass -File .\update.ps1 -Repo ..\ladybird
```

**Linux / macOS / WSL2：**

```bash
bash ./update.sh --repo ../ladybird
```

只想检查有没有新提交、不改动任何文件：

```powershell
powershell -ExecutionPolicy Bypass -File .\update.ps1 -Repo ..\ladybird -CheckOnly
```

```bash
bash ./update.sh --repo ../ladybird --check-only
```

### 更多用法

| 目的 | PowerShell | Bash |
| --- | --- | --- |
| 不拉取，只重新注入 | `-SkipPull` | `--skip-pull` |
| 只做前端汉化，不打 C++ 补丁 | `-NoBackend` | `--no-backend` |
| 撤销汉化，恢复纯上游 | `apply-zh.ps1 -Revert` | `apply-zh.sh --revert` |
| 通过环境变量指定仓库 | `$env:LADYBIRD_REPO = "路径"` | `export LADYBIRD_REPO=路径` |

---

## 实现原理

1. **上游仓库零污染**：所有改动都在注入时产生；`apply-zh.ps1 -Revert` / `apply-zh.sh --revert` 后仓库完全干净，随时可 `git pull`。
2. **幂等标记**：HTML 注入块用 `<!-- LADYBIRD_ZH_I18N_BEGIN/END -->` 包裹，脚本每次「先删后插」，重复运行不会叠加。
3. **补丁自动跳过**：用 `git apply -R --check` 判断补丁是否已应用；新上游用 `git apply --3way` 智能合并。
4. **锚点校验**：脚本严格校验注入锚点数量，上游结构变化时会明确报错并停止，不会静默出错。

---

## 上游改版后怎么办

脚本依赖 `settings.html` 的两个锚点：

- `id="color-theme-title"`（外观面板的 Accent color 区块）
- `settings/advanced.js` 脚本引入行

如果官方改了这两处结构，脚本会报错并停止，源码停在「已拉取、未注入」的安全状态。处理步骤：

1. 打开报错指出的文件，确认锚点新写法；
2. 调整 `snippets/*.html` 里的片段缩进或位置，或更新脚本中的锚点正则；
3. 重新运行注入脚本。

C++/CMake 补丁冲突时：

```bash
git -C ../ladybird status          # 查看冲突文件
# 人工解决后
git -C ../ladybird add <文件>
bash ./apply-zh.sh --repo ../ladybird
```

---

## 已知限制

- 仅汉化设置页，不含 Qt 原生界面层与其他 about 页面。
- Windows 原生 MSI/EXE 依赖官方 experimental 原生构建；安装包脚本已准备好，但真实产物的可用性取决于上游构建是否成功。
- 上游大版本更新可能需要人工微调锚点，脚本会明确提示而不是静默失败。

---

## 许可证

本项目采用 [BSD-2-Clause](LICENSE)，与 Ladybird 上游许可证一致。汉化内容基于 Ladybird 的 `about:settings` 页面派生，版权归原作者及贡献者所有。
