<#
.SYNOPSIS
    上游 Ladybird 更新后的「影响体检」一键入口。

.DESCRIPTION
    官方 Ladybird 天天更新，本汉化仓库按月度跟进。本脚本回答一个问题：
    「这次上游更新，我的汉化代码到底要改哪几处？」

    默认跑 check：对比 overlay-manifest.json 里的基线 commit 与上游目标版本，
    逐补丁判断上下文还能不能套用、逐锚点判断还在不在，输出分级报告：
      SAFE       上游没碰到任何触点  -> 汉化零改动，sync 一行即可
      COMPATIBLE 碰到了但仍兼容      -> 汉化零改动，sync 一行即可
      REVIEW     少数几项要跟进      -> 只改报告点名的那一个补丁 / 那一条规则

    其它动作：
      -Action verify       只读体检当前工作树（补丁/锚点/资源是否健康）
      -Action touchpoints  列出汉化层全部触点
      -Action sync         体检通过后把基线推进到新上游 commit
      -Action regen        只重新生成某一个补丁（配合 -Patch 参数）

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1
    powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1 -Fetch -ShowDiff
    powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1 -Action verify
    powershell -ExecutionPolicy Bypass -File .\windows\check-upstream.ps1 -Action sync
#>
[CmdletBinding()]
param(
    [ValidateSet("check", "verify", "touchpoints", "sync", "regen")]
    [string]$Action = "check",
    [string]$Repo = "",
    [string]$Target = "",
    [string]$Base = "",
    [string]$Patch = "",
    [switch]$Fetch,
    [switch]$ShowDiff,
    [switch]$Force,
    [switch]$Yes
)

$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Overlay = Split-Path -Parent $Here

$pyCmd = Get-Command python -ErrorAction SilentlyContinue
if (-not $pyCmd) { $pyCmd = Get-Command python3 -ErrorAction SilentlyContinue }
if (-not $pyCmd) { throw "找不到 python，请先安装 Python 3（bootstrap-tools.ps1 会自动装）" }
$py = $pyCmd.Source

$tool = Join-Path $Here "overlay.py"
if (-not (Test-Path $tool)) { throw "找不到 $tool" }

$argv = @($tool, $Action)
if ($Repo)    { $argv += @("--repo", $Repo) }
if ($Target)  { $argv += @("--target", $Target) }
if ($Base)    { $argv += @("--base", $Base) }
if ($Fetch)    { $argv += "--fetch" }
if ($ShowDiff) { $argv += "--show-diff" }
if ($Force)    { $argv += "--force" }
if ($Yes)      { $argv += "-y" }
if ($Action -eq "regen") {
    if (-not $Patch) { throw "-Action regen 需要 -Patch <补丁文件名>" }
    $argv += $Patch
}

$repoLabel = "..\repo (默认)"
if ($Repo) { $repoLabel = $Repo }
Write-Host "[upstream] action=$Action repo=$repoLabel" -ForegroundColor Cyan
& $py @argv
$code = $LASTEXITCODE
Write-Host ""
switch ($Action) {
    "check" {
        if ($code -eq 0) {
            Write-Host "[结论] 本次无需改动汉化层（改动面已收敛到最小），可用 -Action sync 推进基线。" -ForegroundColor Green
        } else {
            Write-Host "[结论] 上游改动较大时难免要跟进，报告已把改动面收敛到少数几处，逐项处理即可，其余不用动。" -ForegroundColor Yellow
        }
    }
    "verify" {
        if ($code -eq 0) { Write-Host "[结论] 体检通过。" -ForegroundColor Green }
        else { Write-Host "[结论] 体检未通过，详见上方 FAIL 项。" -ForegroundColor Red }
    }
}
exit $code
