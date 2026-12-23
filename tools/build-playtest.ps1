param([string]$Engine = "$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64_console.exe")
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$output = Join-Path $repo '.playtest'
New-Item -ItemType Directory -Force -Path $output | Out-Null
$binary = Join-Path $output 'Oasis-Playtest.exe'
if (Get-Process -Name Oasis-Playtest -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $binary }) {
    throw 'Close the current Oasis playtest before rebuilding.'
}
& $Engine --headless --path "$repo\godot" --export-release 'Map Playtest' $binary --log-file "$output\build.log"
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $binary)) { throw 'Map Playtest export failed.' }
$revision = git -C $repo rev-parse --short HEAD
if (git -C $repo status --porcelain) { $revision = "$revision-local" }
"$revision $(Get-Date -Format yyyyMMdd-HHmmss)" | Set-Content -Encoding ascii -LiteralPath "$output\build.txt"
Write-Output "Ready at $binary"
