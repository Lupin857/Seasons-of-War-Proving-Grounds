param(
    [string]$Engine = "$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe",
    [string]$Zig = '',
    [switch]$Hard,
    [switch]$Match,
    [switch]$Session
)
# Opt-in Windows diagnostic. No downloads, live project writes or player launches.
# Build one short-lived simulated-combat extension beside an unchanged control.
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$private = Join-Path $repoRoot '.playtest'
$runs = Join-Path $private 'native-bridge'
$run = Join-Path $runs ('run-' + [guid]::NewGuid().ToString('N'))
$base = Join-Path $run 'base'
$bridge = Join-Path $run 'bridge'
$api = Join-Path $run 'api'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$invariant = [Globalization.CultureInfo]::InvariantCulture
$node = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source

function Assert-PlainBridgePath([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected link at $Path" }
}

function Get-BridgeDigest([string]$Path) {
    Assert-PlainBridgePath $Path
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Assert-BridgeLog([string]$Path,[string]$Marker) {
    $text = [IO.File]::ReadAllText($Path)
    if ($text -match '(?m)SCRIPT ERROR|SHADER ERROR|Program crashed|^FAIL|Invalid search action|Illegal sampled response|^ERROR: (?!Failed to read the root certificate store\.\r?$)' -or
        ($Marker -and $text -notmatch "(?m)^$Marker")) {
        throw "Unexpected diagnostic result. See $Path"
    }
}

function Invoke-BridgeCase([string]$Snapshot,[string]$Tag,[string]$Fixture,[string]$Marker,[string[]]$CaseFlags = @()) {
    # Dot-source in this function's local scope to retain test-map's Process
    # handle for CPU accounting. The outer lock is separate from its own lock.
    Write-Output "Testing $Tag"
    $scriptPath = "res://tests/$Fixture.gd"
    $shadowMode = [int]($CaseFlags -contains '--shadow-check')
    $child = $null
    $elapsed = [Diagnostics.Stopwatch]::StartNew()
    . "$Snapshot\tools\test-map.ps1" -Script $scriptPath -Engine $Engine -FixedStep -TimeoutSeconds 1800 -UserArgs $CaseFlags
    $elapsed.Stop()
    if (!$child -or !$child.HasExited -or $child.ExitCode -ne 0) { throw "Missing successful process exit for $Tag" }
    $cpuSeconds = 'null'
    try {
        $cpuSeconds = $child.TotalProcessorTime.TotalSeconds.ToString('R',$invariant)
    } catch {
        Write-Warning "Process CPU unavailable for $Tag"
    } finally { $child.Dispose() }
    $archive = "$run\$Tag.log"
    [IO.File]::Copy("$Snapshot\.playtest\automated-$Fixture.log",$archive)
    [IO.File]::WriteAllText("$run\$Tag.wall",$elapsed.Elapsed.TotalSeconds.ToString('R',$invariant),$utf8)
    [IO.File]::WriteAllText("$run\$Tag.cpu",$cpuSeconds,$utf8)
    Assert-BridgeLog $archive $Marker
    if ($Fixture -eq 'map_ai_bridge_test') {
        Assert-BridgeLog $archive 'GUARDS 9 packets and 4 in-place catalog changes'
        if ($Tag -eq 'check') { Assert-BridgeLog $archive 'PASS full outcomes including losses and discarded gear' }
    } elseif ($Snapshot -eq $bridge) {
        Assert-BridgeLog $archive ("NATIVE_CALLS [1-9][0-9]* SHADOW " + $shadowMode + '\r?$')
    }
}

function Export-BridgeHeader([string]$Flag,[string]$File) {
    # CLI-only engine operation (no script). Same hidden/error-box guards as
    # test-map, whose OasisTestErrors type the oracle run has already loaded.
    $logFile = "$api\$File.log"
    $cli = @('--headless','--audio-driver','Dummy','--log-file',('"' + $logFile + '"'),$Flag)
    $mode = [OasisTestErrors]::GetErrorMode()
    try {
        [void][OasisTestErrors]::SetErrorMode($mode -bor 3)
        $process = Start-Process -FilePath $Engine -ArgumentList $cli -WorkingDirectory $api -WindowStyle Hidden -PassThru
    } finally { [void][OasisTestErrors]::SetErrorMode($mode) }
    try {
        if (!$process.WaitForExit(90000)) {
            $process.Kill()
            $process.WaitForExit()
            throw "Timeout generating $File"
        }
        if ($process.ExitCode -ne 0 -or !(Test-Path -LiteralPath "$api\$File" -PathType Leaf)) {
            throw "Godot failed to generate $File"
        }
        if (Test-Path -LiteralPath $logFile) { Assert-BridgeLog $logFile '' }
        [IO.File]::Copy("$api\$File","$bridge\godot\$File")
    } finally { $process.Dispose() }
}

# Explicit test dependency set. A deleted or new dependency should fail here
# or in the control before any extension is loaded. Do not copy .godot.
$sources = @(
    'tools/test-map.ps1',
    'godot/battle_flow.gd','godot/battle_rules.gd','godot/map_ai.gd','godot/map_rules.gd','godot/shop_rules.gd','godot/mobilize_draft.gd',
    'godot/catalog.json','godot/map_catalog.json','godot/inspect_keywords.json'
)
foreach ($part in @('ai_formation','ai_marches','ai_policy','ai_search','ai_tree','ai_world',
    'battle_effects','battle_memory','board_state','card_effects','catalog','combat_rules','config',
    'equipment','game_state','market','movement_rules','order_rules','player_state','round_rules','shop_rules')) {
    $sources += "godot/map/$part.gd"
}
foreach ($test in @('map_ai_convergence_test','map_ai_frame_parity_test','map_ai_match_cost_test',
    'map_ai_speed_test','map_ai_tree_openings_test','map_balance_run','map_native_combat_test')) {
    $sources += "godot/tests/$test.gd"
}
$project = @'
config_version=5
[application]
config/name="Oasis Native Diagnostics"
config/features=PackedStringArray("4.6", "GL Compatibility")
'@

foreach ($folder in @($private,$runs)) {
    [void][IO.Directory]::CreateDirectory($folder)
    Assert-PlainBridgePath $folder
}
if (!$Zig) {
    $portable = "$private\compiler\zig-x86_64-windows-0.15.2\zig.exe"
    if (Test-Path -LiteralPath $portable -PathType Leaf) { $Zig = $portable }
    else { $Zig = (Get-Command zig.exe -CommandType Application | Select-Object -First 1).Source }
}
$Zig = (Resolve-Path -LiteralPath $Zig).Path
$Engine = (Resolve-Path -LiteralPath $Engine).Path
$engineHash = Get-BridgeDigest $Engine
if ($engineHash -ne '975BF1D254B989EE12B64DF4D07DA692A31175F72424BAA180F1078BFC0D71B0') {
    throw 'This ABI pilot requires the official Windows x86_64 Godot 4.6.2 editor executable.'
}
$zigVersion = & $Zig version
if ($LASTEXITCODE -ne 0 -or $zigVersion -ne '0.15.2') { throw 'Use Zig 0.15.2.' }
$gate = $null
$oldGlobal = $env:ZIG_GLOBAL_CACHE_DIR
$oldLocal = $env:ZIG_LOCAL_CACHE_DIR
Push-Location $repoRoot
try {
    foreach ($path in @('tools','tools/native-bridge','native','native/combat','godot','godot/map','godot/tests')) {
        Assert-PlainBridgePath "$repoRoot\$path"
    }
    if ((Test-Path -LiteralPath 'native/combat/catalog.hpp') -or (Test-Path -LiteralPath 'native/combat/godot')) {
        throw 'Local includes in native/combat could shadow the generated catalog or ABI.'
    }
    $gate = [IO.File]::Open("$private\test-map.lock",'OpenOrCreate','ReadWrite','None')
    New-Item -ItemType Directory -Path $run | Out-Null
    Write-Output "Native bridge diagnostics $run"
    $sourceHashes = [ordered]@{}
    foreach ($file in $sources + @('native/packed_bridge.hpp','native/combat/bridge.cpp','native/combat/resolver.hpp','native/combat/playback.hpp','tools/native-combat.cjs',
        'tools/ai-speed.cjs','tools/test-native-bridge.ps1','tools/native-bridge/prepare.cjs','tools/native-bridge/verify.cjs',
        'tools/native-bridge/native_projection.gd.in','tools/native-bridge/projected_combat.gd.in',
        'tools/native-bridge/bridge.gdextension.in','tools/native-bridge/map_ai_bridge_test.gd')) {
        $sourceHashes[$file] = Get-BridgeDigest "$repoRoot\$file"
    }
    foreach ($tree in @($base,$bridge)) {
        foreach ($dir in @('tools','godot/map','godot/tests')) { [void][IO.Directory]::CreateDirectory("$tree\$dir") }
        foreach ($file in $sources) {
            [IO.File]::Copy("$repoRoot\$file","$tree\$file")
            if ((Get-BridgeDigest "$tree\$file") -ne $sourceHashes[$file]) { throw "Snapshot mismatch $file" }
        }
        [IO.File]::WriteAllText("$tree\godot\project.godot",$project,$utf8)
    }
    [void][IO.Directory]::CreateDirectory($api)
    [IO.File]::WriteAllText("$api\project.godot",$project,$utf8)
    $corpus = "$bridge\oracle.jsonl"
    Invoke-BridgeCase $base 'oracle' 'map_native_combat_test' 'PASS: Wrote 224 Godot Map combat references\.' @(
        ('"--output=' + $corpus + '"'),'--seed=813697','--count=64','--repeats=1'
    )
    Export-BridgeHeader '--dump-gdextension-interface' 'gdextension_interface.h'
    Export-BridgeHeader '--dump-extension-api' 'extension_api.json'
    $prepareFlags = @()
    if ($Session) { $prepareFlags += '--session' }
    $generated = & $node tools/native-bridge/prepare.cjs $bridge $corpus @prepareFlags
    if ($LASTEXITCODE -ne 0) { throw 'Bridge staging failed' }
    $fingerprint = ($generated | ConvertFrom-Json).catalogSha60
    if ($fingerprint -notmatch '^0x[0-9a-f]{15}$') { throw 'Missing catalog fingerprint' }
    $env:ZIG_GLOBAL_CACHE_DIR = "$runs\zig-global"
    $env:ZIG_LOCAL_CACHE_DIR = "$runs\zig-local"
    foreach ($cache in @($env:ZIG_GLOBAL_CACHE_DIR,$env:ZIG_LOCAL_CACHE_DIR)) {
        [void][IO.Directory]::CreateDirectory($cache)
        Assert-PlainBridgePath $cache
    }
    $dll = "$bridge\godot\bridge.dll"
    if ($Session) {
        # Keep the Map runtime apart from the experimental combat substitution.
        # The unmodified base remains the reference for explicit player commands.
        if ($Match -or $Hard) { throw 'Use -Session alone' }
        $sessionRoot = "$run\session"
        Copy-Item -LiteralPath $base -Destination $sessionRoot -Recurse
        $game = "$sessionRoot\godot"
        [void][IO.Directory]::CreateDirectory("$game\.godot")
        $checks = @('view_test','host_test','client_test','manual_test','query_test','shift_test','rival_test')
        $scriptFiles = @('view','client','native_rules','rival','native_rules_test') + $checks
        $sessionHashes = [ordered]@{}
        foreach ($src in Get-ChildItem native -Recurse -File -Include '*.hpp','*.cpp','*.gd') {
            if ($src.Extension -eq '.gd' -and $src.BaseName -notin $scriptFiles) { continue }
            $sessionHashes[$src.FullName] = Get-BridgeDigest $src.FullName
        }
        foreach ($part in $scriptFiles) {
            $dest = if ($part.EndsWith('_test')) { "$game\tests" } else { $game }
            Copy-Item -LiteralPath "native/map/$part.gd" -Destination $dest
        }
        Copy-Item -LiteralPath "$private\native-map\match.trace" -Destination "$game\tests"
        $desc = [IO.File]::ReadAllText("$PSScriptRoot\native-bridge\bridge.gdextension.in").Replace('oasis_combat_init','oasis_map_init')
        [IO.File]::WriteAllText("$game\bridge.gdextension",$desc,$utf8)
        [IO.File]::WriteAllText("$game\.godot\extension_list.cfg","res://bridge.gdextension`n",$utf8)
        & $node tools/native-map-catalog.cjs "$bridge\map_catalog.hpp"
        if ($LASTEXITCODE -or (Get-BridgeDigest "$game\map_catalog.json") -ne (Get-BridgeDigest 'godot/map_catalog.json')) { throw 'Map catalog mismatch' }
        $combined = (Get-BridgeDigest "$bridge\catalog.hpp") + (Get-BridgeDigest "$bridge\map_catalog.hpp")
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $digest = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($combined))).Replace('-','') } finally { $sha.Dispose() }
        $identity = '0x'+$digest.Substring(0,15)
        $titles = (([IO.File]::ReadAllText("$game\map_catalog.json") | ConvertFrom-Json).cards.name | ConvertTo-Json -Compress)
        [IO.File]::WriteAllText("$game\identity.gd","extends RefCounted`nconst FINGERPRINT := $identity`nconst TITLES := $titles`n",$utf8)
        & $Zig c++ -std=c++17 -O3 -DNDEBUG -shared "-DOASIS_CATALOG_SHA60=$identity" -I $bridge native/map/bridge.cpp -o "$game\bridge.dll"
        if ($LASTEXITCODE) { throw 'Map bridge compilation failed' }
        foreach ($test in $checks) {
            Invoke-BridgeCase $sessionRoot $test $test 'PASS '
        }
        foreach ($file in $sessionHashes.Keys) {
            if ((Get-BridgeDigest $file) -ne $sessionHashes[$file]) { throw "Native source drift: $file" }
        }
        foreach ($file in $sourceHashes.Keys) {
            if ((Get-BridgeDigest $file) -ne $sourceHashes[$file]) { throw "Source drift: $file" }
        }
        $manifest = [ordered]@{engine=$engineHash;compiler=(Get-BridgeDigest $Zig);catalog=$identity;
            dll=(Get-BridgeDigest "$game\bridge.dll");reference=(Get-BridgeDigest "$game\tests\match.trace");
            sources=$sourceHashes;native=$sessionHashes;checks=$checks}
        [IO.File]::WriteAllText("$run\session.json",($manifest | ConvertTo-Json -Depth 5),$utf8)
        Write-Output "PASS private session and player command checks $identity"
        return
    }
    & $Zig c++ -std=c++17 -O3 -DNDEBUG -shared "-DOASIS_CATALOG_SHA60=$fingerprint" -I $bridge native/combat/bridge.cpp -o $dll
    if ($LASTEXITCODE -ne 0) { throw 'Bridge compilation failed' }
    $staged = [ordered]@{}
    foreach ($file in @('oracle.jsonl','oracle.jsonl.catalog.json','catalog.hpp','godot/bridge.dll',
        'godot/gdextension_interface.h','godot/extension_api.json','godot/bridge.gdextension',
        'godot/.godot/extension_list.cfg','godot/project.godot','godot/map/native_projection.gd',
        'godot/map/combat_rules.gd','godot/tests/map_ai_bridge_test.gd','godot/tests/map_ai_frame_parity_test.gd',
        'godot/tests/map_ai_tree_openings_test.gd','godot/tests/map_ai_match_cost_test.gd')) {
        $staged[$file] = Get-BridgeDigest "$bridge\$file"
    }
    $manifest = [ordered]@{engine=$engineHash; zig=$zigVersion; compiler=(Get-BridgeDigest $Zig);
        catalogSha60=$fingerprint; sources=$sourceHashes; staged=$staged; hard=[bool]$Hard; match=[bool]$Match}
    [IO.File]::WriteAllText("$run\manifest.json",($manifest | ConvertTo-Json -Depth 5),$utf8)

    Invoke-BridgeCase $bridge 'abi' 'map_ai_bridge_test' 'MATCHED 8\r?$' @('--smoke')
    Invoke-BridgeCase $bridge 'check' 'map_ai_bridge_test' 'MATCHED 1168\r?$'
    Invoke-BridgeCase $bridge 'frame' 'map_ai_frame_parity_test' 'PASS: projected and recorded combat parity' @('--shadow-check')
    $opening = 'map_ai_tree_openings_test'
    $passed = 'PASS opening decision workload'
    Invoke-BridgeCase $base 'before-first' $opening $passed @('--cost-only','--tree')
    Invoke-BridgeCase $bridge 'shadow' $opening $passed @('--cost-only','--tree','--shadow-check')
    Invoke-BridgeCase $bridge 'after-first' $opening $passed @('--cost-only','--tree')
    $flags = @()
    if ($Hard) {
        Invoke-BridgeCase $base 'hard-first' $opening $passed @('--cost-only')
        Invoke-BridgeCase $bridge 'native-hard-first' $opening $passed @('--cost-only')
        $flags += '--hard'
    }
    if ($Match) {
        $matchTest = 'map_ai_match_cost_test'
        $matchPass = 'PASS development match cost and search coverage'
        Invoke-BridgeCase $base 'before-full' $matchTest $matchPass @('--seat0=tree','--seat1=tree')
        Invoke-BridgeCase $bridge 'native-full' $matchTest $matchPass @('--seat0=tree','--seat1=tree')
        $flags += '--match'
    }
    foreach ($file in $sourceHashes.Keys) {
        if ((Get-BridgeDigest "$repoRoot\$file") -ne $sourceHashes[$file]) { throw "Source drift: $file" }
    }
    foreach ($file in $sources) {
        if ((Get-BridgeDigest "$base\$file") -ne $sourceHashes[$file]) { throw "Control drift: $file" }
        if (!$staged.Contains($file) -and (Get-BridgeDigest "$bridge\$file") -ne $sourceHashes[$file]) {
            throw "Staged source drift: $file"
        }
    }
    foreach ($file in $staged.Keys) {
        if ((Get-BridgeDigest "$bridge\$file") -ne $staged[$file]) { throw "Bridge drift: $file" }
    }
    & $node tools/native-bridge/verify.cjs $run @flags
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath "$run\result.json" -PathType Leaf)) { throw 'Bridge verification failed' }
} finally {
    if ($gate) { $gate.Dispose() }
    $env:ZIG_GLOBAL_CACHE_DIR = $oldGlobal
    $env:ZIG_LOCAL_CACHE_DIR = $oldLocal
    Pop-Location
}
