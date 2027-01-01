param(
    [string]$Engine = "$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64_console.exe",
    [switch]$Native,
    [string]$CleanRun,
    [string]$DiagnosticRun,
    [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$output = Join-Path $repo '.playtest'
New-Item -ItemType Directory -Force -Path $output | Out-Null
$binary = Join-Path $output 'Oasis-Playtest.exe'
if (!$Native -and ($VerifyOnly -or $CleanRun -or $DiagnosticRun)) { throw 'Candidate options require -Native.' }
if ($Native -and (!$CleanRun -or !$DiagnosticRun -or $PSBoundParameters.ContainsKey('Engine'))) {
    throw 'Use -Native -CleanRun run-... -DiagnosticRun run-... with existing staged exports.'
}
$gate = [IO.File]::Open("$output\build-playtest.lock",'OpenOrCreate','ReadWrite','None')
try {
if ($Native) {
    $action = if ($VerifyOnly) { 'verify' } else { 'install' }
    & node "$PSScriptRoot\native-bridge\deliver.cjs" $action $CleanRun $DiagnosticRun
    if ($LASTEXITCODE) { throw 'Native player delivery failed. No reference export attempted.' }
    return
}
if ((Test-Path "$output\native-playtest.json") -or (Test-Path "$output\native-playtest.lock") -or (Test-Path "$output\bridge.dll") -or
    ((Test-Path "$output\build.txt") -and (Select-String -Path "$output\build.txt" -Pattern '^native-'))) {
    throw 'Native player files present. Use a verified -Native pair. Reference export refused.'
}
if ([System.Diagnostics.Process]::GetProcessesByName('Oasis-Playtest').Length -gt 0) {
    throw 'Close the current Oasis playtest before rebuilding.'
}
& $Engine --headless --path "$repo\godot" --export-release 'Map Playtest' $binary --log-file "$output\build.log"
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $binary)) { throw 'Map Playtest export failed.' }
$revision = git -C $repo rev-parse --short HEAD
if (git -C $repo status --porcelain) { $revision = "$revision-local" }
"$revision $(Get-Date -Format yyyyMMdd-HHmmss)" | Set-Content -Encoding ascii -LiteralPath "$output\build.txt"
Write-Output "Ready at $binary"
} finally { $gate.Dispose() }
