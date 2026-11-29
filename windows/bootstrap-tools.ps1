<#
.SYNOPSIS
  Detect and auto-install every tool required to build and package the Windows
  Ladybird zh build. Missing tools are downloaded from their OFFICIAL sites and
  installed silently; already-installed tools are left untouched.

.DESCRIPTION
  No drive letter or fixed install path is assumed. Existing installs are found
  via PATH, the registry, and vswhere. Downloads go to the temp directory and
  installers use each vendor's official quiet/unattended switches. Re-running is
  safe: present tools are detected and skipped.

  Tools handled:
    - Visual Studio 2022 Build Tools / Community with the C++ desktop workload
      and a Windows 10/11 SDK (vswhere + VS Bootstrapper)
    - LLVM (clang-cl.exe, llvm-rc.exe)
    - CMake, Ninja, Git, Python 3
    - WiX Toolset 3.14 (candle.exe / light.exe / heat.exe) - packaging only
    - NSIS 3 (makensis.exe) - packaging only

.PARAMETER CheckOnly
  Only report what is present/missing, do not download or install anything.

.PARAMETER SkipPackagingTools
  Do not check or install WiX / NSIS (useful when only building, not packaging).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\windows\bootstrap-tools.ps1 -CheckOnly
  powershell -ExecutionPolicy Bypass -File .\windows\bootstrap-tools.ps1
#>
[CmdletBinding()]
param(
    [switch]$CheckOnly,
    [switch]$SkipPackagingTools
)

$ErrorActionPreference = "Stop"

function Say($m) { Write-Host "[bootstrap] $m" -ForegroundColor Cyan }
function Warn($m) { Write-Host "[bootstrap] $m" -ForegroundColor Yellow }
function Ok($m)   { Write-Host "[bootstrap] $m" -ForegroundColor Green }
function Die($m)  { Write-Host "[bootstrap][ERROR] $m" -ForegroundColor Red; throw $m }

# --- helpers ----------------------------------------------------------------

# Are we running elevated? Needed for machine-wide installs.
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-CommandPath($name) {
    $c = Get-Command $name -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}

function Test-AnyPath($path) { return (Test-Path $path) }

# Download a URL to a temp file, showing progress. Returns the local path.
function Download-File([string]$url, [string]$fileName) {
    $dst = Join-Path $env:TEMP $fileName
    if (Test-Path $dst) { Remove-Item $dst -Force }
    Say "Downloading $url"
    $progressPref = $ProgressPreference
    $ProgressPreference = "SilentlyContinue"  # much faster for big installers
    try {
        Invoke-WebRequest -Uri $url -OutFile $dst -UseBasicParsing -TimeoutSec 900
    } finally {
        $ProgressPreference = $progressPref
    }
    if (-not (Test-Path $dst)) { Die "Download failed: $url" }
    Ok "Downloaded -> $dst"
    return $dst
}

# Refresh PATH in the current session from machine + user registry, so tools
# installed earlier in this run become visible to subsequent checks.
function Refresh-Path {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machine;$user"
}

# Run an installer exe with the given argument list and wait for it.
function Run-Installer([string]$exe, [string[]]$args) {
    Say "Running installer: $([IO.Path]::GetFileName($exe)) $($args -join ' ')"
    $p = Start-Process -FilePath $exe -ArgumentList $args -Wait -PassThru
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) {
        Die "Installer $exe returned exit code $($p.ExitCode)"
    }
    Refresh-Path
}

# --- state ------------------------------------------------------------------
$missing = @()

function Report([string]$name, [bool]$found, [string]$detail) {
    if ($found) { Ok "OK   $name  $detail" }
    else { Warn "MISS $name  $detail"; $script:missing += $name }
}

Say "Checking build & packaging tools (CheckOnly=$CheckOnly)"

# --- 1. Python ---------------------------------------------------------------
$py = Get-CommandPath python
if (-not $py) { $py = Get-CommandPath python3 }
if ($py) {
    $ver = & $py --version 2>&1
    Report "Python" $true $ver
} else {
    Report "Python" $false "not on PATH"
    if (-not $CheckOnly) {
        $url = "https://www.python.org/ftp/python/3.12.9/python-3.12.9-amd64.exe"
        $ins = Download-File $url "python-3.12.9-amd64.exe"
        Run-Installer $ins @("/quiet", "InstallAllUsers=1", "PrependPath=1", "Include_test=0")
    }
}

# --- 2. Git ------------------------------------------------------------------
$git = Get-CommandPath git
if ($git) { Report "Git" $true $git }
else {
    Report "Git" $false "not on PATH"
    if (-not $CheckOnly) {
        $url = "https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.1/Git-2.56.1-64-bit.exe"
        $ins = Download-File $url "Git-2.56.1-64-bit.exe"
        Run-Installer $ins @("/VERYSILENT", "/NORESTART", "/SP-", "/NOCANCEL", "/CLOSEAPPLICATIONS")
    }
}

# --- 3. Visual Studio 2022 + C++ workload + Windows SDK ----------------------
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
$vsInstall = $null
if (Test-Path $vswhere) {
    $vsInstall = & $vswhere -latest -products * `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
        -property installationPath
}
if ($vsInstall) { Report "Visual Studio 2022 (C++ workload)" $true $vsInstall }
else {
    Report "Visual Studio 2022 (C++ workload)" $false "no VS with VC tools found"
    if (-not $CheckOnly) {
        if (-not (Test-Admin)) { Warn "VS install needs elevation; trying anyway (UAC may prompt)" }
        $url = "https://aka.ms/vs/17/release/vs_BuildTools.exe"
        $ins = Download-File $url "vs_BuildTools.exe"
        # Quiet, unattended, with the C++ desktop workload and a current Windows SDK.
        Run-Installer $ins @(
            "--quiet", "--wait", "--norestart", "--nocache",
            "--add", "Microsoft.VisualStudio.Workload.VCTools",
            "--add", "Microsoft.VisualStudio.Component.Windows11SDK.22621",
            "--includeRecommended"
        )
    }
}

# --- 4. LLVM (clang-cl, llvm-rc) --------------------------------------------
$clangCl = Get-CommandPath clang-cl
$llvmRc = Get-CommandPath llvm-rc
if ($clangCl -and $llvmRc) { Report "LLVM (clang-cl, llvm-rc)" $true $clangCl }
else {
    Report "LLVM (clang-cl, llvm-rc)" $false "clang-cl/llvm-rc not on PATH"
    if (-not $CheckOnly) {
        $url = "https://github.com/llvm/llvm-project/releases/download/llvmorg-20.1.8/LLVM-20.1.8-win64.exe"
        $ins = Download-File $url "LLVM-20.1.8-win64.exe"
        Run-Installer $ins @("/S", "/D=$env:ProgramFiles\LLVM")
    }
}

# --- 5. CMake ----------------------------------------------------------------
$cmake = Get-CommandPath cmake
if ($cmake) { Report "CMake" $true $cmake }
else {
    Report "CMake" $false "not on PATH"
    if (-not $CheckOnly) {
        $url = "https://github.com/Kitware/CMake/releases/download/v4.5.1/cmake-4.5.1-windows-x86_64.msi"
        $ins = Download-File $url "cmake-4.5.1-windows-x86_64.msi"
        Say "Installing CMake via msiexec..."
        $p = Start-Process -FilePath "msiexec.exe" `
            -ArgumentList @("/i", $ins, "/qn", "/norestart", "ADD_CMAKE_TO_PATH=System") `
            -Wait -PassThru
        if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) { Die "CMake install failed (exit $($p.ExitCode))" }
        Refresh-Path
    }
}

# --- 6. Ninja ----------------------------------------------------------------
$ninja = Get-CommandPath ninja
if ($ninja) { Report "Ninja" $true $ninja }
else {
    Report "Ninja" $false "not on PATH"
    if (-not $CheckOnly) {
        $url = "https://github.com/ninja-build/ninja/releases/download/v1.13.2/ninja-win.zip"
        $zip = Download-File $url "ninja-win.zip"
        $dst = Join-Path $env:LOCALAPPDATA "LadybirdTools\Ninja"
        New-Item -ItemType Directory -Force -Path $dst | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $dst)
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        if ($userPath -notlike "*$dst*") {
            [Environment]::SetEnvironmentVariable("Path", "$userPath;$dst", "User")
        }
        Refresh-Path
        Ok "Ninja installed to $dst"
    }
}

# --- 7. WiX Toolset 3.14 (packaging only) ------------------------------------
if (-not $SkipPackagingTools) {
    $wixCandle = Get-CommandPath candle
    $wixDirs = @(
        "${env:ProgramFiles(x86)}\WiX Toolset v3.14\bin",
        "$env:ProgramFiles\WiX Toolset v3.14\bin"
    )
    $wixBin = $wixDirs | Where-Object { Test-Path (Join-Path $_ "candle.exe") } | Select-Object -First 1
    if ($wixCandle -or $wixBin) {
        $wixShow = if ($wixBin) { $wixBin } else { $wixCandle }
        Report "WiX Toolset 3.14" $true $wixShow
    }
    else {
        Report "WiX Toolset 3.14" $false "candle.exe not found"
        if (-not $CheckOnly) {
            # Official WiX v3 bootstrapper; installs WiX Toolset v3.14 to Program Files (x86).
            $url = "https://github.com/wixtoolset/wix3/releases/download/wix3141rtm/wix314.exe"
            $ins = Download-File $url "wix314.exe"
            Run-Installer $ins @("/quiet", "/norestart")
        }
    }
}

# --- 8. NSIS 3 (packaging only) ----------------------------------------------
if (-not $SkipPackagingTools) {
    $makensis = Get-CommandPath makensis
    $nsisDirs = @(
        "${env:ProgramFiles(x86)}\NSIS\makensis.exe",
        "$env:ProgramFiles\NSIS\makensis.exe"
    )
    $nsisExe = $nsisDirs | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($makensis -or $nsisExe) {
        $nsisShow = if ($nsisExe) { $nsisExe } else { $makensis }
        Report "NSIS 3" $true $nsisShow
    }
    else {
        Report "NSIS 3" $false "makensis.exe not found"
        if (-not $CheckOnly) {
            $url = "https://sourceforge.net/projects/nsis/files/NSIS%203/3.11/nsis-3.11-setup.exe/download"
            $ins = Download-File $url "nsis-3.11-setup.exe"
            Run-Installer $ins @("/S")
        }
    }
}

# --- summary -----------------------------------------------------------------
Write-Host ""
if ($CheckOnly) {
    if ($missing.Count -eq 0) { Ok "All tools present." }
    else { Warn "Missing: $($missing -join ', ')" }
} else {
    Say "Refreshing PATH; re-run with -CheckOnly to confirm all tools are visible."
    Say "Some installers (VS) may finish in the background; wait for them before building."
}
