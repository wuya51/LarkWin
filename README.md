# Ladybird Windows 汉化版（MSI / EXE）

给 [Ladybird Browser](https://github.com/LadybirdBrowser/ladybird) 的 Windows 原生构建加上**单包内置的中英双语界面**，并提供一条**可复现**的流水线：自动注入汉化 → 自动准备构建环境 → 编译 → 打包成**精简**的 MSI / EXE 安装包（可自定义安装路径）。

- **下载安装包的人**：直接双击安装即可，不需要任何 `*.ps1`，也不需要装构建环境。
- **clone 仓库自己构建的人**：用仓库里的 `*.ps1` 一键复现，脚本会自动检测并补齐构建工具。

> 设计原则：上游 C++ / HTML 源码**保留英文原文**，简体中文只作为**数据**存在（`assets/QtI18n.h`、`assets/locales/zh-CN.js`），由 `apply-zh.ps1` 通过补丁 / 注入写入。业务逻辑里没有任何散落的中文硬编码，因此界面可以在运行时中 ↔ 英互切。

---

## 一个安装包，两种语言

| 环节 | 行为 |
| --- | --- |
| 安装向导（EXE） | 弹出语言选择页，**默认简体中文**，可改选 English；MSI 为中文向导 |
| 首次启动 | 采用安装时选的语言（后端 `uiLanguage` 仍为 `auto` 时生效） |
| 安装后 | 设置页「界面语言 / Interface language」可随时切到 English 或 简体中文，**无需重装、无需重启** |
| 切换范围 | 设置页 / 汉化信息页 / 其他已汉化内部页面（WebUI）**和** Qt 原生菜单、按钮、提示、会话恢复卡片，全部同步切换 |

界面语言持久化在浏览器设置里；安装向导的选择只在用户第一次改动之前作为默认值。

---

## 目录结构

```
ladybird-zh/                       ← 本仓库（Windows 汉化 + 构建 + 打包）
├── README.md
├── LICENSE                        ← BSD-2-Clause（与 Ladybird 一致）
├── apply-zh.ps1                    ← 幂等注入 / 撤销汉化（Windows）
├── assets/                        ← 汉化数据（中文只在这里）
│   ├── QtI18n.h                   ← Qt 原生界面中英字典 + 运行时翻译器（生成物）
│   ├── i18n.js                    ← WebUI 翻译引擎（英文原文为 key，可无损还原）
│   ├── ui-language.js             ← 设置页语言下拉框联动
│   ├── locales/zh-CN.js           ← WebUI 简体中文词库
│   └── ladybird.ico                ← 应用 / 快捷方式图标
├── patches/
│   ├── backend-i18n.patch         ← C++ 后端：uiLanguage 设置持久化与观察者
│   ├── cmake-resources.patch      ← CMake：注册新增资源 + locales 子目录
│   ├── qt-runtime-i18n.patch       ← Qt 渲染点挂翻译钩子 + 语言变化刷新（源码保持英文）
│   ├── page-card-click-win.patch  ← Windows 恢复卡片按钮可点击修复
│   └── zh-info-page.patch         ← 设置页「高级」下的汉化信息页（英文原文）
├── snippets/
│   ├── language-select.html       ← 语言下拉框 HTML 片段
│   └── script-tags.html           ← i18n 脚本引入片段
├── windows/                       ← Windows 原生构建 + 复现工具链
│   ├── bootstrap-tools.ps1        ← 环境自举：检测缺失工具并从官网自动安装
│   ├── build-windows.ps1          ← 一键构建 + 打包入口（自动调用自举脚本）
│   ├── apply_build_fixes.py       ← 幂等注入 overlay ports + vcpkg 工具链修复
│   ├── fix-subsystem.ps1           ← exe 子系统 Console → GUI（消除黑色控制台窗口）
│   ├── add-pe-resources.py         ← 给 exe 注入图标与 VERSIONINFO（作者 / 版本）
│   └── overlay-ports/             ← 7 个 Windows 修复 port
└── installer/                     ← 精简 MSI / EXE 打包脚本
    ├── package.ps1                ← 只打包运行时文件（排除 PDB / 静态库）
    └── src/                       ← NSIS / WiX 模板 + zh-CN.wxl 中文本地化
```

---

## 路径一：直接下载安装包（绝大多数人）

到 [GitHub Releases](https://github.com/wuya51/ladybird/releases/tag/v1.0.0) 下载：

- `Ladybird-1.0.0-x64-setup.exe`（NSIS，安装向导可选中文 / English）
- `Ladybird-1.0.0-x64.msi`（WiX，中文向导，支持自定义路径）

安装步骤：

1. 双击安装包；EXE 会先弹出语言选择页（默认简体中文，可改 English）。
2. 选择安装路径（默认 `C:\Program Files\Ladybird`，可改）。
3. 组件页：
   - `Ladybird 浏览器（必需）` —— 浏览器本体，必选。
   - `Microsoft Visual C++ 2015-2022 运行库 (x64)` —— **默认勾选**。
     - 系统**已安装**该运行库：本项**灰色显示、锁定勾选、无法取消**（说明已检测到）。
     - 系统**未安装**：默认勾选，但可以点击取消。
4. 安装完成后从桌面 / 开始菜单快捷方式启动。

运行库 DLL 随包携带（约 1.6 MB），不联网、不需要另下 `vc_redist`，也不需要安装任何构建工具。Universal CRT 由 Windows 10/11 自带。安装后的 `*.exe` 带图标，右键「属性 → 详细信息」可看到版本 `1.0.0`、上游原作者 Ladybird Browser 团队、汉化作者 `wuya51` 与项目地址。

---

## 路径二：clone 仓库自己构建（需要 `*.ps1`）

### 1. clone 两个仓库

```powershell
git clone https://github.com/LadybirdBrowser/ladybird.git repo
git clone https://github.com/wuya51/ladybird.git ladybird-zh
```

推荐把两个仓库放在同级目录（脚本默认就找同级的 `repo`）：

```
你的工作目录/
├── repo/            ← 官方源码（保持干净）
└── ladybird-zh/     ← 本仓库
```

### 2. 一键构建 + 打包

```powershell
cd ladybird-zh
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.0
```

脚本默认使用同级的 `..\repo` 作为 Ladybird 源码目录；源码在别处用 `-RepoDir` 指定即可（**任意盘符都行，没有写死 E 盘**）：

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 `
  -RepoDir D:\ladybird-official -Version 1.0.0
```

输出在 `installer\out\`，即上面两个安装包。

### 3. 只重新打包（已有构建产物）

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -SkipBuild
```

### 前置要求（无需手动安装）

**只有这条路径需要构建工具**，且由脚本自动处理。一键脚本会先运行 `windows/bootstrap-tools.ps1`：逐个检测下列工具，缺哪个就**从官网直链下载并静默安装**（VS 自动勾选 C++ 桌面开发工作负载与 Windows 11 SDK），已装的自动跳过、不会覆盖：

- Visual Studio 2022（Community / Build Tools，含 C++ 桌面开发工作负载）
- Windows SDK（随 VS 工作负载一起装）
- LLVM / clang-cl（`clang-cl.exe`、`llvm-rc.exe`）
- CMake、Ninja、Python 3、Git
- 打包额外需要 WiX Toolset v3.14 与 NSIS 3（用 `-SkipPackagingTools` 可跳过）

想先看看缺什么而不安装，可单独运行检测模式：

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\bootstrap-tools.ps1 -CheckOnly
```

> 安装 VS 等系统级工具会触发 UAC 提权，请允许。路径全部走各工具官方默认位置，不依赖任何固定盘符。若网络访问官网受限，可自行装好对应工具再跑一键脚本，脚本会检测到并跳过。

---

## 一键脚本做了什么

`build-windows.ps1` 会依次：

0. 用 `bootstrap-tools.ps1` 自动检测构建 / 打包所需工具，缺的从官网下载安装（已装的跳过）；
1. 用 `apply-zh.ps1` 把汉化资源（语言选择框、`assets/`、`snippets/`、`patches/`）**幂等注入**源码树：中文只以数据字典形式进入，源码保留英文；
2. 用 `vswhere` 定位 VS，进入 `vcvars64` 环境；
3. `apply_build_fixes.py` 把 7 个 **overlay ports**（harfbuzz / qtbase / pthreads / openssl / skia / icu / ffmpeg 的 Windows 修复）合并进源码树，并向 vcpkg 工具链注入 SDK / MT / INCLUDE / LIBPATH 修复——**全部自动探测本机环境，无硬编码路径，且幂等**；
4. 首次运行先 bootstrap vcpkg，再正式构建 `ladybird` 目标（日志带运行时间与百分比进度条）；
5. `package.ps1` 校验汉化标记后采集**运行时最小集**，注入 exe 图标 / 版本资源、修正 GUI 子系统，最后产出 MSI + EXE。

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

`apply-zh.ps1` 幂等：重复运行不会重复注入；补丁使用 `git apply` 按上下文匹配（允许行号偏移），上游小幅改动通常能自动套用，锚点缺失时会明确报错而不是静默失败。

---

## 已知限制

- Windows 原生构建在上游仍是 **experimental**，官方主推 WSL2。本仓库已固化本机能跑通所需的全部 port 修复；不同机器（VS / SDK 版本差异）仍可能遇到新的上游编译问题。
- 汉化覆盖设置页（含「汉化信息」页）、Qt 原生菜单与会话恢复卡片；其他 about 页面（历史 / 下载 / 书签等）仍为英文。所有**已汉化**界面都会跟随语言切换，未汉化的页面保持英文。
- MSI 由 Windows Installer 决定向导语言，固定为简体中文；EXE 安装向导可显式选择中文 / English。两者安装后的浏览器都内置双语、可随时切换。

---

## 许可证

本项目采用 [BSD-2-Clause](LICENSE)，与 Ladybird 上游许可证一致。汉化内容基于 Ladybird 的 `about:settings` 页面派生，版权归原作者及贡献者所有。
