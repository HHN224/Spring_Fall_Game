# Builds the shippable COILFALL release: a single self-contained Windows .exe
# plus a zip you can hand to someone.
#
#   powershell -ExecutionPolicy Bypass -File tools/build_release.ps1
#   powershell ... -File tools/build_release.ps1 -Godot "D:\Godot\godot.exe"
#   powershell ... -File tools/build_release.ps1 -SkipImport -NoZip
#
# Output:
#   build\COILFALL-<version>-win64\COILFALL.exe   (pck embedded, no install)
#   build\COILFALL-<version>-win64\README.txt
#   build\COILFALL-<version>.zip
#
# Requirements: Godot 4.4+ and its export templates for the same version.
# The templates are a one-time ~1.2 GB download from godotengine.org; this
# script checks for them up front and says exactly what is missing instead of
# failing halfway through.
#
# NOTE: this file is deliberately ASCII-only. All player-facing Chinese text
# lives in tools/release_readme.txt (UTF-8) so the two never fight about
# console code pages.

param(
    [string]$Godot = '',
    [switch]$SkipImport,
    [switch]$NoZip
)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
$root = (Get-Location).Path
$presetName = 'Windows Desktop'

function Fail($msg) {
    Write-Host ''
    Write-Host "BUILD FAILED: $msg" -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------------------
# 1. Locate the engine
# ---------------------------------------------------------------------------
function Find-Godot {
    if ($Godot -ne '') {
        if (-not (Test-Path $Godot)) { Fail "the -Godot path does not exist: $Godot" }
        return (Resolve-Path $Godot).Path
    }
    foreach ($name in @('godot', 'godot4')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
    }
    $folders = @(
        "$env:LOCALAPPDATA\Programs\Godot",
        "$env:ProgramFiles\Godot",
        "${env:ProgramFiles(x86)}\Godot",
        'D:\Applications\Godot',
        'D:\Godot',
        'C:\Godot'
    )
    # The engine is also distributed as the free Steam app "Godot Engine"
    # (app id 404790); it installs under <library>\steamapps\common\Godot Engine
    # and the library may sit on any drive.
    foreach ($code in 67..90) {
        $drive = [string][char]$code + ':'
        foreach ($library in @('steam', 'SteamLibrary')) {
            $folders += "$drive\$library\steamapps\common\Godot Engine"
        }
    }
    $found = @()
    foreach ($folder in $folders) {
        if (Test-Path $folder) {
            $found += Get-ChildItem -Path $folder -Recurse -Filter 'Godot*.exe' -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -notmatch 'console' }
        }
    }
    if ($found.Count -eq 0) {
        Fail "Godot was not found. Install Godot 4.4+ and put it on PATH, or pass -Godot <path-to-godot.exe>."
    }
    $pick = $found | Sort-Object FullName -Descending | Select-Object -First 1
    $console = Join-Path $pick.DirectoryName ($pick.BaseName + '_console.exe')
    if (Test-Path $console) { return $console }
    return $pick.FullName
}

$engine = Find-Godot
Write-Host "Godot:     $engine"

$versionLine = (& $engine --version 2>&1 | Out-String).Trim().Split("`n")[0].Trim()
# Godot prints e.g. "4.7.2.stable.official.abc123" (download), or
# "4.7.2.stable.steam.ed1daf0bf" (Steam). Export templates are always stored
# under "<major>.<minor>.<patch>.<status>", so drop the channel and build hash.
$engineVersion = ($versionLine -replace '\.(official|steam)\..*$', '')
Write-Host "Engine:    $engineVersion"

# ---------------------------------------------------------------------------
# 2. Project metadata
# ---------------------------------------------------------------------------
$config = Get-Content (Join-Path $root 'project.godot') -Raw
$gameName = ([regex]::Match($config, '(?m)^config/name="(.*)"')).Groups[1].Value
$gameVersion = ([regex]::Match($config, '(?m)^config/version="(.*)"')).Groups[1].Value
if ($gameVersion -eq '') { $gameVersion = '0.0.0' }

$slug = 'COILFALL'
$artifact = "$slug-$gameVersion-win64"
$outDir = Join-Path $root "build\$artifact"
$exePath = Join-Path $outDir "$slug.exe"
Write-Host "Game:      v$gameVersion"
Write-Host "Target:    $outDir"

# ---------------------------------------------------------------------------
# 3. Export templates (the usual reason an export fails)
# ---------------------------------------------------------------------------
$engineDir = Split-Path -Parent $engine
$templateDirs = @(
    (Join-Path $engineDir "editor_data\export_templates\$engineVersion"),
    (Join-Path $env:APPDATA "Godot\export_templates\$engineVersion")
)
$templateDir = $templateDirs | Where-Object {
    Test-Path (Join-Path $_ 'windows_release_x86_64.exe')
} | Select-Object -First 1

if (-not $templateDir) {
    Write-Host ''
    Write-Host "BUILD FAILED: export templates for Godot $engineVersion are not installed." -ForegroundColor Red
    Write-Host ''
    Write-Host '  Download: https://github.com/godotengine/godot-builds/releases/download/<version>/'
    Write-Host "            Godot_v$engineVersion-export_templates.tpz   (a .tpz is a zip)"
    Write-Host '  Then put its templates/ folder at one of:'
    foreach ($d in $templateDirs) { Write-Host "    $d" }
    Write-Host ''
    Write-Host '  Or in the editor: Editor > Manage Export Templates > Download and Install.'
    exit 1
}
Write-Host "Templates: $templateDir"

# ---------------------------------------------------------------------------
# 4. Import, then export
# ---------------------------------------------------------------------------
if (-not $SkipImport) {
    Write-Host 'Importing assets...'
    & $engine --headless --path $root --import *> $null
    if ($LASTEXITCODE -ne 0) { Fail 'asset import failed; open the project in the editor once to see why.' }
}

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
Remove-Item $exePath -ErrorAction SilentlyContinue

Write-Host 'Exporting Windows release...'
# Godot writes progress and recoverable warnings to stderr. Under the script-wide
# 'Stop' preference PowerShell turns the first stderr line into a terminating
# error, which would kill the build before we ever get to look at $LASTEXITCODE,
# so relax the preference just for this call and judge success by the exit code.
$previousPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$exportLog = (& $engine --headless --path $root --export-release $presetName $exePath 2>&1 | Out-String)
$exportCode = $LASTEXITCODE
$ErrorActionPreference = $previousPreference
if ($exportCode -ne 0) {
    Write-Host $exportLog
    Fail 'godot --export-release returned an error (see log above).'
}
if (-not (Test-Path $exePath)) { Fail "export reported success but $exePath is missing." }

$exeBytes = (Get-Item $exePath).Length
if ($exeBytes -lt 1MB) { Fail "the exported exe is only $exeBytes bytes, so the template was not embedded." }

# ---------------------------------------------------------------------------
# 5. Player-facing readme and checksum next to the exe
# ---------------------------------------------------------------------------
$templateFile = Join-Path $root 'tools\release_readme.txt'
if (-not (Test-Path $templateFile)) { Fail "missing player readme template: $templateFile" }
$readme = (Get-Content $templateFile -Raw -Encoding UTF8).Replace('{{VERSION}}', $gameVersion)
Set-Content -Path (Join-Path $outDir 'README.txt') -Value $readme -Encoding UTF8

$exeHash = (Get-FileHash -Algorithm SHA256 $exePath).Hash
Set-Content -Path (Join-Path $outDir 'SHA256SUMS.txt') -Value ("$exeHash  $slug.exe") -Encoding ASCII

# ---------------------------------------------------------------------------
# 6. Zip it
# ---------------------------------------------------------------------------
$zipPath = Join-Path $root "build\$artifact.zip"
if (-not $NoZip) {
    Remove-Item $zipPath -ErrorAction SilentlyContinue
    Write-Host 'Packing zip...'
    # A freshly written 100 MB exe is briefly held open by antivirus scanners,
    # which makes the first zip attempt fail with "file is being used".
    $attempt = 0
    while ($true) {
        $attempt++
        try {
            Compress-Archive -Path $outDir -DestinationPath $zipPath -CompressionLevel Optimal -ErrorAction Stop
            break
        } catch {
            if ($attempt -ge 5) { Fail "could not zip the release after $attempt attempts: $($_.Exception.Message)" }
            Write-Host "  zip attempt $attempt hit a file lock, retrying..."
            Start-Sleep -Seconds 3
            Remove-Item $zipPath -ErrorAction SilentlyContinue
        }
    }
}

Write-Host ''
Write-Host '=== release ready ===' -ForegroundColor Green
Write-Host ("  exe     {0}  ({1:N1} MB)" -f $exePath, ($exeBytes / 1MB))
if (-not $NoZip) {
    Write-Host ("  zip     {0}  ({1:N1} MB)" -f $zipPath, ((Get-Item $zipPath).Length / 1MB))
}
Write-Host ("  sha256  {0}" -f $exeHash)
