<#
.SYNOPSIS
    幂等注入 Ladybird 汉化层（上游仓库保持可 git pull）。

.DESCRIPTION
    所有「触点」都定义在仓库根的 overlay-manifest.json 这一个文件里：
      - assets     : 复制到源码树的独立资源（不修改上游任何一行）
      - injections : HTML 锚点注入（先清除 marker 块再注入，因此幂等）
      - patches    : 必须落到上游源码里的少量 C++ / CMake 补丁
      - upstream   : 本套汉化最后一次验证通过的上游 commit

    上游月度更新时：先看 windows/check-upstream.ps1 的体检报告，只修报告里
    点名的那一条规则 / 那一个补丁，其余全部不用动。

    -Revert 可完整撤销所有注入，把仓库恢复到干净的上游状态（便于 git pull）。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1
    powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Repo D:\ladybird-official
    powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -VerifyOnly
    powershell -ExecutionPolicy Bypass -File .\apply-zh.ps1 -Revert
#>
[CmdletBinding()]
param(
    [string]$Repo = "",
    [string]$Overlay = "",
    [switch]$NoBackend,
    [switch]$Revert,
    [switch]$VerifyOnly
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

function Say([string]$msg)  { Write-Host $msg -ForegroundColor Cyan }
function Warn([string]$msg) { Write-Host $msg -ForegroundColor Yellow }
function Read-Utf8([string]$path)  { return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) }
function Write-Utf8([string]$path, [string]$text) {
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($path, $text, $enc)
}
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

# ---------- 0. 单一数据源 ----------
$manifestPath = Join-Path $Overlay "overlay-manifest.json"
if (-not (Test-Path $manifestPath)) { throw "找不到 overlay-manifest.json: $manifestPath" }
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($manifest.schema -ne 1) { throw "不支持的 manifest schema: $($manifest.schema)" }

if ($VerifyOnly) {
    $py = (Get-Command python -ErrorAction SilentlyContinue).Source
    if (-not $py) { $py = "python3" }
    & $py (Join-Path $Overlay "windows\overlay.py") verify --repo $Repo --overlay $Overlay
    exit $LASTEXITCODE
}

# 上游基线提示（不阻断：月度更新后跑 overlay.py sync 即可推进）
$head = (& git -C $Repo rev-parse HEAD 2>$null)
if ($head) { $head = ($head | Select-Object -First 1).ToString().Trim() }
if ($head -and $head -ne $manifest.upstream.base_commit) {
    Warn "注意：上游 HEAD ($($head.Substring(0, [Math]::Min(8, $head.Length)))) 与 manifest 基线 ($($manifest.upstream.base_commit.Substring(0,8))) 不同。"
    Warn "      建议先运行 windows\check-upstream.ps1 看影响报告，确认无误后用 overlay.py sync 推进基线。"
}

$markerBegin = [regex]::Escape($manifest.marker.begin)
$markerEnd   = [regex]::Escape($manifest.marker.end)
$markerPattern = "(?s)[ \t]*$markerBegin.*?$markerEnd[ \t]*\r?\n?"

# ---------- 1. HTML 锚点注入 / 撤销 ----------
# 目前所有 injection 都落在 settings.html；按文件分组处理，未来加文件无需改本脚本。
$injectionFiles = @($manifest.injections | ForEach-Object { $_.file } | Select-Object -Unique)
foreach ($relFile in $injectionFiles) {
    $target = Join-Path $Repo ($relFile -replace '/', '\')
    if (-not (Test-Path $target)) { throw "找不到注入目标文件: $target" }

    $text = (Read-Utf8 $target).Replace("`r`n", "`n")
    $beforeCleanup = $text
    $text = [regex]::Replace($text, $markerPattern, '')
    $removed = ($text -ne $beforeCleanup)

    if ($Revert) {
        if ($removed) {
            Write-Utf8 $target $text
            Say "  [撤销] 已移除 $(Split-Path -Leaf $target) 中的全部注入块"
        } else {
            Warn "  [跳过] $(Split-Path -Leaf $target) 中没有注入块"
        }
        continue
    }

    # 去掉尾部多余空行，末尾保留单个换行，保证注入结果稳定
    $text = $text.TrimEnd("`n") + "`n"

    foreach ($rule in ($manifest.injections | Where-Object { $_.file -eq $relFile })) {
        $snippetPath = Join-Path $Overlay ($rule.snippet -replace '/', '\')
        if (-not (Test-Path $snippetPath)) { throw "找不到片段 $($rule.id): $snippetPath" }
        $snippet = (Read-Utf8 $snippetPath).Replace("`r`n", "`n").TrimEnd("`n")

        $needle = @($rule.anchor_lines)
        if ($needle.Count -lt 1) { throw "规则 $($rule.id) 缺少 anchor_lines" }

        $lines = New-Object 'System.Collections.Generic.List[string]'
        foreach ($l in ($text -split "`n")) { $lines.Add($l) }

        $hits = New-Object 'System.Collections.Generic.List[int]'
        for ($i = 0; $i -le ($lines.Count - $needle.Count); $i++) {
            $ok = $true
            for ($j = 0; $j -lt $needle.Count; $j++) {
                if ($lines[$i + $j].IndexOf([string]($needle[$j]), [StringComparison]::Ordinal) -lt 0) {
                    $ok = $false; break
                }
            }
            if ($ok) { $hits.Add($i) }
        }
        if ($hits.Count -ne 1) {
            throw "注入规则 '$($rule.id)' 的锚点匹配到 $($hits.Count) 处（应为 1）。`n" +
                  "上游结构可能已变化。请打开 overlay-manifest.json 只修改这一条规则的 anchor_lines，`n" +
                  "或先运行 windows\check-upstream.ps1 查看完整影响报告。"
        }

        switch ($rule.mode) {
            "insert_before_line"  { $insertAt = $hits[0] }
            "insert_before_lines" { $insertAt = $hits[0] }
            "insert_after_line"   { $insertAt = $hits[0] + $needle.Count }
            default { throw "规则 $($rule.id) 使用了未知 mode: $($rule.mode)" }
        }
        $lines.InsertRange($insertAt, [string[]]($snippet -split "`n"))
        $text = ($lines -join "`n")
        Say "  [注入] $($rule.id) → $(Split-Path -Leaf $target)"
    }

    Write-Utf8 $target $text
}

# ---------- 2. 独立资源复制 / 删除 ----------
foreach ($item in $manifest.assets) {
    $dst = Join-Path $Repo ($item.dst -replace '/', '\')
    if ($Revert) {
        if (Test-Path $dst) {
            Remove-Item -LiteralPath $dst -Force
            Say "  [撤销] 已删除 $($item.dst)"
        }
    } else {
        $src = Join-Path $Overlay ($item.src -replace '/', '\')
        if (-not (Test-Path $src)) { throw "找不到资源 $($item.src)" }
        $dir = Split-Path -Parent $dst
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Force
    }
}
if (-not $Revert) { Say "  [完成] 已复制 $($manifest.assets.Count) 个独立资源（源码树零改动）" }

# ---------- 3. 上游源码补丁（顺序应用 / 逆序撤销） ----------
$patchRelPaths = @($manifest.patches | ForEach-Object { $_.file })
if ($Revert) { [array]::Reverse($patchRelPaths) }

foreach ($rel in $patchRelPaths) {
    $name = Split-Path -Leaf $rel
    if ($NoBackend -and $name -eq "backend-i18n.patch") { continue }
    $patchPath = Join-Path $Overlay ($rel -replace '/', '\')
    if (-not (Test-Path $patchPath)) { throw "找不到补丁: $patchPath" }

    if ($Revert) {
        $code = Invoke-GitQuiet @("-C", $Repo, "apply", "-R", $patchPath)
        if ($code -eq 0) { Say "  [撤销] 已反向应用 $name" }
        else { Warn "  [跳过] $name 当前未应用" }
        continue
    }

    # git apply -R --check 成功 => 该补丁已经应用过
    $code = Invoke-GitQuiet @("-C", $Repo, "apply", "-R", "--check", $patchPath)
    if ($code -eq 0) { Say "  [跳过] $name 已应用"; continue }

    # 普通 apply：靠上下文匹配（允许行号偏移），对上游无关区域的改动更宽容。
    # 不用 --3way：HTML 注入让工作区与 index 不一致，3way 会误报 "does not match index"。
    $code = Invoke-GitQuiet @("-C", $Repo, "apply", $patchPath)
    if ($code -ne 0) {
        throw "补丁 $name 套用失败。`n" +
              "这通常意味着上游改动了它的上下文。请运行 windows\check-upstream.ps1 查看影响报告，`n" +
              "报告会指出具体是哪一个补丁、上游改了哪几行；只需重新生成这一个补丁，其余不用动。"
    }
    Say "  [完成] 已应用 $name"
}

# ---------- 4. 摘要 ----------
Write-Host ""
Say "=== 当前仓库状态 ==="
& git -C $Repo status --short
Write-Host ""
if ($Revert) {
    Say "撤销完成。仓库现在应能直接 git pull。"
} else {
    Say "汉化注入完成。可运行 -VerifyOnly 做只读体检；重复运行本脚本不会产生重复代码。"
}
