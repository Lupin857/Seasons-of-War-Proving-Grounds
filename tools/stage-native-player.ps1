# Stage only. No editor, export, game launch or modification of live files.
# Use the latest completed -Session bundle as one immutable runtime version.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$private = Join-Path $repo '.playtest'
$runs = Join-Path $private 'native-bridge'
$players = Join-Path $private 'native-player'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Assert-PlayerPath([string]$Path) {
    if ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing linked path $Path"
    }
}

function Get-PlayerHash([string]$Path) {
    Assert-PlayerPath $Path
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Assert-PlayerHash([string]$Path, [string]$Expected) {
    if ($Expected -notmatch '^[0-9a-f]{64}$' -or (Get-PlayerHash $Path) -ne $Expected) {
        throw "Session mismatch $Path. Rebuild with tools/test-native-bridge.ps1 -Session."
    }
}

function Copy-PlayerTree([string]$From, [string]$To, [string]$Relative) {
    Assert-PlayerPath $From
    [void][IO.Directory]::CreateDirectory($To)
    Assert-PlayerPath $To
    foreach ($path in [IO.Directory]::EnumerateFileSystemEntries($From)) {
        $leaf = [IO.Path]::GetFileName($path)
        if ($leaf -in @('.playtest','.git','export_credentials.cfg')) { continue }
        # Exclude editor history and old export caches, retain the imported assets.
        if ($Relative -eq '.godot/' -and $leaf -notin @('imported','.gdignore','global_script_class_cache.cfg','uid_cache.bin')) { continue }
        Assert-PlayerPath $path
        $target = Join-Path $To $leaf
        if ([IO.Directory]::Exists($path)) {
            Copy-PlayerTree $path $target ($Relative + $leaf + '/')
        } else {
            if ($leaf -match '\.(gdextension|dll|pck|trace|log)$') { throw "Unexpected project file $path" }
            [IO.File]::Copy($path,$target)
        }
    }
}

foreach ($path in @($repo,$private,$runs,"$repo\godot","$repo\godot\.godot","$repo\godot\.godot\imported","$repo\tools","$repo\tools\native-bridge")) {
    Assert-PlayerPath $path
}
$latest = Get-ChildItem -LiteralPath $runs -Directory -Filter 'run-*' | ForEach-Object {
    Assert-PlayerPath $_.FullName
    $candidate = Join-Path $_.FullName 'session.json'
    if ([IO.File]::Exists($candidate)) { Get-Item -LiteralPath $candidate }
} | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
if (!$latest) { throw 'No completed native session. Run tools/test-native-bridge.ps1 -Session first.' }
$manifestHash = Get-PlayerHash $latest.FullName
$manifest = [IO.File]::ReadAllText($latest.FullName) | ConvertFrom-Json
$run = $latest.DirectoryName
$bundle = "$run\session\godot"
foreach ($path in @("$run\session",$bundle,"$bundle\tests","$run\bridge")) { Assert-PlayerPath $path }
$checks = @('view_test','host_test','client_test','manual_test','query_test','shift_test','rival_test')
foreach ($test in $checks) {
    $log = "$run\$test.log"
    Assert-PlayerPath $log
    $text = [IO.File]::ReadAllText($log)
    if ($test -notin $manifest.checks -or $text -notmatch '(?m)^PASS ' -or $text -match '(?m)^FAIL|SCRIPT ERROR|SHADER ERROR|Program crashed') {
        throw "Unverified native session check $test"
    }
}
Assert-PlayerHash "$bundle\tests\match.trace" $manifest.reference
Assert-PlayerHash "$bundle\bridge.dll" $manifest.dll
$combined = (Get-PlayerHash "$run\bridge\catalog.hpp") + (Get-PlayerHash "$run\bridge\map_catalog.hpp")
$sha = [Security.Cryptography.SHA256]::Create()
try { $hex = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($combined))).Replace('-','') }
finally { $sha.Dispose() }
$identity = '0x' + $hex.Substring(0,15)
if ($identity -cne $manifest.catalog) { throw 'Catalog identity mismatch' }
$template = "$repo\tools\native-bridge\bridge.gdextension.in"
Assert-PlayerHash $template $manifest.sources.'tools/native-bridge/bridge.gdextension.in'
$descriptor = [IO.File]::ReadAllText($template).Replace('oasis_combat_init','oasis_map_init')
Assert-PlayerPath "$bundle\bridge.gdextension"
if ([IO.File]::ReadAllText("$bundle\bridge.gdextension") -cne $descriptor) { throw 'Unexpected native descriptor' }
Assert-PlayerHash "$bundle\map_catalog.json" $manifest.sources.'godot/map_catalog.json'
$titles = (([IO.File]::ReadAllText("$bundle\map_catalog.json") | ConvertFrom-Json).cards.name | ConvertTo-Json -Compress)
$expected = "extends RefCounted`nconst FINGERPRINT := $identity`nconst TITLES := $titles`n"
Assert-PlayerPath "$bundle\identity.gd"
if ([IO.File]::ReadAllText("$bundle\identity.gd") -cne $expected) { throw 'Unexpected native identity script' }
$runtime = [ordered]@{'bridge.dll'=$manifest.dll}
foreach ($part in @('client','view','native_rules','rival','native_rules_test') + $checks) {
    $key = "$repo\native\map\$part.gd"
    $digest = $manifest.native.PSObject.Properties[$key].Value
    $script = if ($part.EndsWith('_test')) { "tests\$part.gd" } else { "$part.gd" }
    Assert-PlayerHash "$bundle\$script" $digest
    if (!$part.EndsWith('_test')) { $runtime[$script] = $digest }
}

# Check both directions, including added headers that could shadow generated ones.
function Assert-PlayerSources {
    foreach ($path in @("$repo\native","$repo\native\ai","$repo\native\map","$repo\native\combat")) {
        Assert-PlayerPath $path
        foreach ($header in [IO.Directory]::EnumerateFiles($path,'*.hpp')) {
            if (!$manifest.native.PSObject.Properties[$header]) { throw "Unverified header $header" }
        }
    }
    foreach ($item in $manifest.native.PSObject.Properties) {
        if ($item.Name -notmatch ('^' + [regex]::Escape("$repo\native\") + '(?:(?:map|ai|combat)\\)?[\w.-]+\.(?:gd|hpp|cpp)$')) {
            throw 'Unexpected native manifest path'
        }
        Assert-PlayerHash $item.Name $item.Value
    }
}
Assert-PlayerSources

[void][IO.Directory]::CreateDirectory($players)
Assert-PlayerPath $players
$stage = Join-Path $players ('run-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
$game = "$stage\godot"
Copy-PlayerTree "$repo\godot" $game ''
[void][IO.Directory]::CreateDirectory("$stage\tools")
[IO.File]::Copy("$repo\tools\test-map.ps1","$stage\tools\test-map.ps1")
foreach ($item in $manifest.sources.PSObject.Properties) {
    if ($item.Name -match '^godot/(?:map/|tests/)?[\w.-]+$' -or $item.Name -eq 'tools/test-map.ps1') {
        Assert-PlayerHash (Join-Path $stage $item.Name) $item.Value
    }
}
foreach ($leaf in $runtime.Keys) {
    [IO.File]::Copy("$bundle\$leaf","$game\$leaf")
    Assert-PlayerHash "$game\$leaf" $runtime[$leaf]
}
foreach ($file in @('identity.gd','bridge.gdextension')) {
    if ([IO.File]::Exists("$game\$file")) { throw "Runtime name collision $file" }
}
[IO.File]::WriteAllText("$game\identity.gd",$expected,$utf8)
[IO.File]::WriteAllText("$game\bridge.gdextension",$descriptor,$utf8)
[IO.File]::WriteAllText("$game\.godot\extension_list.cfg","res://bridge.gdextension`n",$utf8)
$screenHash = Get-PlayerHash "$repo\godot\map_screen.gd"
Assert-PlayerHash "$game\map_screen.gd" $screenHash
$patch = "$repo\tools\native-bridge\player.patch"
$patchHash = Get-PlayerHash $patch
$relative = '.playtest/native-player/'+(Split-Path -Leaf $stage)
if ($relative -notmatch '^\.playtest/native-player/run-[a-f0-9]{32}$') { throw 'Unexpected stage' }
& git -C $repo apply --directory=$relative tools/native-bridge/player.patch
if ($LASTEXITCODE) { throw 'Staged screen patch no longer applies' }
Assert-PlayerHash $patch $patchHash
$inputs = [ordered]@{}
foreach ($leaf in 'map_screen.gd','map_lab/sandbox_session.gd','project.godot','export_presets.cfg','bridge.gdextension','identity.gd') {
    $inputs[$leaf] = Get-PlayerHash "$game\$leaf"
}
Assert-PlayerHash $latest.FullName $manifestHash
Assert-PlayerSources
$record = [ordered]@{root=$stage;project=$game;session=$latest.FullName;manifest=$manifestHash;
    catalog=$identity;runtime=$runtime;screen=$screenHash;patch=$patchHash;inputs=$inputs}
[IO.File]::WriteAllText("$stage\stage.json",($record | ConvertTo-Json -Depth 4),$utf8)
[pscustomobject]$record
