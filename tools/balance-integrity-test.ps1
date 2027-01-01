# The fixture replaces test-map.ps1 with a log writer. No Godot process starts.
$ErrorActionPreference='Stop'
$root = Join-Path (Split-Path -Parent $PSScriptRoot) ('.playtest\integrity-test-' + [guid]::NewGuid())
$failed = @()
foreach ($case in 'equal','mixed','diverge','drift','added','removed','between','single','budgets','invalid') {
    $dir = Join-Path $root $case
    New-Item -ItemType Directory -Path "$dir\tools","$dir\godot\tests","$dir\godot\map" -Force | Out-Null
    Copy-Item -LiteralPath "$PSScriptRoot\balance-map.ps1" -Destination "$dir\tools"
    foreach ($file in 'project.godot','map\ai_world.gd','tests\map_balance_run.gd','map_catalog.json') {
        Set-Content -LiteralPath "$dir\godot\$file" -Value 'fixture'
    }
    @'
param($Script,$UserArgs,$TimeoutSeconds,[switch]$FixedStep,$Engine)
$base = Split-Path -Parent $PSScriptRoot
$scenario = Split-Path -Leaf $base
$number = [int]($UserArgs[0].Split('=')[1])
$levels = @($UserArgs[3].Split('=')[1],$UserArgs[4].Split('=')[1])
$budgets = @([int]$UserArgs[5].Split('=')[1],[int]$UserArgs[6].Split('=')[1])
if ($scenario -eq 'drift') { Set-Content "$base\godot\map_catalog.json" 'changed' }
if ($scenario -eq 'added') { Set-Content "$base\godot\map\added.gd" 'new' }
if ($scenario -eq 'removed') { Remove-Item -LiteralPath "$base\godot\map\ai_world.gd" }
if ($scenario -eq 'between' -and $number -eq 2) { Set-Content "$base\godot\map\ai_world.gd" 'changed' }
$records = foreach ($swap in $false,$true) {
    if ($swap -and $UserArgs[7] -eq '--games=1') { break }
    if ($swap) { [array]::Reverse($levels); [array]::Reverse($budgets) }
    if ($scenario -eq 'invalid') { $budgets[0]=99 }
    $move = [int]($swap -and $scenario -in 'diverge','mixed')
    $row = [ordered]@{seed=$number;swap=$swap;seats=$levels;goal=10;rounds=1;winner=0;error='';scores=@(10,0)
        budgets=$budgets;fields=@('a','b','c');battles=@();draft=@(@{card='X'});orders=@();purchases=@()
        scoring=@(@{fields=@(0..2|ForEach-Object {@{at=$_;seat=0;points=1}})})
        actions=@(@{round=1;seat=0;action=@('move',@($move))})}
    'OASIS_BALANCE ' + ($row | ConvertTo-Json -Compress -Depth 16)
}
$records | Set-Content -Encoding utf8 "$base\.playtest\automated-map_balance_run.log"
'@ | Set-Content -LiteralPath "$dir\tools\test-map.ps1"
    $opponent = if ($case -eq 'mixed') {'normal'} else {'easy'}
    $count = if ($case -in 'equal','mixed') {6} elseif ($case -eq 'between') {2} else {1}
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $reason = ''
    try {
        $other = if ($case -eq 'budgets') {4} else {2}
        & "$dir\tools\balance-map.ps1" -Engine "$dir\godot\project.godot" -A EASY -B $opponent -Pairs $count -Budget 2 -OtherBudget $other -UniqueOnly:($case -eq 'single') 6>$null
    } catch { $reason=$_.Exception.Message }
    $timer.Stop()
    $folder = (Get-ChildItem "$dir\.playtest\balance" -Directory)[0].FullName
    $games = if (Test-Path "$folder\games.csv") {@(Import-Csv "$folder\games.csv").Count} else {0}
    $ok = switch ($case) {
        'invalid' { $reason -match 'Wrong search budget' -and $games -eq 0 }
        'single' { !$reason -and $games -eq 1 -and !(Test-Path "$folder\pairs.jsonl") -and @(Get-Content "$folder\matches.jsonl").Count -eq 1 }
        'diverge' { $reason -match 'Replay mismatch' -and $games -eq 0 }
        'between' { $reason -match 'Source drift' -and $games -eq 1 }
        {$_ -in 'added','removed','drift'} { $reason -match 'Source drift' -and $games -eq 0 }
        default {
            $expected = if ($case -eq 'equal') {$count} else {2*$count}
            !$reason -and $games -eq $expected -and
                @(Get-Content "$folder\matches.jsonl").Count -eq $expected -and
                @((Import-Csv "$folder\fields.csv") | Where-Object Games -ne $expected).Count -eq 0 -and
                (Get-Content "$folder\summary.txt" -Raw) -match "First seat wins $expected " -and
                (Get-Content "$folder\summary.txt" -Raw) -match "$count unique seeds" -and
                @(Get-Content "$folder\pairs.jsonl").Count -eq (2*$count)
        }
    }
    if (!$ok) { $failed += $case }
    Write-Output "$case ok=$ok games=$games ms=$($timer.ElapsedMilliseconds) $reason"
}
if ($failed) { throw "Failed fixtures $failed" }
