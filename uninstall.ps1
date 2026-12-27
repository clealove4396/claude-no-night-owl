param(
    [string]$ClaudePath = "",
    [string]$PatchDir = "",
    [switch]$NoRestart
)

$ErrorActionPreference = "Stop"
$PowerShellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

function Stop-ClaudeDesktop {
    param([string]$AppDir)
    Get-Process -Name claude -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and ($_.Path -like "$AppDir*" -or $_.Path -like "*\AnthropicClaude\*") } |
        ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 1800
}

function Find-ClaudeAppDir {
    $base = Join-Path $env:LOCALAPPDATA "AnthropicClaude"
    if (Test-Path -LiteralPath $base) {
        $candidate = Get-ChildItem -LiteralPath $base -Directory -Filter "app-*" -ErrorAction SilentlyContinue |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "resources\app.asar") } |
            Sort-Object Name -Descending |
            Select-Object -First 1
        if ($candidate) { return $candidate.FullName }
    }
    $running = Get-Process -Name claude -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and $_.Path -like "*\AnthropicClaude\*" } |
        Select-Object -First 1
    if ($running) { return (Split-Path -Parent $running.Path) }
    return $null
}

if (-not $ClaudePath) { $ClaudePath = Find-ClaudeAppDir }
if (-not $ClaudePath) { throw "Claude Desktop app directory not found. Pass -ClaudePath." }
$ClaudePath = (Resolve-Path -LiteralPath $ClaudePath).Path

if (-not $PatchDir) {
    foreach ($candidate in @(
        (Join-Path $PSScriptRoot "claude-desktop-zh-cn"),
        (Join-Path $PSScriptRoot "vendor\claude-desktop-zh-cn")
    )) {
        if (Test-Path -LiteralPath (Join-Path $candidate "scripts\install_windows.ps1")) { $PatchDir = $candidate; break }
    }
}
if (-not $PatchDir) { throw "Chinese patch checkout not found. Pass -PatchDir." }
$PatchDir = (Resolve-Path -LiteralPath $PatchDir).Path
$Installer = Join-Path $PatchDir "scripts\install_windows.ps1"

Stop-ClaudeDesktop -AppDir $ClaudePath

Write-Host "[1/2] Restoring upstream language-pack files from git"
$files = @(
    "resources\frontend-hardcoded-zh-CN.json",
    "resources\frontend-hardcoded-zh-TW.json",
    "resources\frontend-hardcoded-zh-HK.json",
    "resources\reverse-zh-CN.js",
    "resources\reverse-zh-TW.js",
    "resources\reverse-zh-HK.js",
    "resources\desktop-extra-zh-CN.json",
    "resources\desktop-extra-zh-TW.json",
    "resources\desktop-extra-zh-HK.json",
    "scripts\install_windows.ps1"
)
Push-Location $PatchDir
try {
    & git checkout -- @files
    if ($LASTEXITCODE -ne 0) { throw "git checkout failed; the language-pack checkout may not be a clean git repository." }
}
finally { Pop-Location }

Write-Host "[2/2] Re-applying the upstream Chinese patch"
& $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $Installer -Action install -Language zh-CN -ClaudePath $ClaudePath
if ($LASTEXITCODE -ne 0) { throw "Chinese patch installer exited with code $LASTEXITCODE" }
if (-not $NoRestart) {
    Start-Process -FilePath (Join-Path $ClaudePath "claude.exe")
    Write-Host "Uninstalled. Upstream Chinese patch restored and Claude Desktop restarted."
}
else {
    Write-Host "Uninstalled. Claude Desktop left stopped (-NoRestart)."
}
