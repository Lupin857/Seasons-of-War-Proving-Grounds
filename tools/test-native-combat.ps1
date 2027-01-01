param(
    [string]$Zig = '',
    [ValidateRange(1,2147483647)][int]$Seed = 813697,
    [ValidateRange(0,50000)][int]$Count = 10000,
    [ValidateRange(1,20)][int]$Repeats = 5
)
# Local differential test. No live-game linkage and no downloads.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$local = Join-Path $repo '.playtest'
$portable = Join-Path $local 'compiler\zig-x86_64-windows-0.15.2\zig.exe'
if (!$Zig) {
    if (Test-Path -LiteralPath $portable) { $Zig = $portable }
    else { $Zig = (Get-Command zig.exe -CommandType Application).Source }
}
$Zig = (Resolve-Path -LiteralPath $Zig).Path
$run = Join-Path $local ("native-combat\run-{0}-{1}" -f $Seed,[guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory -Path $run -Force | Out-Null
$inputFile = Join-Path $run 'cases.jsonl'
$binary = Join-Path $run 'combat.exe'
$oldGlobal = $env:ZIG_GLOBAL_CACHE_DIR
$oldLocal = $env:ZIG_LOCAL_CACHE_DIR
Push-Location $repo
try {
    $env:ZIG_GLOBAL_CACHE_DIR = Join-Path $local 'compiler\cache'
    $env:ZIG_LOCAL_CACHE_DIR = Join-Path $local 'compiler\local'
    Write-Output "Local results $run"
    & "$PSScriptRoot\test-map.ps1" -FixedStep -Script 'res://tests/map_native_combat_test.gd' -TimeoutSeconds 1800 -UserArgs @(
        ('"--output=' + $inputFile + '"'),"--seed=$Seed","--count=$Count","--repeats=$Repeats"
    )
    Copy-Item -LiteralPath "$local\automated-map_native_combat_test.log" -Destination "$run\cases.log"
    node tools/native-combat.cjs prepare $inputFile
    if ($LASTEXITCODE) { throw 'Map catalog validation failed' }
    & $Zig c++ -std=c++17 -O3 -DNDEBUG -Wall -Wextra -I $run native/combat/benchmark.cpp -o $binary
    if ($LASTEXITCODE) { throw 'Combat compilation failed' }
    node tools/native-combat.cjs check $inputFile $binary
    if ($LASTEXITCODE) { throw 'Native comparison failed. Inspect the local results.' }
} finally {
    $env:ZIG_GLOBAL_CACHE_DIR = $oldGlobal
    $env:ZIG_LOCAL_CACHE_DIR = $oldLocal
    Pop-Location
}
