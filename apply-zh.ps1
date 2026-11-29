<#
.SYNOPSIS
    幂等注入 Ladybird 设置页汉化（上游仓库保持可 git pull）。

.DESCRIPTION
    - 对 settings.html 做「先移除标记块、再重新注入」的幂等操作，可重复运行。
    - 从 overlay/assets 复制汉化资源到源码目录。
    - 用 git apply 应用 C++ 后端、CMake 资源注册与 Qt 运行时中英双语补丁（已应用则跳过）。
    - -Revert 可完整撤销所有注入，把仓库恢复到干净的上游状态。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1
    powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Revert
#>
[CmdletBinding()]
param(
    [string]$Repo = "",
    [string]$Overlay = "",
    [switch]$NoBackend,
    [switch]$Revert
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Overlay)) {
    $Overlay = Split-Path -Parent $PSCommandPath
}
if ([string]::IsNullOrWhiteSpace($Repo)) {
    if (-not [string]::IsNullOrWhiteSpace($env:LADYBIRD_REPO)) {
        $Repo = $env:LADYBIRD_REPO
    } else {
        $parent = Split-Path -Parent $Overlay
        $candidate = Join-Path $parent "repo"
        if (Test-Path (Join-Path $candidate ".git")) { $Repo = $candidate }
    }
}
if ([string]::IsNullOrWhiteSpace($Repo) -or -not (Test-Path (Join-Path $Repo ".git"))) {
    throw "找不到 Ladybird 仓库，请用 -Repo 指定路径，例如：apply-zh.ps1 -Repo D:\ladybird-official"
}

$settingsHtml = Join-Path $Repo "Base\res\ladybird\about-pages\settings.html"
$settingsDir = Join-Path $Repo "Base\res\ladybird\about-pages\settings"
$markerPattern = '(?s)[ \t]*<!-- LADYBIRD_ZH_I18N_BEGIN -->.*?<!-- LADYBIRD_ZH_I18N_END -->[ \t]*\r?\n?'

function Read-Utf8([string]$path) {
    return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}
function Write-Utf8([string]$path, [string]$text) {
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($path, $text, $enc)
}
function Say([string]$msg) { Write-Host $msg -ForegroundColor Cyan }
function Warn([string]$msg) { Write-Host $msg -ForegroundColor Yellow }

function Invoke-GitQuiet([string[]]$gitArgs) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & git @gitArgs 2>&1 | Out-Null
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
}

if (-not (Test-Path $settingsHtml)) { throw "找不到设置页文件: $settingsHtml" }

# ---------- 1. HTML 幂等注入 / 撤销 ----------
$html = Read-Utf8 $settingsHtml
$newline = if ($html.Contains("`r`n")) { "`r`n" } else { "`n" }

if ($Revert) {
    $before = $html
    $html = [regex]::Replace($html, $markerPattern, '')
    if ($html -ne $before) {
        Write-Utf8 $settingsHtml $html
        Say "  [撤销] 已移除 settings.html 中的汉化注入块"
    } else {
        Warn "  [跳过] settings.html 中没有汉化注入块"
    }
} else {
    # 先清掉旧注入，保证幂等
    $html = [regex]::Replace($html, $markerPattern, '')
    $html = $html.TrimEnd("`r", "`n") + $newline

    $selectSnippet = (Read-Utf8 (Join-Path $Overlay "snippets\language-select.html")).Replace("`r`n", "`n").Replace("`n", $newline)
    $scriptSnippet = (Read-Utf8 (Join-Path $Overlay "snippets\script-tags.html")).Replace("`r`n", "`n").Replace("`n", $newline)

    # 锚点 1：外观面板中的 Accent color 区块之前
    $anchorPattern1 = '(?m)^(?<indent>[ \t]*)<div class="card-group inline-container">[ \t]*\r?\n[ \t]*<span id="color-theme-title">'
    $hits1 = [regex]::Matches($html, $anchorPattern1)
    if ($hits1.Count -ne 1) {
        throw "锚点1（color-theme-title）匹配到 $($hits1.Count) 处，上游结构可能已变化，请人工检查 settings.html"
    }
    $anchor1 = $hits1[0].Value
    $html = $html.Replace($anchor1, $selectSnippet + $anchor1)

    # 锚点 2：第一个设置模块脚本 advanced.js 之前
    $anchorPattern2 = '(?m)^(?<indent>[ \t]*)<script src="resource://ladybird/about-pages/settings/advanced\.js" type="module"></script>'
    $hits2 = [regex]::Matches($html, $anchorPattern2)
    if ($hits2.Count -ne 1) {
        throw "锚点2（advanced.js 脚本引入）匹配到 $($hits2.Count) 处，上游结构可能已变化，请人工检查 settings.html"
    }
    $anchor2 = $hits2[0].Value
    $html = $html.Replace($anchor2, $scriptSnippet + $anchor2)

    Write-Utf8 $settingsHtml $html
    Say "  [完成] settings.html 已注入语言选择框与 i18n 脚本"
}

# ---------- 2. 汉化资源复制 / 删除 ----------
$assetMap = @(
    @{ Src = "i18n.js"; Dst = "i18n.js" },
    @{ Src = "ui-language.js"; Dst = "ui-language.js" },
    @{ Src = "locales\zh-CN.js"; Dst = "locales\zh-CN.js" }
)
foreach ($item in $assetMap) {
    $dst = Join-Path $settingsDir $item.Dst
    if ($Revert) {
        if (Test-Path $dst) {
            Remove-Item -LiteralPath $dst -Force
            Say "  [撤销] 已删除 $($item.Dst)"
        }
    } else {
        $dir = Split-Path -Parent $dst
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath (Join-Path $Overlay "assets\$($item.Src)") -Destination $dst -Force
    }
}
if (-not $Revert) { Say "  [完成] 已复制 3 个汉化资源文件" }

# ---------- 2b. Qt 运行时双语字典头 ----------
# 中文文案只存在于这个生成的数据文件里；C++ 源码保留上游英文原文。
$qtHeader = Join-Path $Repo "UI\Qt\QtI18n.h"
if ($Revert) {
    if (Test-Path $qtHeader) {
        Remove-Item -LiteralPath $qtHeader -Force
        Say "  [撤销] 已删除 UI\Qt\QtI18n.h"
    }
} else {
    $qtSrc = Join-Path $Overlay "assets\QtI18n.h"
    if (-not (Test-Path $qtSrc)) { throw "找不到 Qt 双语字典头: $qtSrc" }
    Copy-Item -LiteralPath $qtSrc -Destination $qtHeader -Force
    Say "  [完成] 已复制 UI\Qt\QtI18n.h（中英字典数据 + 运行时翻译器）"
}

# ---------- 3. 后端 / CMake 补丁 ----------
$patches = @("backend-i18n.patch", "cmake-resources.patch", "qt-runtime-i18n.patch", "page-card-click-win.patch", "zh-info-page.patch")
foreach ($patch in $patches) {
    if ($NoBackend -and $patch -eq "backend-i18n.patch") { continue }
    $patchPath = Join-Path $Overlay "patches\$patch"
    if (-not (Test-Path $patchPath)) { throw "找不到补丁: $patchPath" }

    if ($Revert) {
        $code = Invoke-GitQuiet @("-C", $Repo, "apply", "-R", $patchPath)
        if ($code -eq 0) { Say "  [撤销] 已反向应用 $patch" }
        else { Warn "  [跳过] $patch 当前未应用" }
        continue
    }

    # git apply -R --check 成功 => 该补丁已经应用过
    $code = Invoke-GitQuiet @("-C", $Repo, "apply", "-R", "--check", $patchPath)
    if ($code -eq 0) {
        Say "  [跳过] $patch 已应用"
        continue
    }
    # Plain apply: the HTML injections always leave settings.html dirty relative
    # to the git index, which makes --3way fail with "does not match index".
    # Context matching (with offsets) is sufficient and survives upstream drift.
    $code = Invoke-GitQuiet @("-C", $Repo, "apply", $patchPath)
    if ($code -ne 0) {
        throw "补丁 $patch 应用失败（上游改动冲突），请运行 git -C `"$Repo`" status 查看冲突文件"
    }
    Say "  [完成] 已应用 $patch"
}

# ---------- 4. 摘要 ----------
Write-Host ""
Say "=== 当前仓库状态 ==="
& git -C $Repo status --short
Write-Host ""
if ($Revert) {
    Say "撤销完成。仓库现在应能直接 git pull。"
} else {
    Say "汉化注入完成。可以开始构建；重复运行本脚本不会产生重复代码。"
}
