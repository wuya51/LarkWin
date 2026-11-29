# Package a Ladybird Windows build into compact MSI + EXE installers.
# Both installers support a custom install path and ship RUNTIME FILES ONLY
# (no PDB debug symbols, no static libs, no build tools) to keep size small.
#
# Usage (all paths are auto-detected from this script's location):
#   powershell -ExecutionPolicy Bypass -File .\installer\package.ps1 -Version 1.0.0
#   # optional overrides: -BuildDir <repo>\Build\release\bin -VcpkgBin <...> -VcpkgQtPlugins <...>
param(
    [string]$Version = "1.0.0",
    [string]$BuildDir = (Join-Path $PSScriptRoot "..\..\repo\Build\release\bin"),
    [string]$VcpkgBin = "",
    [string]$VcpkgQtPlugins = "",
    [string]$InstallerRoot = $PSScriptRoot
)

$ErrorActionPreference = "Stop"

# Normalize BuildDir before deriving anything from it. The default below uses
# "..\.." segments, and computing Substring offsets against an unnormalized
# path (that still contains "..") fails because Get-ChildItem returns canonical
# FullName values. Resolving here keeps every derived path canonical.
if (Test-Path $BuildDir) {
    $BuildDir = (Resolve-Path -LiteralPath $BuildDir).ProviderPath
}
# BuildDir looks like <repo>\Build\release\bin.
$repoRoot = Split-Path (Split-Path (Split-Path $BuildDir -Parent) -Parent) -Parent
if ([string]::IsNullOrWhiteSpace($VcpkgBin)) {
    $VcpkgBin = Join-Path $repoRoot "Build\release\vcpkg_installed\x64-windows\bin"
}
if ([string]::IsNullOrWhiteSpace($VcpkgQtPlugins)) {
    $VcpkgQtPlugins = Join-Path $repoRoot "Build\release\vcpkg_installed\x64-windows\Qt6\plugins"
}
$VcpkgBin = [System.IO.Path]::GetFullPath($VcpkgBin)
$VcpkgQtPlugins = [System.IO.Path]::GetFullPath($VcpkgQtPlugins)
$wix = "C:\Program Files (x86)\WiX Toolset v3.14\bin"
$makensis = "C:\Program Files (x86)\NSIS\makensis.exe"

# Extensions that are never needed at runtime. Excluding these is what keeps
# the installer small: a full build dir can be >1 GB, the runtime is ~100 MB.
$ExcludeExt = @('.pdb', '.lib', '.exp', '.ilk', '.idb', '.obj', '.o',
                '.pch', '.tlog', '.cmake', '.mak', '.ninja', '.a')
$ExcludeNames = @('CMakeCache.txt', 'cmake_install.cmake', 'install_manifest.txt')

function Say($m) { Write-Host $m -ForegroundColor Cyan }
function Die($m) { Write-Host $m -ForegroundColor Red; throw $m }
function Test-RuntimeFile($f) {
    if ($ExcludeExt -contains $f.Extension.ToLowerInvariant()) { return $false }
    if ($ExcludeNames -contains $f.Name) { return $false }
    return $true
}

$payload = Join-Path $InstallerRoot "payload"
$src = Join-Path $InstallerRoot "src"
$out = Join-Path $InstallerRoot "out"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# 1. Locate Ladybird.exe and its resource tree.
# Ladybird finds resources at <exe-parent>/share/Lagom (see WebView/Utilities.cpp:find_prefix),
# so the installed layout must keep bin/ and share/Lagom/ as siblings under INSTALLFOLDER.
$exe = Get-ChildItem $BuildDir -Filter "Ladybird.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $exe) { Die "Ladybird.exe not found under $BuildDir" }
$payloadDir = Split-Path -Parent $exe.FullName
$resourceRoot = Join-Path (Split-Path -Parent $payloadDir) "share\Lagom"
Say "Payload source: $payloadDir"
Say "Resource root: $resourceRoot"

# 1b. Preflight: make sure this is the zh-overlay build, not a clean upstream build.
$settingsHtml = Join-Path $resourceRoot "ladybird\about-pages\settings.html"
if (-not (Test-Path $settingsHtml) -or
    -not ((Get-Content -LiteralPath $settingsHtml -Raw -Encoding UTF8) -match "LADYBIRD_ZH_I18N_BEGIN")) {
    Die "No settings.html with zh-overlay marker found under $resourceRoot"
}
$i18n = Join-Path $resourceRoot "ladybird\about-pages\settings\i18n.js"
if (-not (Test-Path $i18n)) { Die "i18n.js missing from resources; CMake resources patch was not applied" }
Say "zh-overlay verified: $settingsHtml"

# 2. Build a RUNTIME-ONLY payload (copy file by file so debug/link artifacts are dropped).
if (Test-Path $payload) { Remove-Item $payload -Recurse -Force }
New-Item -ItemType Directory -Force -Path $payload | Out-Null

# 2a. Everything under the exe's own directory goes into payload\bin\.
Get-ChildItem $payloadDir -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { Test-RuntimeFile $_ } |
    ForEach-Object {
        $rel = $_.FullName.Substring($payloadDir.Length).TrimStart('\', '/')
        $dst = Join-Path (Join-Path $payload "bin") $rel
        $dstDir = Split-Path -Parent $dst
        if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
        Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
    }

# 2a-2. Runtime resources (about-pages with zh overlay, fonts, icons, themes ...) go
#       into payload\share\Lagom\, next to bin\ so find_prefix() resolves correctly.
if (Test-Path $resourceRoot) {
    Get-ChildItem $resourceRoot -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { Test-RuntimeFile $_ } |
        ForEach-Object {
            $rel = $_.FullName.Substring($resourceRoot.Length).TrimStart('\', '/')
            $dst = Join-Path (Join-Path $payload "share\Lagom") $rel
            $dstDir = Split-Path -Parent $dst
            if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
            Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
        }
}

# 2b. Fill in any vcpkg runtime DLLs not already next to the exe
#     (VCPKG_APPLOCAL_DEPS normally copies them; be defensive).
if (Test-Path $VcpkgBin) {
    Get-ChildItem $VcpkgBin -File -Filter "*.dll" -ErrorAction SilentlyContinue |
        ForEach-Object {
            $dst = Join-Path (Join-Path $payload "bin") $_.Name
            if (-not (Test-Path $dst)) { Copy-Item -LiteralPath $_.FullName -Destination $dst -Force }
        }
}

# 2c. Qt runtime plugins (platforms/qwindows.dll, imageformats, tls, styles ...).
#     Only the DLLs - never the 40+ MB of plugin PDBs.
if (Test-Path $VcpkgQtPlugins) {
    Get-ChildItem $VcpkgQtPlugins -Recurse -File -Filter "*.dll" -ErrorAction SilentlyContinue |
        ForEach-Object {
            $rel = $_.FullName.Substring($VcpkgQtPlugins.Length).TrimStart('\', '/')
            $dst = Join-Path $payload (Join-Path "plugins" $rel)
            $dstDir = Split-Path -Parent $dst
            if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
            if (-not (Test-Path $dst)) { Copy-Item -LiteralPath $_.FullName -Destination $dst -Force }
        }
}

# 2d. Patch PE subsystem Console(3) -> GUI(2) so double-clicking the shortcut
#     does not pop up a black console window with stderr log noise.
$fixSubsystem = Join-Path $PSScriptRoot "..\windows\fix-subsystem.ps1"
if (Test-Path $fixSubsystem) {
    & $fixSubsystem -BinDir (Join-Path $payload "bin")
} else {
    Say "fix-subsystem.ps1 not found; packaged exe may show a console window"
}

$payloadMB = [math]::Round((Get-ChildItem $payload -Recurse -File | Measure-Object Length -Sum).Sum / 1MB, 1)
Say "Runtime-only payload ready: $payloadMB MB"

# 3. Harvest payload for WiX
& "$wix\heat.exe" dir $payload @('-ag','-scom','-sreg','-sfrag','-srd','-cg','PayloadComponents','-dr','INSTALLFOLDER','-out',(Join-Path $src 'payload-components.wxs')) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "heat failed" }
Say "WiX components harvested"

# 4. Build MSI
& "$wix\candle.exe" @("-dAPP_VERSION=$Version","-out","$src\",(Join-Path $src 'ladybird.wxs'),(Join-Path $src 'payload-components.wxs')) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "candle failed" }
# WiX ICE validation requires the Windows Installer service, which is unavailable
# in sandboxed/CI environments (LGHT0217). Suppress all ICE actions; the MSI itself
# is still produced correctly. Without this, light.exe fails and leaves a stale MSI.
$iceArgs = @(); for ($i = 1; $i -le 105; $i++) { $iceArgs += ("-sice:ICE{0:D2}" -f $i) }
$msiPath = Join-Path $out "Ladybird-$Version-x64.msi"
& "$wix\light.exe" @('-b',$payload) $iceArgs @('-out',$msiPath,(Join-Path $src 'ladybird.wixobj'),(Join-Path $src 'payload-components.wixobj'),'-ext','WixUIExtension') | Out-Null
# light may still exit non-zero after an unavailable ICE, but the MSI is written.
if (-not (Test-Path $msiPath)) { Die "light failed: no MSI produced" }
$msiMB = [math]::Round((Get-Item $msiPath).Length / 1MB, 1)
if ($msiMB -lt 10) { Die "light produced a suspiciously small MSI ($msiMB MB)" }
Say "MSI built: $msiMB MB"

# 5. Build NSIS EXE
& $makensis @("/DAPP_VERSION=$Version",(Join-Path $src 'ladybird.nsi')) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "makensis failed" }
Say "EXE built"

Say "=== Done ==="
Get-ChildItem $out | Where-Object { $_.Extension -in '.msi','.exe' } | Select-Object Name, @{N='SizeMB';E={[math]::Round($_.Length/1MB,2)}}
