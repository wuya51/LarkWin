# Package a Ladybird Windows build into compact MSI + EXE installers.
# Both installers support a custom install path and ship RUNTIME FILES ONLY
# (no PDB debug symbols, no static libs, no build tools) to keep size small.
#
# Usage (all paths are auto-detected from this script's location):
#   powershell -ExecutionPolicy Bypass -File .\installer\package.ps1 -Version 1.0.2
#   # optional overrides: -BuildDir <repo>\Build\release\bin -VcpkgBin <...> -VcpkgQtPlugins <...>
param(
    [string]$Version = "1.0.2",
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

# 0. Keep the shortcut/wizard icon identical to the one embedded into the exe.
$rootAssets = Join-Path (Split-Path -Parent $InstallerRoot) "assets"
$sourceIcon = Join-Path $rootAssets "ladybird.ico"
$installerIcon = Join-Path $InstallerRoot "assets\ladybird.ico"
if (Test-Path $sourceIcon) {
    Copy-Item -LiteralPath $sourceIcon -Destination $installerIcon -Force
}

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
# Move the previous payload aside instead of bulk-deleting it: some hosts guard
# Remove-Item -Recurse on large directories. The stale copy is git-ignored and
# can be deleted manually; the fresh payload always has the canonical path.
if (Test-Path $payload) {
    $stale = Join-Path $InstallerRoot ("payload-stale-" + [DateTime]::Now.ToString("yyyyMMdd-HHmmss") + "-" + [guid]::NewGuid().ToString("N").Substring(0, 6))
    Move-Item -LiteralPath $payload -Destination $stale
}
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

# 2c-2. VC++ 2015-2022 Redistributable runtime (x64).
#       Every Ladybird exe/DLL links against VCRUNTIME140/MSVCP140.  A clean
#       Windows install does NOT have these, so without them the browser fails
#       to start with "entry point not found".  Ship the ~1.6 MB of CRT DLLs
#       inside bin\ so the installers are self-contained (no separate VC redist
#       download required).  Source them from the Visual Studio redist folder;
#       fall back to System32 when only the runtime is installed.
$VcRuntimeDlls = @('vcruntime140.dll','vcruntime140_1.dll','msvcp140.dll',
                   'msvcp140_1.dll','msvcp140_2.dll','concrt140.dll')
$vcRuntimeSource = $null
$vsVersions = @('2022','2019')
foreach ($vsVer in $vsVersions) {
    foreach ($pf in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if ([string]::IsNullOrWhiteSpace($pf)) { continue }
        $redistRoot = Join-Path $pf "Microsoft Visual Studio\$vsVer\VC\Redist\MSVC"
        if (-not (Test-Path $redistRoot)) { continue }
        $candidate = Get-ChildItem $redistRoot -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            ForEach-Object { Join-Path $_.FullName "x64\Microsoft.VC143.CRT" } |
            Where-Object { Test-Path (Join-Path $_ 'vcruntime140.dll') } |
            Select-Object -First 1
        if ($candidate) { $vcRuntimeSource = $candidate; break }
    }
    if ($vcRuntimeSource) { break }
}
if (-not $vcRuntimeSource) {
    $sys32 = Join-Path $env:SystemRoot 'System32'
    if (Test-Path (Join-Path $sys32 'vcruntime140.dll')) { $vcRuntimeSource = $sys32 }
}
if (-not $vcRuntimeSource) { Die "VC++ runtime DLLs not found (VS Redist or System32)" }

# Ship them in a separate payload\vcruntime\ folder so they can be registered
# as an OPTIONAL component (checkbox in the MSI/NSIS wizard).  The WiX/NSIS
# sources install them into bin\ next to Ladybird.exe.
$vcRuntimeDir = Join-Path $payload "vcruntime"
New-Item -ItemType Directory -Force -Path $vcRuntimeDir | Out-Null
$vcCopied = 0
foreach ($dll in $VcRuntimeDlls) {
    $srcDll = Join-Path $vcRuntimeSource $dll
    if (-not (Test-Path $srcDll)) { Die "VC++ runtime DLL missing: $srcDll" }
    Copy-Item -LiteralPath $srcDll -Destination (Join-Path $vcRuntimeDir $dll) -Force
    $vcCopied++
}
Say "VC++ runtime DLLs: $vcCopied staged in payload\vcruntime from $vcRuntimeSource"

# 2d. Patch PE subsystem Console(3) -> GUI(2) so double-clicking the shortcut
#     does not pop up a black console window with stderr log noise.
$fixSubsystem = Join-Path $PSScriptRoot "..\windows\fix-subsystem.ps1"
if (Test-Path $fixSubsystem) {
    & $fixSubsystem -BinDir (Join-Path $payload "bin")
} else {
    Say "fix-subsystem.ps1 not found; packaged exe may show a console window"
}

# 2e. Embed the app icon and VERSIONINFO (author / localizer / version) into
#     every shipped exe. Windows Explorer and "Properties -> Details" are blank
#     otherwise. Implemented with the Win32 UpdateResource API in a standalone
#     Python script so cloning the repo reproduces this without SDK tools.
$addResources = Join-Path $PSScriptRoot "..\windows\add-pe-resources.py"
$appIcon = Join-Path $PSScriptRoot "..\assets\ladybird.ico"
$pythonExe = Get-Command python -ErrorAction SilentlyContinue
if (-not $pythonExe) { $pythonExe = Get-Command py -ErrorAction SilentlyContinue }
if ((Test-Path $addResources) -and (Test-Path $appIcon) -and $pythonExe) {
    & $pythonExe.Source $addResources `
        --bin (Join-Path $payload "bin") `
        --icon $appIcon `
        --version $Version `
        --zh-author "wuya51" `
        --url "https://github.com/wuya51/LarkWin"
    if ($LASTEXITCODE -ne 0) { Die "add-pe-resources failed" }
    # UpdateResource rewrites the PE header; re-assert the GUI subsystem.
    if (Test-Path $fixSubsystem) { & $fixSubsystem -BinDir (Join-Path $payload "bin") }
} else {
    Say "WARNING: icon/version resources not injected (python, ico or script missing)"
}

# 2f. Default first-run UI language. The NSIS wizard overwrites this file
#     with the language the user picked; the MSI ships it as-is (en).
#     The browser only consults it while its own uiLanguage is still "auto".
Set-Content -LiteralPath (Join-Path $payload "bin\ui-language.conf") -Value "en" -Encoding ASCII

# 2g. Window-fit helper for the MSI. NSIS runs the same script from ..\src;
#     the MSI carries it in bin\ and invokes it via a CustomAction so both
#     installers clamp the first window to the target screen.
$windowScript = Join-Path $PSScriptRoot "src\set-window-size.ps1"
if (Test-Path $windowScript) {
    Copy-Item -LiteralPath $windowScript -Destination (Join-Path $payload "bin\set-window-size.ps1") -Force
} else {
    Say "WARNING: set-window-size.ps1 missing; MSI will not clamp the first window"
}

$payloadMB = [math]::Round((Get-ChildItem $payload -Recurse -File | Measure-Object Length -Sum).Sum / 1MB, 1)
Say "Runtime-only payload ready: $payloadMB MB"

# 3. Harvest payload for WiX.  VC++ runtime lives in a separate folder so it
#    can be a SELECTABLE feature (checkbox) in the MSI wizard; harvest the main
#    payload first, then strip the vcruntime Directory out of that component
#    group and harvest it separately as VcRuntimeComponents targeting bin\.
$payloadComponents = Join-Path $src 'payload-components.wxs'
& "$wix\heat.exe" dir $payload @('-ag','-scom','-sreg','-sfrag','-srd','-cg','PayloadComponents','-dr','INSTALLFOLDER','-out',$payloadComponents) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "heat failed" }

# 3b. Remove vcruntime from the main harvest (it becomes its own Feature).
[xml]$doc = Get-Content -LiteralPath $payloadComponents -Encoding UTF8
$ns = New-Object System.Xml.XmlNamespaceManager($doc.NameTable)
$ns.AddNamespace('w', 'http://schemas.microsoft.com/wix/2006/wi')
$vcrDirectory = $doc.SelectSingleNode("//w:Directory[@Name='vcruntime']", $ns)
if ($vcrDirectory) {
    $vcrCompIds = @($vcrDirectory.SelectNodes('w:Component', $ns) | ForEach-Object { $_.Id })
    $mainGroup = $doc.SelectSingleNode("//w:ComponentGroup[@Id='PayloadComponents']", $ns)
    foreach ($cid in $vcrCompIds) {
        $ref = $mainGroup.SelectSingleNode("w:ComponentRef[@Id='$cid']", $ns)
        if ($ref) { [void]$mainGroup.RemoveChild($ref) }
    }
    [void]$vcrDirectory.ParentNode.RemoveChild($vcrDirectory)
    $doc.Save($payloadComponents)
    Say "WiX: vcruntime split into optional feature ($($vcrCompIds.Count) components)"
}

# 3c. Build the VC-runtime component group by hand.  The DLLs physically live
#     in payload\vcruntime (so light's -b payload finds them via SourceDir),
#     but must install into the SAME bin\ directory as Ladybird.exe.  Reuse the
#     bin Directory Id that heat generated in the main harvest.
$binDirId = $null
$binDirNode = $doc.SelectSingleNode("//w:Directory[@Name='bin']", $ns)
if ($binDirNode) { $binDirId = $binDirNode.GetAttribute('Id') }
if (-not $binDirId) { Die "Could not locate heat's bin Directory Id" }

$compLines = @()
$refLines = @()
$counter = 0
foreach ($dll in $VcRuntimeDlls) {
    $counter++
    $cid = "cmpVcRuntime{0}" -f $counter
    $fid = "filVcRuntime{0}" -f $counter
    $compLines += "      <Component Id=`"$cid`" Guid=`"*`"><File Id=`"$fid`" KeyPath=`"yes`" Source=`"SourceDir\vcruntime\$dll`" /></Component>"
    $refLines += "      <ComponentRef Id=`"$cid`" />"
}
$vcrXml = @"
<?xml version="1.0" encoding="utf-8"?>
<Wix xmlns="http://schemas.microsoft.com/wix/2006/wi">
  <Fragment>
    <DirectoryRef Id="$binDirId">
$($compLines -join "`n")
    </DirectoryRef>
  </Fragment>
  <Fragment>
    <ComponentGroup Id="VcRuntimeComponents">
$($refLines -join "`n")
    </ComponentGroup>
  </Fragment>
</Wix>
"@
$vcrComponents = Join-Path $src 'vcruntime-components.wxs'
Set-Content -LiteralPath $vcrComponents -Value $vcrXml -Encoding UTF8
Say "WiX components harvested (+ optional VC runtime feature -> bin\)"

# 4. Build MSI
& "$wix\candle.exe" @("-dAPP_VERSION=$Version","-out","$src\",(Join-Path $src 'ladybird.wxs'),(Join-Path $src 'FinishDlg.wxs'),(Join-Path $src 'payload-components.wxs'),(Join-Path $src 'vcruntime-components.wxs')) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "candle failed" }
# WiX ICE validation requires the Windows Installer service, which is unavailable
# in sandboxed/CI environments (LGHT0217). Suppress all ICE actions; the MSI itself
# is still produced correctly. Without this, light.exe fails and leaves a stale MSI.
$iceArgs = @(); for ($i = 1; $i -le 105; $i++) { $iceArgs += ("-sice:ICE{0:D2}" -f $i) }
# English is the default wizard language. WixUI ships its en-US strings
# inside WixUIExtension; our own wxl supplies the product/feature strings.
$locArgs = @('-cultures:en-US', '-loc', (Join-Path $src 'en-US.wxl'))
$msiPath = Join-Path $out "Ladybird-$Version-x64.msi"
# Remove the previous MSI first (a single file, no bulk-delete guard) so a failed
# link cannot silently leave a stale package that looks like a successful build.
if (Test-Path $msiPath) { Remove-Item -LiteralPath $msiPath -Force }
$lightLog = Join-Path $out "light.log"
& "$wix\light.exe" @('-b',$payload) $iceArgs $locArgs @('-out',$msiPath,(Join-Path $src 'ladybird.wixobj'),(Join-Path $src 'payload-components.wixobj'),(Join-Path $src 'vcruntime-components.wixobj'),'-ext','WixUIExtension') 2>&1 | Tee-Object -FilePath $lightLog | Out-Null
# light may still exit non-zero after an unavailable ICE, but the MSI written is
# still valid; the file-existence check below is the real success criterion.
if (-not (Test-Path $msiPath)) { Die "light failed: no MSI produced (see $lightLog)" }
$msiMB = [math]::Round((Get-Item $msiPath).Length / 1MB, 1)
if ($msiMB -lt 10) { Die "light produced a suspiciously small MSI ($msiMB MB)" }
Say "MSI built: $msiMB MB"

# 5. Build NSIS EXE
& $makensis @("/DAPP_VERSION=$Version",(Join-Path $src 'ladybird.nsi')) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "makensis failed" }
Say "EXE built"

Say "=== Done ==="
Get-ChildItem $out | Where-Object { $_.Extension -in '.msi','.exe' } | Select-Object Name, @{N='SizeMB';E={[math]::Round($_.Length/1MB,2)}}
