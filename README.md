# Ladybird 设置页汉化（Windows MSI / EXE）

给 [Ladybird Browser](https://github.com/LadybirdBrowser/ladybird) 的**设置页**加上简体中文界面，并提供一条**可复现**的 Windows 原生构建流水线：自动注入汉化 → 自动准备构建环境 → 编译 Ladybird → 打包成**精简**的 MSI / EXE 安装包（支持自定义安装路径）。

官方源码仓库保持干净，所有汉化与 Windows 构建修复都放在本仓库里，通过脚本幂等注入。

> 范围说明：汉化覆盖 `about:settings` 设置页与 Qt 原生菜单（新建标签页 / 设置 / 下载 / 退出等）。菜单中文由编译期补丁替换，固定为中文；设置页里的 Interface language 只作用于设置页本身。其他内部页面（历史 / 下载 / 书签等）仍为英文。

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
│   ├── bootstrap-tools.ps1        ← 环境自举：检测缺失工具并从官网自动安装
│   ├── build-windows.ps1          ← 一键构建 + 打包入口（自动调用自举脚本）
│   ├── apply_build_fixes.py       ← 幂等注入 overlay ports + vcpkg 工具链修复
│   └── overlay-ports/             ← 7 个 Windows 修复 port
└── installer/                     ← 精简 MSI / EXE 打包脚本
    ├── package.ps1                ← 只打包运行时文件（排除 PDB / 静态库）
    └── src/                       ← NSIS / WiX 模板
```

---

## 前置要求（无需手动安装）

**只需要 Python 之外的环境由脚本自动处理。** 一键脚本会先运行 `windows/bootstrap-tools.ps1`：逐个检测下列工具，缺哪个就**从官网直链下载并静默安装**（VS 会自动勾选 C++ 桌面开发工作负载与 Windows 11 SDK），已装的自动跳过、不会覆盖：

- Visual Studio 2022（Community / Build Tools，含 C++ 桌面开发工作负载）
- Windows SDK（随 VS 工作负载一起装）
- LLVM / clang-cl（`clang-cl.exe`、`llvm-rc.exe`）
- CMake、Ninja、Python 3、Git
- 打包额外需要 WiX Toolset v3.14 与 NSIS 3（用 `-SkipPackagingTools` 可跳过）

想先看看缺什么而不安装，可单独运行检测模式：

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\bootstrap-tools.ps1 -CheckOnly
```

> 说明：安装 VS 等系统级工具会触发 UAC 提权，请允许。安装路径全部走各工具官方默认位置，不依赖任何固定盘符。如果所在网络访问 GitHub / 官网受限，可自行装好对应工具再跑一键脚本，脚本会检测到并跳过。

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

### 安装时会发生什么（无需手动装环境）

别人下载上面任一安装包，**不需要预先安装任何构建工具或运行库**：

- 两个安装向导都在**选择安装路径之后**显示一个**组件勾选页**：
  - `Ladybird Browser (required)` —— 浏览器本体（必选）
  - `Microsoft Visual C++ 2015-2022 Runtime (x64)` —— C++ 运行库（**默认勾选**）
- 所需 VC++ 运行库 DLL（`vcruntime140` / `msvcp140` 等约 1.6 MB）已**随包携带**，勾选后直接装到 `bin\` 旁边，不联网、不另下 `vc_redist`。干净 Windows 保持默认勾选即可开箱即用；若系统已装过 VC++ 运行库也可取消勾选。
- Universal CRT（`api-ms-win-crt-*`）由 Windows 10/11 系统自带，无需打包。

### 3. 只重新打包（已有构建产物）

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -SkipBuild
```

---

## 一键脚本做了什么

`build-windows.ps1` 会依次：

0. 用 `bootstrap-tools.ps1` 自动检测构建/打包所需工具，缺的从官网下载安装（已装的跳过）；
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
- 汉化覆盖 `about:settings` 设置页与 Qt 原生菜单；其他 about 页面（历史 / 下载 / 书签等）仍为英文。Qt 菜单中文为编译期补丁替换，固定中文，不随设置页语言切换。

---

## 许可证

本项目采用 [BSD-2-Clause](LICENSE)，与 Ladybird 上游许可证一致。汉化内容基于 Ladybird 的 `about:settings` 页面派生，版权归原作者及贡献者所有。
