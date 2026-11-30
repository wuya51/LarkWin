# Force the persisted UI language to the language chosen in the installer
# wizard. User profiles survive delete-then-install, and the browser only
# honours the installer marker while its own uiLanguage setting is still
# "auto" -- so a language saved by a previous installation would otherwise
# override the new choice.
param([string]$Language = "en")

$profiles = Join-Path $env:APPDATA 'Ladybird\Profiles'
if (-not (Test-Path $profiles)) { exit 0 }

Get-ChildItem -LiteralPath $profiles -Directory | ForEach-Object {
    $settings = Join-Path $_.FullName 'Settings.json'
    if (Test-Path $settings) {
        $text = Get-Content -LiteralPath $settings -Raw
        if ($text -match '"uiLanguage"') {
            $text = $text -replace '"uiLanguage"\s*:\s*"[^"]*"', ('"uiLanguage":"' + $Language + '"')
            # UTF-8 without BOM, matching what the browser itself writes.
            [System.IO.File]::WriteAllText($settings, $text, (New-Object System.Text.UTF8Encoding $false))
        }
    }
}
exit 0
