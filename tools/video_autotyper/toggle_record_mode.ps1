<#
.SYNOPSIS
  Aktifkan / nonaktifkan Record Mode VS Code untuk rekaman video NATA POS.

.DESCRIPTION
  Saat -On:
  - Mem-backup .vscode/settings.json asli (bila ada) ke .vscode/.settings.backup.json
  - Mengaktifkan font besar (17px), mematikan minimap, autoClosingBrackets,
    autoClosingQuotes, autoIndent, dan quickSuggestions agar Auto-Typer
    mengetik mulus tanpa kurung kurawal ganda atau popup autocomplete.

  Saat -Off:
  - Mengembalikan .vscode/settings.json persis seperti semula.

.EXAMPLE
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  .\tools\video_autotyper\toggle_record_mode.ps1 -Off
  .\tools\video_autotyper\toggle_record_mode.ps1 -Status
#>

param(
    [switch]$On,
    [switch]$Off,
    [switch]$Status
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$vscodeDir = Join-Path $repoRoot '.vscode'
$settingsPath = Join-Path $vscodeDir 'settings.json'
$backupPath = Join-Path $vscodeDir '.settings.backup.json'
$markerPath = Join-Path $vscodeDir '.record_mode_active'

if (-not ($On -or $Off -or $Status)) {
    $Status = $true
}

if ($Status) {
    if (Test-Path $markerPath) {
        Write-Host '[RECORD MODE] AKTIF (autoClosingBrackets/autoIndent dimatikan, font 17px).' -ForegroundColor Yellow
        Write-Host 'Jalankan dengan -Off setelah selesai rekam untuk mengembalikan setting normal.'
    } else {
        Write-Host '[RECORD MODE] NONAKTIF (pengaturan VS Code normal).' -ForegroundColor Green
    }
    exit 0
}

if ($On) {
    if (-not (Test-Path $vscodeDir)) {
        New-Item -ItemType Directory -Path $vscodeDir -Force | Out-Null
    }

    if (Test-Path $markerPath) {
        Write-Host '[RECORD MODE] Sudah aktif. Tidak ada perubahan.' -ForegroundColor Yellow
        exit 0
    }

    $hadOriginal = Test-Path $settingsPath
    $merged = [ordered]@{}

    if ($hadOriginal) {
        Copy-Item -Path $settingsPath -Destination $backupPath -Force
        try {
            $raw = Get-Content -Path $settingsPath -Raw -Encoding UTF8
            $parsed = $raw | ConvertFrom-Json
            if ($null -ne $parsed) {
                foreach ($prop in $parsed.PSObject.Properties) {
                    $merged[$prop.Name] = $prop.Value
                }
            }
        } catch {
            Write-Warning 'settings.json lama tidak dapat diparsing JSON murni; backup utuh disimpan di .vscode/.settings.backup.json.'
        }
    }

    # Preset rekaman bersih & anti double-bracket untuk Auto-Typer
    $recordOverrides = [ordered]@{
        'editor.fontSize' = 17
        'editor.lineHeight' = 26
        'editor.minimap.enabled' = $false
        'editor.wordWrap' = 'on'
        'editor.autoClosingBrackets' = 'never'
        'editor.autoClosingQuotes' = 'never'
        'editor.autoClosingOvertype' = 'never'
        'editor.autoSurround' = 'never'
        'editor.autoIndent' = 'none'
        'editor.formatOnType' = $false
        'editor.quickSuggestions' = [ordered]@{
            'other' = 'off'
            'comments' = 'off'
            'strings' = 'off'
        }
        'editor.suggestOnTriggerCharacters' = $false
        'editor.parameterHints.enabled' = $false
        'editor.inlineSuggest.enabled' = $false
        'editor.cursorSmoothCaretAnimation' = 'on'
        'breadcrumbs.enabled' = $true
    }

    foreach ($key in $recordOverrides.Keys) {
        $merged[$key] = $recordOverrides[$key]
    }

    $jsonOut = $merged | ConvertTo-Json -Depth 6
    Set-Content -Path $settingsPath -Value $jsonOut -Encoding UTF8
    Set-Content -Path $markerPath -Value ($hadOriginal.ToString()) -Encoding UTF8

    Write-Host '[RECORD MODE] AKTIF!' -ForegroundColor Green
    Write-Host '  - Font editor dinaikkan ke 17px, minimap disembunyikan.'
    Write-Host '  - Auto-closing brackets, auto-indent, & autocomplete sementara dimatikan.'
    Write-Host '  - Setelah selesai rekam, jalankan: .\tools\video_autotyper\toggle_record_mode.ps1 -Off'
    exit 0
}

if ($Off) {
    if (-not (Test-Path $markerPath)) {
        Write-Host '[RECORD MODE] Memang sudah nonaktif.' -ForegroundColor Green
        exit 0
    }

    $hadOriginal = ((Get-Content -Path $markerPath -Raw).Trim() -eq 'True')
    if ($hadOriginal -and (Test-Path $backupPath)) {
        Move-Item -Path $backupPath -Destination $settingsPath -Force
        Write-Host '[RECORD MODE] NONAKTIF — .vscode/settings.json asli dikembalikan.' -ForegroundColor Green
    } else {
        if (Test-Path $settingsPath) {
            Remove-Item -Path $settingsPath -Force
        }
        if (Test-Path $backupPath) {
            Remove-Item -Path $backupPath -Force
        }
        Write-Host '[RECORD MODE] NONAKTIF — .vscode/settings.json sementara dihapus.' -ForegroundColor Green
    }

    Remove-Item -Path $markerPath -Force
    exit 0
}
