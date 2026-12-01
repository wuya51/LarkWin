<#
.SYNOPSIS
  One-stop native Windows build for Ladybird (zh overlay) + compact MSI/EXE.

.DESCRIPTION
  Applies the zh localization overlay, automatically detects Visual Studio /
  Windows SDK / LLVM, prepares the build tree (overlay ports + vcpkg toolchain
  fixes), builds Ladybird.exe, then packs a runtime-only MSI + EXE installer.

  This is theWindows-native route, which upstream marks experimental. If it
  fails on a dependency you can still use the official WSL2 route for the
  browser itself; the zh overlay and installer scripts work on both.

.PARAMETER RepoDir
  Path to a Ladybird source checkout (the upstream repo). Defaults to ..\..\repo
  relative to this script.

.PARAMETER Version
  Installer version string. Default 1.0.1.

.PARAMETER SkipBuild
  Skip compilation and only (re)package from an existing build output.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\build-windows.ps1 -RepoDir D:\ladybird-official
#>
param(
    [string]$RepoDir = "",
    [string]$Version = "1.0.1",
    [switch]$SkipBuild,
    [int]$Jobs = 8
)

$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $Here   # the wuya51-ladybird repo root

function Say($m) { Write-Host "[build] $m" -ForegroundColor Cyan }
function Warn($m) { Write-Host "[warn] $m" -ForegroundColor Yellow }
function Die($m) { Write-Host "[ERROR] $m" -ForegroundColor Red; throw $m }

# ------------------------------------------------------------------ bootstrap tools
# Detect required build/packaging tools and install anything missing from the
# vendors' official sites. Idempotent: present tools are detected and skipped.
Say "Bootstrapping toolchain (auto-detect and install missing tools)..."
$bootstrap = Join-Path $Here "bootstrap-tools.ps1"
if (Test-Path $bootstrap) {
    try {
        & $bootstrap
    } catch {
        Die "bootstrap-tools.ps1 failed: $_"
    }
} else {
    Warn "bootstrap-tools.ps1 not found; assuming tools are preinstalled"
}

# ------------------------------------------------------------------ locate repo
if (-not $RepoDir) { $RepoDir = (Resolve-Path (Join-Path $Here "..\..\repo")).Path }
$RepoDir = (Resolve-Path $RepoDir).Path
if (-not (Test-Path (Join-Path $RepoDir "Meta\ladybird.py"))) { Die "Not a Ladybird repo: $RepoDir" }
Say "Ladybird repo: $RepoDir"

# ------------------------------------------------------------------ apply zh overlay
# The localization source (assets/, snippets/, patches/, apply-zh.ps1) lives in
# this repo. It must be applied to the upstream Ladybird tree BEFORE building,
# otherwise the MSI/EXE would be an untranslated upstream build.
Say "Applying zh overlay (settings page + backend patches)..."
try {
    & (Join-Path $Root "apply-zh.ps1") -Repo $RepoDir
} catch {
    Die "apply-zh.ps1 failed: $_"
}

# ------------------------------------------------------------------ detect VS via vswhere
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { Die "vswhere.exe not found; install Visual Studio 2022 Build Tools or Community" }
$vsInstall = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsInstall) { Die "No Visual Studio with the C++ toolset was found" }
Say "Visual Studio: $vsInstall"

$vcvars = Join-Path $vsInstall "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) { Die "vcvars64.bat not found under $vsInstall" }

# ------------------------------------------------------------------ find Python
$py = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $py) { $py = "python3" }
Say "Python: $py"

# ------------------------------------------------------------------ prepare build tree (two passes)
function Invoke-Fixes {
    & $py (Join-Path $Here "apply_build_fixes.py") --ladybird $RepoDir
    if ($LASTEXITCODE -ne 0) { Die "apply_build_fixes.py failed" }
}

# Pass 1: merge overlay ports (works even before vcpkg exists).
Say "Preparing build tree - passing 1 (overlay ports)..."
Invoke-Fixes

# Bootstrap vcpkg if needed, so pass 2 can inject toolchain fixes into it.
$vcpkgDir = Join-Path $RepoDir "Build\vcpkg-release\scripts\buildsystems\vcpkg.cmake"
if (-not (Test-Path $vcpkgDir) -and -not $SkipBuild) {
    Say "Bootstrapping vcpkg (first run)..."
    $envSnapshot0 = @{}; Get-ChildItem Env: | ForEach-Object { $envSnapshot0[$_.Name] = $_.Value }
    $bsCmd = "`"$py`" `"$RepoDir\Meta\ladybird.py`" vcpkg --preset Release"
    $bsBat = Join-Path $env:TEMP "ladybird-vcpkg-$PID.bat"
    Set-Content -Path $bsBat -Value "@echo off`ncall `"$vcvars`"`ncd /d `"$RepoDir`"`n$bsCmd`nexit /b %ERRORLEVEL%" -Encoding ASCII
    & cmd.exe /c $bsBat
    $bsCode = $LASTEXITCODE
    Remove-Item $bsBat -Force -ErrorAction SilentlyContinue
    Get-ChildItem Env: | ForEach-Object { if (-not $envSnapshot0.ContainsKey($_.Name)) { Remove-Item "Env:$($_.Name)" -ErrorAction SilentlyContinue } }
    $envSnapshot0.GetEnumerator() | ForEach-Object { Set-Item "Env:$($_.Key)" $_.Value -ErrorAction SilentlyContinue }
    if ($bsCode -ne 0) { Die "vcpkg bootstrap failed (exit $bsCode)" }
}

# Pass 2: inject vcpkg toolchain fixes into the now-present vcpkg tree.
Say "Preparing build tree - passing 2 (vcpkg toolchain fixes)..."
Invoke-Fixes

# ------------------------------------------------------------------ build
if (-not $SkipBuild) {
    Say "Building Ladybird (jobs=$Jobs) ..."
    # Run inside a VS developer environment. Save/restore the environment so
    # the caller's shell is not polluted.
    $envSnapshot = @{}
    Get-ChildItem Env: | ForEach-Object { $envSnapshot[$_.Name] = $_.Value }

    $cmd = "`"$py`" `"$RepoDir\Meta\ladybird.py`" build --preset Release --jobs $Jobs ladybird"
    $batContent = "@echo off`ncall `"$vcvars`"`ncd /d `"$RepoDir`"`n$cmd`nexit /b %ERRORLEVEL%"
    $tmpBat = Join-Path $env:TEMP "ladybird-build-$PID.bat"
    Set-Content -Path $tmpBat -Value $batContent -Encoding ASCII
    & cmd.exe /c $tmpBat
    $code = $LASTEXITCODE
    Remove-Item $tmpBat -Force -ErrorAction SilentlyContinue

    # restore environment
    Get-ChildItem Env: | ForEach-Object { if (-not $envSnapshot.ContainsKey($_.Name)) { Remove-Item "Env:$($_.Name)" -ErrorAction SilentlyContinue } }
    $envSnapshot.GetEnumerator() | ForEach-Object { Set-Item "Env:$($_.Key)" $_.Value -ErrorAction SilentlyContinue }

    if ($code -ne 0) { Die "Ladybird build failed (exit $code). See $RepoDir\Build\release build logs." }
    Say "Build succeeded"
}

# ------------------------------------------------------------------ package
$buildBin = Join-Path $RepoDir "Build\release\bin"
if (-not (Test-Path $buildBin)) { Die "Build output not found: $buildBin" }
Say "Packaging compact installers from $buildBin ..."
$vcpkgRoot = Join-Path $RepoDir "Build\release\vcpkg_installed\x64-windows"
& (Join-Path $Root "installer\package.ps1") `
    -Version $Version `
    -BuildDir $buildBin `
    -VcpkgBin (Join-Path $vcpkgRoot "bin") `
    -VcpkgQtPlugins (Join-Path $vcpkgRoot "Qt6\plugins") `
    -InstallerRoot (Join-Path $Root "installer")
if ($LASTEXITCODE -ne 0) { Die "Packaging failed" }

Say "=== Done. Installers in $(Join-Path $Root 'installer\out') ==="
