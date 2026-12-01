# LarkWin Windows 安装包（支持自定义安装路径）

[English](README.md) | 简体中文

本目录提供两套 Windows 安装包脚本，**都支持默认安装目录 + 安装时自定义路径**：

| 脚本 | 产物 | 默认路径 | 自定义路径机制 |
|------|------|----------|----------------|
| `src/ladybird.nsi` (NSIS 3) | `Ladybird-<版本>-x64-setup.exe` | `C:\Program Files\Ladybird` | MUI 目录选择页 + `InstallDirRegKey` 记住上次路径 |
| `src/ladybird.wxs` (WiX 3) | `Ladybird-<版本>-x64.msi` | `C:\Program Files\Ladybird\` | `WIXUI_INSTALLDIR` → `INSTALLFOLDER`，安装向导"选择目标位置"页 |

两套都包含：开始菜单快捷方式、桌面快捷方式、卸载程序、注册表卸载信息。安装界面支持英文与简体中文（NSIS 版）。

## 目录结构

```
installer/
  src/
    ladybird.nsi            # NSIS 脚本（EXE）
    ladybird.wxs            # WiX 脚本（MSI）
    payload-components.wxs  # heat 自动生成的 payload 文件清单（构建时刷新）
  assets/
    ladybird.ico            # 安装包图标
    LICENSE.txt / LICENSE.rtf
  payload/                  # 待打包的 Ladybird 构建产物（exe + DLL + 资源）
  out/                      # 生成的安装包
  package.ps1               # 一键打包脚本
```

## 打包流程（构建成功后执行）

```powershell
powershell -ExecutionPolicy Bypass -File .\package.ps1 -Version 1.0.1
```

所有路径都从脚本位置自动推导（Ladybird 源码默认在同级 `..\repo`，vcpkg 目录从 `BuildDir` 反推）。如果源码在别处，才需要显式覆盖：

```powershell
powershell -ExecutionPolicy Bypass -File .\package.ps1 `
  -Version 1.0.1 `
  -BuildDir "D:\ladybird-official\Build\release\bin"
```

也可以直接跑上层的一键脚本（自动定位这些路径）：`windows\build-windows.ps1`。

脚本会先校验构建产物确实包含汉化层（`settings.html` 注入标记 + `i18n.js`），再定位 `Ladybird.exe`，然后**只采集运行时最小集**到 `payload/`：

- exe 目录下的 exe / DLL / 资源（逐文件复制，跳过 `.pdb/.lib/.exp/.obj/...`）
- vcpkg `bin/` 中尚未复制到 exe 旁的 DLL
- Qt `plugins/` 下的运行时插件 DLL（`qwindows.dll`、imageformats、tls 等）

最后用 `heat` 刷新 WiX 清单 → 编译 MSI → 编译 EXE。这样生成的包约 60–100 MB，而不是把 1.2 GB 的构建目录整个打进去。

## 自定义安装路径如何工作

- **默认**：两套脚本默认都装到 `C:\Program Files\Ladybird`（64 位）。
- **自定义**：安装向导会显示目录选择页，用户可改为任意路径（如 `D:\Apps\Ladybird`）。
- **记住路径**：NSIS 版把用户选的路径写入注册表 `InstallLocation`，下次升级安装默认带出上次路径。

## 验证状态（占位文件测试）

用占位 `Ladybird.exe` + DLL 验证过：
- NSIS：`makensis.exe /DAPP_VERSION=1.0.1 ladybird.nsi` → 生成 EXE ✅
- WiX：`candle` + `light -b payload -sice:ICE80 -ext WixUIExtension` → 生成 MSI ✅

## 构建状态

- 安装包脚本已用占位文件验证可编译：NSIS 生成 EXE、WiX 生成 MSI。
- 本机原生构建环境已修复两个常见问题：
  1. Windows SDK 版本强制为已安装的 `10.0.19041.0`，避免探测到未安装的 `22631`；
  2. `CMAKE_MT` 显式指向已安装的 SDK `mt.exe`，避免被解析成无效的 `/x64/mt.exe`。
- 构建过程中安全中心可能拦截 `reg.exe` 的注册表旁支探测；该项不影响编译器和链接器主路径，以 CMake/vcpkg 日志为准。
- Ladybird 官方 Windows 原生构建仍是 **experimental（实验性）**，官方主推 WSL2；原生构建可能功能残缺或失败，这一点必须如实说明。

一旦构建产出真实的 `Ladybird.exe`，运行上面的 `package.ps1` 即可得到带自定义路径的 MSI/EXE。
