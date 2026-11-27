<#
.SYNOPSIS
    Ladybird 汉化版「拉取上游更新 + 重新注入汉化」一键流程。

.DESCRIPTION
    标准顺序：撤销汉化 -> 确认仓库干净 -> fetch + fast-forward -> 重新注入汉化。
    任何一步失败都会停下，不会留下半成品源码。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\update.ps1
    powershell -ExecutionPolicy Bypass -File .\update.ps1 -SkipPull   # 仅重新注入
    powershell -ExecutionPolicy Bypass -File .\update.ps1 -NoBackend  # 仅前端汉化
#>
[CmdletBinding()]
param(
    [string]$Repo = "",
    [string]$Overlay = "",
    [switch]$SkipPull,
    [switch]$NoBackend,
    [switch]$CheckOnly
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Overlay)) { $Overlay = Split-Path -Parent $PSCommandPath }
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
    throw "找不到 Ladybird 仓库，请用 -Repo 指定路径，例如：update.ps1 -Repo D:\ladybird-official"
}
$applyScript = Join-Path $Overlay "apply-zh.ps1"
if (-not (Test-Path $applyScript)) { throw "找不到注入脚本: $applyScript" }

function Say([string]$msg) { Write-Host $msg -ForegroundColor Cyan }
function Warn([string]$msg) { Write-Host $msg -ForegroundColor Yellow }
function Die([string]$msg) { throw $msg }

function Invoke-GitChecked([string[]]$gitArgs, [string]$errorMessage) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & git @gitArgs 2>&1 | ForEach-Object { Write-Host $_ }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    if ($code -ne 0) { Die $errorMessage }
    return $code
}

function Get-GitOutput([string[]]$gitArgs) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = & git @gitArgs 2>$null
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    if ($code -ne 0) { return $null }
    return ($out -join "`n")
}

Write-Host ""
Say "===== Ladybird 汉化版更新流程 ====="
$oldHead = Get-GitOutput @("-C", $Repo, "rev-parse", "--short", "HEAD")
Say "当前上游基线: $oldHead"

if ($CheckOnly) {
    Invoke-GitChecked @("-C", $Repo, "fetch", "origin") "fetch 失败，请检查网络或代理"
    $behind = Get-GitOutput @("-C", $Repo, "rev-list", "--count", "HEAD..origin/master")
    $ahead = Get-GitOutput @("-C", $Repo, "rev-list", "--count", "origin/master..HEAD")
    Say "上游落后 $([int]$behind) 个提交，本地领先 $([int]$ahead) 个提交"
    Say "检查完成，未修改任何文件。"
    exit 0
}

# ---------- 1. 撤销汉化，确保工作区干净 ----------
Say ""
Say "[1/4] 撤销现有汉化注入..."
& $applyScript -Repo $Repo -Overlay $Overlay -Revert
if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { Die "撤销汉化失败" }

$dirty = Get-GitOutput @("-C", $Repo, "status", "--porcelain")
if (-not [string]::IsNullOrWhiteSpace($dirty)) {
    Warn "工作区仍有未提交改动："
    Write-Host $dirty
    Die "请先手动处理这些改动，再运行更新（例如 git -C `"$Repo`" checkout -- .）"
}
Say "  工作区干净，可以安全拉取。"

# ---------- 2. 拉取上游 ----------
Say ""
if ($SkipPull) {
    Warn "[2/4] 已指定 -SkipPull，跳过拉取"
} else {
    Say "[2/4] 拉取上游 origin/master..."
    Invoke-GitChecked @("-C", $Repo, "fetch", "origin") "fetch 失败，请检查网络或代理"
    Invoke-GitChecked @("-C", $Repo, "merge", "--ff-only", "origin/master") "快进失败：本地有额外提交或不兼容改动，请人工处理"
}
$newHead = Get-GitOutput @("-C", $Repo, "rev-parse", "--short", "HEAD")
if ($oldHead -eq $newHead) { Say "  上游无新提交，仍为 $newHead" }
else { Say "  已更新: $oldHead -> $newHead" }

# ---------- 3. 重新注入汉化 ----------
Say ""
Say "[3/4] 重新注入汉化..."
if ($NoBackend) {
    & $applyScript -Repo $Repo -Overlay $Overlay -NoBackend
} else {
    & $applyScript -Repo $Repo -Overlay $Overlay
}
if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { Die "汉化注入失败，请按上方错误提示检查锚点或补丁" }

# ---------- 4. 结果 ----------
Say ""
Say "[4/4] 最终结果："
& git -C $Repo status --short
Write-Host ""
Say "更新完成。当前源码 = 上游 $newHead + 汉化 overlay。"
Warn "提示：构建前请确认 CMake 已重新配置，以纳入新增的资源文件。"
