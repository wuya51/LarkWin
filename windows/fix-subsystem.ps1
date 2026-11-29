<#
.SYNOPSIS
    Change Ladybird exe PE subsystem from Console(3) to GUI(2).

.DESCRIPTION
    Upstream links Ladybird exe as Console subsystem, so Windows pops up a black
    console window with stderr log noise when launched from a shortcut.
    Patching the PE Optional Header Subsystem field removes the black window
    without recompiling. Idempotent: files already GUI(2) are left untouched.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\fix-subsystem.ps1 -BinDir D:\ladybird\repo\Build\release\bin
#>
param(
    [Parameter(Mandatory = $true)][string]$BinDir
)
$ErrorActionPreference = "Stop"

if (-not (Test-Path $BinDir)) { throw "BinDir does not exist: $BinDir" }

$changed = 0
$skipped = 0
Get-ChildItem -LiteralPath $BinDir -Filter "*.exe" -File | ForEach-Object {
    $path = $_.FullName
    $bytes = [System.IO.File]::ReadAllBytes($path)
    if ($bytes.Length -lt 0x40) { $skipped++; return }
    try {
        $peOffset = [BitConverter]::ToUInt32($bytes, 0x3C)
        if ($peOffset + 0x50 -ge $bytes.Length) { $skipped++; return }
        $subsystemOffset = $peOffset + 24 + 68
        $subsystem = [BitConverter]::ToUInt16($bytes, $subsystemOffset)
        if ($subsystem -eq 2) { $skipped++; return }
        if ($subsystem -ne 3) { $skipped++; return }
        $bytes[$subsystemOffset] = 2
        $bytes[$subsystemOffset + 1] = 0
        [System.IO.File]::WriteAllBytes($path, $bytes)
        $changed++
        Write-Host "  [GUI] $($_.Name)"
    } catch {
        Write-Host "  [skip] $($_.Name): $($_.Exception.Message)"
        $skipped++
    }
}
Write-Host "fix-subsystem: $changed exe changed to GUI, $skipped skipped"
