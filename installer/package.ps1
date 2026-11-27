# Package Ladybird Windows build into MSI + EXE installers (both support custom install path)
# Usage:
#   powershell -ExecutionPolicy Bypass -File package.ps1 -Version 1.0.0 -BuildDir E:\ladybird\repo\Build\release\bin
param(
    [string]$Version = "1.0.0",
    [string]$BuildDir = "E:\ladybird\repo\Build\release\bin",
    [string]$InstallerRoot = "E:\ladybird\installer"
)

$ErrorActionPreference = "Stop"
$wix = "C:\Program Files (x86)\WiX Toolset v3.14\bin"
$makensis = "C:\Program Files (x86)\NSIS\makensis.exe"

function Say($m) { Write-Host $m -ForegroundColor Cyan }
function Die($m) { Write-Host $m -ForegroundColor Red; throw $m }

$payload = Join-Path $InstallerRoot "payload"
$src = Join-Path $InstallerRoot "src"
$out = Join-Path $InstallerRoot "out"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# 1. Locate Ladybird.exe
$exe = Get-ChildItem $BuildDir -Filter "Ladybird.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $exe) { Die "Ladybird.exe not found under $BuildDir" }
$payloadDir = Split-Path -Parent $exe.FullName
Say "Payload source: $payloadDir"

# 1b. Preflight: make sure this is the zh-overlay build, not a clean upstream build.
$zhMarkers = Get-ChildItem $payloadDir -Filter "settings.html" -Recurse -ErrorAction SilentlyContinue |
    Where-Object { (Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8) -match "LADYBIRD_ZH_I18N_BEGIN" }
if (-not $zhMarkers) { Die "No settings.html with zh-overlay marker found under $payloadDir" }
$i18n = Get-ChildItem $payloadDir -Filter "i18n.js" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $i18n) { Die "i18n.js missing from payload; CMake resources patch was not applied" }
Say "zh-overlay verified: $($zhMarkers[0].FullName)"

# 2. Copy build output into payload (exe + Qt/vcpkg DLLs + share resources)
if (Test-Path $payload) { Remove-Item $payload -Recurse -Force }
Copy-Item -Path $payloadDir -Destination $payload -Recurse -Force
Say "Payload copied"

# 3. Harvest payload for WiX
& "$wix\heat.exe" dir $payload @('-ag','-scom','-sreg','-sfrag','-srd','-cg','PayloadComponents','-dr','INSTALLFOLDER','-out',(Join-Path $src 'payload-components.wxs')) | Out-Null
Say "WiX components harvested"

# 4. Build MSI
& "$wix\candle.exe" @("-dAPP_VERSION=$Version","-out","$src\",(Join-Path $src 'ladybird.wxs'),(Join-Path $src 'payload-components.wxs')) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "candle failed" }
& "$wix\light.exe" @('-b',$payload,'-sice:ICE80','-out',(Join-Path $out "Ladybird-$Version-x64.msi"),(Join-Path $src 'ladybird.wixobj'),(Join-Path $src 'payload-components.wixobj'),'-ext','WixUIExtension') | Out-Null
if ($LASTEXITCODE -ne 0) { Die "light failed" }
Say "MSI built"

# 5. Build NSIS EXE
& $makensis @("/DAPP_VERSION=$Version",(Join-Path $src 'ladybird.nsi')) | Out-Null
if ($LASTEXITCODE -ne 0) { Die "makensis failed" }
Say "EXE built"

Say "=== Done ==="
Get-ChildItem $out | Where-Object { $_.Extension -in '.msi','.exe' } | Select-Object Name, @{N='SizeMB';E={[math]::Round($_.Length/1MB,2)}}
