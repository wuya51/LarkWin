# Keep the first browser window inside the target machine's screen.
# Upstream defaults to 1200x900 and sets the window rect without clamping it
# to the available work area. On scaled displays (e.g. 125%) the logical work
# area is smaller than 900, so the window exceeds the screen on first run.
# Qt's setGeometry uses logical pixels, so compute the logical screen size as
# physical resolution / DPI scale. Only the "window" field is written so the
# browser's first-run flow is untouched.
param(
    [int]$DefaultWidth = 1200,
    [int]$DefaultHeight = 900
)

# Physical resolution of the primary display.
$vc = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
      Where-Object { $_.CurrentHorizontalResolution -gt 0 -and $_.CurrentVerticalResolution -gt 0 } |
      Select-Object -First 1
$physW = if ($vc) { [int]$vc.CurrentHorizontalResolution } else { 1920 }
$physH = if ($vc) { [int]$vc.CurrentVerticalResolution } else { 1080 }

# DPI scale: AppliedDPI is 96 at 100%, 120 at 125%, 144 at 150%.
$appliedDpi = 0
try {
    $wm = Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name AppliedDPI -ErrorAction SilentlyContinue
    if ($wm -and $wm.AppliedDPI) { $appliedDpi = [int]$wm.AppliedDPI }
} catch {}
if ($appliedDpi -le 0) { $appliedDpi = 96 }
$scale = [double]$appliedDpi / 96.0

# Logical pixels, matching Qt's setGeometry units.
$logicW = [int][Math]::Round($physW / $scale)
$logicH = [int][Math]::Round($physH / $scale)

# Leave room for the taskbar and the window frame/title bar.
$safeW = [Math]::Min($DefaultWidth, $logicW - 100)
$safeH = [Math]::Min($DefaultHeight, $logicH - 120)
$safeW = [Math]::Max($safeW, 800)
$safeH = [Math]::Max($safeH, 600)

$settings = Join-Path $env:APPDATA 'Ladybird\Profiles\developer\Settings.json'
$dir = Split-Path $settings -Parent

if (Test-Path $settings) {
    $text = Get-Content -LiteralPath $settings -Raw
    # Only shrink an oversized window; respect a smaller size chosen by the user.
    if ($text -match '"size"\s*:\s*\{\s*"width"\s*:\s*(\d+)\s*,\s*"height"\s*:\s*(\d+)') {
        $w = [int]$matches[1]
        $h = [int]$matches[2]
        if ($w -le $safeW -and $h -le $safeH) { exit 0 }
    }
    $text = $text -replace '"size"\s*:\s*\{\s*"width"\s*:\s*\d+\s*,\s*"height"\s*:\s*\d+\s*\}', ('"size":{"width":' + $safeW + ',"height":' + $safeH + '}')
    [System.IO.File]::WriteAllText($settings, $text, (New-Object System.Text.UTF8Encoding $false))
} else {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $json = '{"firstRunComplete":false,"window":{"size":{"width":' + $safeW + ',"height":' + $safeH + '},"maximized":false}}'
    [System.IO.File]::WriteAllText($settings, $json, (New-Object System.Text.UTF8Encoding $false))
}
exit 0
