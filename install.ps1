param(
    [string]$ClaudePath = "",
    [string]$PatchDir = "",
    [switch]$SkipRepatch,
    [switch]$NoRestart
)

$ErrorActionPreference = "Stop"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$PowerShellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

function Stop-ClaudeDesktop {
    param([string]$AppDir)
    # The Squirrel launcher can respawn the app shortly after its parent exits,
    # so keep sweeping until no matching process remains for a moment.
    for ($attempt = 0; $attempt -lt 10; $attempt++) {
        $procs = @(Get-Process -Name claude -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -and ($_.Path -like "$AppDir*" -or $_.Path -like "*\AnthropicClaude\*") })
        if ($procs.Count -eq 0) {
            Start-Sleep -Milliseconds 700
            $procs = @(Get-Process -Name claude -ErrorAction SilentlyContinue |
                Where-Object { $_.Path -and ($_.Path -like "$AppDir*" -or $_.Path -like "*\AnthropicClaude\*") })
            if ($procs.Count -eq 0) { break }
        }
        $procs | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 900
    }
    Start-Sleep -Milliseconds 1000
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
if (-not $ClaudePath -or -not (Test-Path -LiteralPath (Join-Path $ClaudePath "resources\app.asar"))) {
    throw "Claude Desktop app directory not found. Pass -ClaudePath <...\app-version>."
}
$ClaudePath = (Resolve-Path -LiteralPath $ClaudePath).Path
$ResourcesPath = Join-Path $ClaudePath "resources"

if (-not $PatchDir) {
    foreach ($candidate in @(
        (Join-Path $PSScriptRoot "claude-desktop-zh-cn"),
        (Join-Path $PSScriptRoot "vendor\claude-desktop-zh-cn")
    )) {
        if (Test-Path -LiteralPath (Join-Path $candidate "scripts\install_windows.ps1")) { $PatchDir = $candidate; break }
    }
}
if (-not $PatchDir -or -not (Test-Path -LiteralPath (Join-Path $PatchDir "scripts\install_windows.ps1"))) {
    throw "Chinese patch checkout not found. Clone https://github.com/javaht/claude-desktop-zh-cn and pass -PatchDir."
}
$PatchDir = (Resolve-Path -LiteralPath $PatchDir).Path
$Installer = Join-Path $PatchDir "scripts\install_windows.ps1"

Write-Host "[1/4] Removing night-owl nicknames from the Chinese patch source resources"
$resourceRules = @(
    @{ File = "resources\frontend-hardcoded-zh-CN.json"; Replace = @(@('"你好，夜猫子"', '"您好"'), @('"夜猫子"', '"朋友"')) },
    @{ File = "resources\frontend-hardcoded-zh-TW.json"; Replace = @(@('"你好，夜貓子"', '"您好"'), @('"夜貓子"', '"朋友"')) },
    @{ File = "resources\frontend-hardcoded-zh-HK.json"; Replace = @(@('"你好，夜貓子"', '"您好"'), @('"夜貓子"', '"朋友"')) }
)
foreach ($entry in $resourceRules) {
    $path = Join-Path $PatchDir $entry.File
    if (-not (Test-Path -LiteralPath $path)) { continue }
    $text = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    foreach ($rule in $entry.Replace) { $text = $text.Replace($rule[0], $rule[1]) }
    [IO.File]::WriteAllText($path, $text, $Utf8NoBom)
}
foreach ($lang in @("zh-CN", "zh-TW", "zh-HK")) {
    $path = Join-Path $PatchDir ("resources\reverse-$lang.js")
    if (-not (Test-Path -LiteralPath $path)) { continue }
    $text = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    foreach ($pattern in @('"夜猫子":"night owl",', '"你好，夜猫子":"Hello, night owl",', '"夜貓子":"night owl",', '"你好，夜貓子":"Hello, night owl",')) {
        $text = $text.Replace($pattern, "")
    }
    [IO.File]::WriteAllText($path, $text, $Utf8NoBom)
}

if (-not $SkipRepatch) {
    Write-Host "[2/4] Re-applying the Chinese language patch"
    Stop-ClaudeDesktop -AppDir $ClaudePath
    & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $Installer -Action install -Language zh-CN -ClaudePath $ClaudePath
    if ($LASTEXITCODE -ne 0) { throw "Chinese patch installer exited with code $LASTEXITCODE" }
}
else {
    Write-Host "[2/4] Skipping language pack re-install (-SkipRepatch)"
}

Write-Host "[3/4] Overriding the official zh-Hans/zh-Hant greeting inside app.asar"
Stop-ClaudeDesktop -AppDir $ClaudePath

# Reuse the installed patch's own asar/integrity helper functions without running its main flow.
$source = [IO.File]::ReadAllText($Installer, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF)
$lines = $source -split "`r?`n"
$marker = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i].Trim() -eq '$LanguageCode = $Language') { $marker = $i; break }
}
if ($marker -lt 0) { throw "Could not find helper boundary in the Chinese patch installer." }
$prelude = ($lines[0..($marker - 1)] -join "`n")
$escapedResources = $ResourcesPath.Replace("'", "''")
$helperTemplate = @'
$ErrorActionPreference = "Stop"
$resourcesPath = '__RESOURCES__'
$asarPath = Join-Path $resourcesPath 'app.asar'
$parsed = Read-AsarHeaderFromFile $asarPath
$entryPaths = @(Get-AsarEntryPaths $parsed["Header"])
$changedPaths = New-Object System.Collections.Generic.List[string]
$changedContents = New-Object System.Collections.Generic.List[byte[]]
foreach ($nativePath in @($entryPaths | Where-Object { $_ -match '^resources/i18n/[^/]+\.json$' })) {
    $nativeJson = [Text.Encoding]::UTF8.GetString((Read-AsarEntryBytes $asarPath $parsed $nativePath))
    # Only touch catalogs that already translate this greeting key. Do not add it to unrelated files.
    if ($nativeJson -notmatch '"D1qV62YIiu"\s*:') { continue }
    $greeting = if ($nativePath -match 'zh-Han[st]\.json$') { '您好' } else { 'Hello' }
    $overrideJson = '{"D1qV62YIiu":"' + $greeting + '"}'
    $merged = Merge-LocaleJson $nativeJson $overrideJson
    if ($merged.Changed -le 0) { continue }
    $changedPaths.Add($nativePath)
    $changedContents.Add([Text.Encoding]::UTF8.GetBytes($merged.Json))
    Write-Host "  Overrode $nativePath -> $greeting"
}
if ($changedPaths.Count -gt 0) {
    $setPaths = [string[]]$changedPaths.ToArray()
    $setContents = [byte[][]]$changedContents.ToArray()
    $addPaths = [string[]]@()
    $addContents = New-Object 'byte[][]' 0
    Assert-AsarReplaceable -Path $asarPath
    $temporary = "$asarPath.no-night-owl-tmp"
    Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
    Backup-ModifiedFile $resourcesPath $asarPath
    try {
        $applied = [ClaudeZhPatch.AsarHelper]::UpdateAsarEntries($asarPath, $temporary, $setPaths, $setContents, $addPaths, $addContents, [int]$AsarIntegrityBlockSize)
        if ($applied -gt 0) {
            Move-FileWithRetry -Source $temporary -Destination $asarPath
            Sync-ClaudeExeAsarIntegrity $resourcesPath
        }
    }
    catch {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        throw
    }
}
if ($changedPaths.Count -eq 0) { Write-Host "  All locale greetings are already clean." }
Stop-InstallLog
'@
$helperBody = $helperTemplate.Replace('__RESOURCES__', $escapedResources)
$helperPath = Join-Path $env:TEMP "claude-no-night-owl-asar-helper.ps1"
[IO.File]::WriteAllText($helperPath, ($prelude + "`n" + $helperBody), (New-Object System.Text.UTF8Encoding($true)))
& $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $helperPath
$helperExit = $LASTEXITCODE
Remove-Item -LiteralPath $helperPath -Force -ErrorAction SilentlyContinue
if ($helperExit -ne 0) { throw "asar override helper exited with code $helperExit" }

Write-Host "[4/4] Launching Claude Desktop"
if (-not $NoRestart) {
    Start-Process -FilePath (Join-Path $ClaudePath "claude.exe")
    Write-Host "Done. Claude Desktop was restarted."
}
else {
    Write-Host "Done. Claude Desktop was left stopped (-NoRestart)."
}
