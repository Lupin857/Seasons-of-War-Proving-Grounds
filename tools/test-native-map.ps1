# Private parity gate. No player DLL installation or strength matches.
param([string]$Zig = '', [switch]$FullMatch)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$local = Join-Path $repo '.playtest'
$run = Join-Path $local 'native-map'
if (!$Zig) { $Zig = Join-Path $local 'compiler\zig-x86_64-windows-0.15.2\zig.exe' }
$Zig = (Resolve-Path -LiteralPath $Zig).Path
$oldGlobal = $env:ZIG_GLOBAL_CACHE_DIR
$oldLocal = $env:ZIG_LOCAL_CACHE_DIR
New-Item -ItemType Directory -Force $run | Out-Null
# The two Godot observers use shared trace paths. Serialize the full pipeline.
$lock = [IO.File]::Open("$run\suite.lock",'OpenOrCreate','ReadWrite','None')
Push-Location $repo
try {
    node "$PSScriptRoot\native-map-catalog.cjs" "$run\map_catalog.hpp"
    if ($LASTEXITCODE) { throw 'Map catalog generation failed' }
    $corpus = Join-Path $run 'combat.jsonl'
    & "$PSScriptRoot\test-map.ps1" -FixedStep -Script 'res://tests/map_native_combat_test.gd' -TimeoutSeconds 180 -UserArgs @(('"--output=' + $corpus + '"'),'--seed=813697','--count=0','--repeats=1') | Out-Null
    node "$PSScriptRoot\native-combat.cjs" prepare $corpus
    if ($LASTEXITCODE) { throw 'Combat catalog generation failed' }
    $env:ZIG_GLOBAL_CACHE_DIR = Join-Path $local 'compiler\cache'
    $env:ZIG_LOCAL_CACHE_DIR = Join-Path $local 'compiler\local'
    $areas = @('map','ai','shop','world','positions','encounters','hash','policy','hard','light','playback')
    if ($FullMatch) { $areas += @('match','checkpoints') }
    foreach ($area in $areas) {
        $trace = @{map="$run\games.txt";ai="$local\ai-tree.trace";shop="$run\shops.txt";encounters="$run\encounters.txt"}[$area]
        if (!$trace) { $trace = "$run\$area.trace" }
        $source = @{map='map/oracle';ai='ai/oracle';shop='map/shop';encounters='map/encounters';playback='combat/playback'}[$area]
        if (!$source) { $source = "ai/$area" }
        $stem = Split-Path -Leaf $source
        $start = [DateTime]::UtcNow
        $timeout = if ($area -eq 'match') { 600 } else { 240 }
        & "$PSScriptRoot\test-map.ps1" -FixedStep -Script "$repo\native\$source.gd" -TimeoutSeconds $timeout | Out-Null
        Copy-Item -LiteralPath "$local\automated-$stem.log" -Destination "$run\$area.log"
        $log = [IO.File]::ReadAllText("$run\$area.log")
        if ($log -notmatch '(?m)^PASS ' -or $log -match '(?m)^(SCRIPT ERROR|FAIL|ERROR: (?!Failed to read the root certificate store\.\r?$))' -or (Get-Item -LiteralPath $trace).LastWriteTimeUtc -lt $start) {
            throw "Invalid $area fixture"
        }
        $binary = "$run\$area.exe"
        if ($area -eq 'shop') {
            $result = & "$run\map.exe" $trace --shop
        } else {
            $cpp = if ($stem -eq 'oracle') { "native/$area/replay.cpp" } else { "native/$source.cpp" }
            & $Zig c++ -std=c++17 -Wall -Wextra -O3 -DNDEBUG -I $run $cpp -o $binary
            if ($LASTEXITCODE) { throw "Failed to build $area" }
            if ($area -eq 'checkpoints') {
                $result = & $binary "$run\match.trace" $trace
            } else {
                $result = & $binary $trace
            }
        }
        if ($LASTEXITCODE -or !($result -match '^PASS ')) { throw "Failed $area parity" }
        $result | Set-Content -LiteralPath "$run\$area.result" -Encoding ascii
        $result
    }
    & $Zig c++ -std=c++17 -Wall -Wextra -O3 -DNDEBUG -I $run native/map/session.cpp -o "$run\session.exe"
    if ($LASTEXITCODE) { throw 'Failed to build session tests' }
    & "$run\session.exe"
    if ($LASTEXITCODE) { throw 'Failed session tests' }
    $controls = @()
    if ($FullMatch) { $controls += '--full-match' }
    node "$PSScriptRoot\native-map-check.cjs" @controls
    if ($LASTEXITCODE) { throw 'Failed negative controls or hidden twin checks' }
    function Get-RunMedian([string]$File,[string]$Prefix) {
        $values = @(Get-Content -LiteralPath $File | Where-Object { $_.StartsWith($Prefix) } |
            Select-Object -Skip 1 | ForEach-Object { [double]($_.Split(' ')[1]) } | Sort-Object)
        if ($values.Count -ne 5 -or $values[0] -le 0) { throw 'Invalid timing series' }
        $values[2]
    }
    $gd = Get-RunMedian "$run\map.log" 'GODOT_US '
    $cpp = Get-RunMedian "$run\map.result" 'CPP_US '
    Write-Output "Median microseconds per 16 scripted games, Godot $gd, C++ $cpp. Excludes setup, search and verification."
} finally {
    Pop-Location
    $lock.Dispose()
    $env:ZIG_GLOBAL_CACHE_DIR = $oldGlobal
    $env:ZIG_LOCAL_CACHE_DIR = $oldLocal
}
