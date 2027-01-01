param(
    [string]$Engine = "$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe",
    [switch]$RefreshImports,
    [ValidateRange(0, 100000)][int]$QuitAfter = 0
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$project = Join-Path $repo 'godot'
$output = Join-Path $repo '.playtest'
New-Item -ItemType Directory -Force -Path $output | Out-Null
if (!(Test-Path -LiteralPath $Engine -PathType Leaf)) {
    if ($PSBoundParameters.ContainsKey('Engine')) { throw "Godot not found at $Engine" }
    $Engine = (Get-Command godot.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (!$Engine) { throw 'Install Godot 4.6.2 or pass -Engine with the full executable path.' }
}
$Engine = (Resolve-Path -LiteralPath $Engine).Path

function Test-OasisImportNeeded {
    if (!(Test-Path -LiteralPath "$project\.godot\global_script_class_cache.cfg")) { return $true }
    # Script-only edits skip the editor. Check the generated files for the
    # project's existing import types, including first launch on a new checkout.
    foreach ($file in Get-ChildItem -LiteralPath $project -Recurse -File) {
        if ($file.Extension -notin '.png','.webp','.ttf','.wav','.mp3') { continue }
        $sidecar = $file.FullName + '.import'
        if (![IO.File]::Exists($sidecar)) { return $true }
        $paths = [regex]::Matches([IO.File]::ReadAllText($sidecar), '(?m)^path[^=\r\n]*="res://(\.godot/imported/[^"]+)"')
        foreach ($path in $paths) {
            $destination = Join-Path $project $path.Groups[1].Value
            if ($file.LastWriteTimeUtc -gt [IO.File]::GetLastWriteTimeUtc($destination)) { return $true }
        }
    }
    return $false
}

if ($RefreshImports -or (Test-OasisImportNeeded)) {
    Write-Output 'Preparing Godot assets...'
    $import = Start-Process -FilePath $Engine -WindowStyle Hidden -Wait -PassThru -ArgumentList (
        "--headless --path `"$project`" --import --log-file `"$output\dev-import.log`""
    )
    if ($import.ExitCode -ne 0 -or (Test-OasisImportNeeded)) {
        throw "Godot import failed. See $output\dev-import.log"
    }
}

# Loading the desktop scene alone can leave the legacy table visible when
# a Map dependency fails to compile. Check its entry script before launch.
$checkLog = Join-Path $output "dev-check-$PID.log"
$check = Start-Process -FilePath $Engine -WindowStyle Hidden -Wait -PassThru -ArgumentList (
    "--headless --path `"$project`" --check-only --script res://shop.gd --log-file `"$checkLog`""
)
if ($check.ExitCode -ne 0 -or !(Test-Path -LiteralPath $checkLog) -or
    (Select-String -LiteralPath $checkLog -Pattern 'SCRIPT ERROR|Failed to load (resource|script)' -Quiet)) {
    throw "Map scripts are not ready. Retry after the current edits finish. See $checkLog"
}

$revision = 'source'
if (Get-Command git.exe -ErrorAction SilentlyContinue) {
    # Git metadata is optional. Windows PowerShell can throw on redirected
    # stderr when the desktop user and the checkout owner differ.
    try {
        $head = git.exe -C $repo rev-parse --short HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and $head -match '^[0-9a-f]+$') { $revision = $head }
    } catch {
        Write-Verbose 'Git revision unavailable. Using the source launch timestamp.'
    }
}
$stamp = "dev-$revision-$(Get-Date -Format yyyyMMdd-HHmmss)"
$log = Join-Path $output 'dev.log'
$options = "--path `"$project`" --rendering-method forward_plus"
if ($QuitAfter) {
    $options += " --quit-after $QuitAfter"
    $log = Join-Path $output "dev-smoke-$PID.log"
}
$options += " --log-file `"$log`" res://playtest/desktop.tscn -- --oasis-build=$stamp"
if ($QuitAfter) {
    $game = Start-Process -FilePath $Engine -ArgumentList $options -WindowStyle Hidden -PassThru -Wait
    if ($game.ExitCode -ne 0 -or !(Select-String -LiteralPath $log -Pattern 'Forward\+' -Quiet) -or
        (Select-String -LiteralPath $log -Pattern 'SCRIPT ERROR|SHADER ERROR|Failed to load (resource|script)' -Quiet)) {
        throw "Oasis startup failed. See $log"
    }
} else {
    Start-Process -FilePath $Engine -ArgumentList $options
}
Write-Output "Oasis $stamp ($log)"
