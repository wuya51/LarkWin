# LarkWin — Ladybird 的 Windows 原生构建（非官方）

[English](README.md) | 简体中文

**LarkWin** 是 [Ladybird Browser](https://github.com/LadybirdBrowser/ladybird) 的 **Windows 原生构建**，为**非官方**项目，与 Ladybird Browser Initiative 无关。官方目前只发布 macOS / Linux 版本；本仓库提供一条**可复现**的流水线，自动准备构建环境 → 编译 → 打包成**精简**的 MSI / EXE 安装包（可自定义安装路径）。界面附带简单汉化（不完整），默认英文。

> 本项目的原生 Windows 构建由 [WorkBuddy](https://www.workbuddy.cn) 协助完成。

> **仅在 Windows 11 专业工作站版测试可用，其它 Windows 版本暂未测试。**

> 设计原则：上游 C++ / HTML 源码**保留英文原文**，简体中文只作为**数据**存在（`assets/QtI18n.h`、`assets/locales/zh-CN.js`），由 `apply-zh.ps1` 通过补丁 / 注入写入。因此界面可以在运行时中 ↔ 英互切。

---

## 简单汉化(不完整)

| 环节 | 行为 |
| --- | --- |
| 安装向导（EXE） | 弹出语言选择页，**默认 English**，可改选 简体中文；MSI 为英文向导 |
| 首次启动 | 采用安装时选的语言（后端 `uiLanguage` 仍为 `auto` 时生效） |
| 安装后 | 设置页「界面语言 / Interface language」可随时切到 English 或 简体中文，**无需重启** |
| 切换范围 | 设置页 / 关于本版本页 / 其他已汉化内部页面（WebUI）**和** Qt 原生菜单、按钮、提示、会话恢复卡片，全部同步切换 |

界面语言持久化在浏览器设置里；安装向导的选择只在用户第一次改动之前作为默认值。

---

## 目录结构

```
LarkWin/                       ← 本仓库（Windows 汉化 + 构建 + 打包）
├── README.md
├── overlay-manifest.json           ← 唯一数据源：上游基线 commit + 补丁清单 + 锚点规则 + 资源映射
├── LICENSE                        ← BSD-2-Clause（与 Ladybird 一致）
├── apply-zh.ps1                    ← 幂等注入 / 撤销汉化（读 manifest，Windows）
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
│   └── page-card-click-win.patch  ← Windows 恢复卡片按钮可点击修复
├── snippets/
│   ├── language-select.html       ← 语言下拉框 HTML 片段
│   ├── script-tags.html           ← i18n 脚本引入片段
│   ├── zh-info-tab-button.html    ← 关于本版本页 tab 按钮
│   └── zh-info-tab-panel.html     ← 关于本版本页面板
├── windows/                       ← Windows 原生构建 + 复现工具链
│   ├── bootstrap-tools.ps1        ← 环境自举：检测缺失工具并从官网自动安装
│   ├── build-windows.ps1          ← 一键构建 + 打包入口（自动调用自举脚本）
│   ├── overlay.py                 ← 上游更新伴侣：影响体检 / 验证 / 单补丁重生 / 基线推进
│   ├── check-upstream.ps1         ← 一键影响体检（月度更新第一件事）
│   ├── apply_build_fixes.py       ← 幂等注入 overlay ports + vcpkg 工具链修复
│   ├── fix-subsystem.ps1           ← exe 子系统 Console → GUI（消除黑色控制台窗口）
│   ├── add-pe-resources.py         ← 给 exe 注入图标与 VERSIONINFO（作者 / 版本）
│   └── overlay-ports/             ← 7 个 Windows 修复 port
└── installer/                     ← 精简 MSI / EXE 打包脚本
    ├── package.ps1                ← 只打包运行时文件（排除 PDB / 静态库）
    └── src/                       ← NSIS / WiX 模板 + en-US.wxl 英文本地化
```

---

## 路径一：直接下载安装包（绝大多数人）

到 [GitHub Releases](https://github.com/wuya51/LarkWin/releases/tag/v1.0.2) 下载：

- `Ladybird-1.0.2-x64-setup.exe`（NSIS，安装向导默认 English，可选 简体中文）
- `Ladybird-1.0.2-x64.msi`（WiX，英文向导，支持自定义路径）

安装步骤：

1. 双击安装包；EXE 会先弹出语言选择页（默认 English，可改 简体中文）。
2. 选择安装路径（默认 `C:\Program Files\Ladybird`，可改）。
3. 组件页：
   - `Ladybird 浏览器（必需）` —— 浏览器本体，必选。
   - `Microsoft Visual C++ 2015-2022 运行库 (x64)` —— **默认勾选**。
4. 安装完成后从桌面 / 开始菜单快捷方式启动。

运行库 DLL 随包携带（约 1.6 MB），不联网、不需要另下 `vc_redist`，也不需要安装任何构建工具。Universal CRT 由 Windows 10/11 自带。Ladybird浏览器由Ladybird Browser 团队开发、作者 wuya51 只构建原生 Windows的ladybird浏览器(简单汉化)。

---

## 路径二：clone 仓库自己构建（需要 `*.ps1`）

### 1. clone 两个仓库

```powershell
git clone https://github.com/LadybirdBrowser/ladybird.git repo
git -C repo checkout 830fbef69775299be78de87a2fe9dc99faed0442
git clone https://github.com/wuya51/LarkWin.git LarkWin
```

> 第二行的 commit 来自 `overlay-manifest.json` 的 `upstream.base_commit`，是本套补丁最后一次验证通过的上游版本，**checkout 到它可保证 100% 复现**。直接拉最新上游可能套不上补丁——想跟进新版本请走下面的[月度流程](#跟随上游更新月度流程)，体检报告会告诉你要改哪几处。

推荐把两个仓库放在同级目录（脚本默认就找同级的 `repo`）：

```
你的工作目录/
├── repo/            ← 官方源码（保持干净）
└── LarkWin/     ← 本仓库
```

### 2. 一键构建 + 打包

```powershell
cd LarkWin
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.2
```

脚本默认使用同级的 `..\repo` 作为 Ladybird 源码目录；源码在别处用 `-RepoDir` 指定即可（**任意盘符都行，没有写死 E 盘**）：

```powershell
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 `
  -RepoDir D:\ladybird-official -Version 1.0.2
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

## 跟随上游更新（月度流程）

上游 [LadybirdBrowser/ladybird](https://github.com/LadybirdBrowser/ladybird) 每天都在变，本仓库按月跟进。设计目标是**最小改动**：**不承诺"零改动"**——上游大版本重构时必然会动，工具的价值是让每次更新**只改真正被碰到的少数几处**，其余全部不用动。

### 为什么能做到

| 类别 | 上游更新时的表现 |
| --- | --- |
| `assets/` `snippets/` `installer/` `windows/` | 本仓库自有文件，上游怎么改都不受影响 |
| `overlay-manifest.json` 的 `injections` | 按结构特征锚点注入，上游改文案 / 加行不会失效 |
| `patches/*.patch` | 只有上游改到**该补丁**的上下文时才需要重做 |
| `overlay-manifest.json` 的 `upstream.base_commit` | 每次跟进只推进一行 |

所有触点集中在 `overlay-manifest.json` **一个文件**里（当前 15 个上游路径），`apply-zh.ps1` 与 `windows/overlay.py` 都读它，不存在第二份清单，也不会出现"脚本里写死一份、文档里又写一份"的漂移。

### 标准流程

```powershell
# 0. 撤销汉化，让官方源码恢复干净
powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Repo ..\repo -Revert

# 1. 拉取上游 / checkout 到本次要跟进的月度版本
git -C ..\repo fetch origin
git -C ..\repo checkout <新的上游 commit 或 tag>

# 2. 体检：这次更新到底要改哪几处（只读，不改源码）
powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1 -Fetch -ShowDiff
```

报告分三档：

- **SAFE** —— 没碰到任何触点 → 本次无需改动汉化层；
- **COMPATIBLE** —— 碰到了但补丁仍能套用、锚点仍在 → 本次无需改动汉化层；
- **REVIEW** —— 改动面收敛到少数几处，逐项列出具体补丁 / 锚点与上游 diff（大版本更新时的常态）。

```powershell
# 3. 只处理报告点名的项
#    补丁类：在新上游源码上手工重做该处改动后，只重生成这一个补丁
python .\windows\overlay.py regen backend-i18n.patch -y
#    注入类：只改 overlay-manifest.json 里对应那一条 anchor_lines，脚本一行不用动

# 4. 重新注入 + 只读体检
powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Repo ..\repo
powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1 -Action verify

# 5. 体检通过后才允许推进基线，并把 manifest 一起提交
python .\windows\overlay.py sync --target HEAD

# 6. 重新构建 + 打包
powershell -ExecutionPolicy Bypass -File .\windows\build-windows.ps1 -Version 1.0.2
```

### 其它常用命令

```powershell
python .\windows\overlay.py touchpoints    # 列出全部触点
python .\windows\overlay.py check --base <旧commit> --target <新commit>   # 复盘任意历史区间
python .\windows\overlay.py check --target HEAD~100                        # 模拟"上游跨度很大"时的报告
```

`apply-zh.ps1` 幂等：先清除所有 `LADYBIRD_ZH_I18N_BEGIN/END` 块再注入，重复运行不会重复代码；锚点必须**唯一命中**才注入，否则明确报错并提示改 manifest 里那一条规则，绝不静默失败。补丁用普通 `git apply` 按上下文匹配（允许行号偏移），对上游无关区域的改动更宽容。

### 首次 clone 想 100% 复现

`overlay-manifest.json` 的 `upstream.base_commit` 记录了本套补丁 / 锚点最后一次验证通过的上游版本。clone 上游后先 checkout 到它，补丁一定套得上：

```powershell
git clone https://github.com/LadybirdBrowser/ladybird.git repo
git -C repo checkout 830fbef69775299be78de87a2fe9dc99faed0442
```

想跟进更新版本就按上面的月度流程走，体检报告会告诉你还差哪几处。

---

## 已知限制

- **安全**：这是 alpha 阶段的非官方 Windows 构建，**没有进程沙箱**（上游只实现了 Linux / macOS 的沙箱）。请勿用于网银、邮箱等敏感账号；建议在 Windows 虚拟机里测试，不要当作日常浏览器。
- Windows 原生构建在上游仍是 **experimental**，官方主推 WSL2。本仓库已固化本机能跑通所需的全部 port 修复；不同机器（VS / SDK 版本差异）仍可能遇到新的上游编译问题。
- 汉化覆盖设置页（含「关于本版本」页）、Qt 原生菜单与会话恢复卡片；其他 about 页面（历史 / 下载 / 书签等）仍为英文。所有**已汉化**界面都会跟随语言切换，未汉化的页面保持英文。
- MSI 由 Windows Installer 决定向导语言，固定为英文；EXE 安装向导默认 English，可选 简体中文。两者安装后的浏览器都内置双语、可随时切换。

---

## 许可证

本项目采用 [BSD-2-Clause](LICENSE)，与 Ladybird 上游许可证一致。汉化内容基于 Ladybird 的 `about:settings` 页面派生，版权归原作者及贡献者所有。
