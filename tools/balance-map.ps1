[CmdletBinding()]
param(
    [switch]$Interactive,
    [ValidateSet("easy","normal","hard")][string]$A = "normal",
    [ValidateSet("easy","normal","hard")][string]$B = "easy",
    [ValidateRange(1,10000)][int]$Pairs = 1,
    [ValidateRange(1,2000000000)][int]$Seed = 1,
    [ValidateSet(8,10,12)][int]$Goal = 10,
    [ValidateSet(1,2,4)][int]$Budget = 1,
    [ValidateSet(1,2,4)][int]$OtherBudget = $Budget,
    [switch]$UniqueOnly,
    [string]$Engine = "$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe"
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if ($Interactive) {
    Write-Host "Oasis Map balance lab    |    Silent CPU simulations"
    Write-Host "Enter accepts each default. One seed plays both seat orders."
    Write-Host "Equal levels replay the same game as a determinism check. Hard is slower."
    foreach ($key in 'A','B','Goal','Pairs','Seed') {
        $prompt = @{A='Bot A (easy/normal/hard)';B='Bot B (easy/normal/hard)';Goal='Victory points (8/10/12)';Pairs='Seed pairs (2 games each)';Seed='First seed'}[$key]
        $value = Read-Host "$prompt [$(Get-Variable -Name $key -ValueOnly)]"
        if ($value.Trim()) { Set-Variable -Name $key -Value $value.Trim() }
    }
}
$A = $A.ToLowerInvariant()
$B = $B.ToLowerInvariant()
$same = $A -eq $B -and $Budget -eq $OtherBudget
if ($UniqueOnly -and !$same) { throw 'Single games require identical agents and budgets' }
$runs = if ($UniqueOnly) { 1 } else { 2 }
$folder = Join-Path $repo ('.playtest\balance\' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + "-$A-$B")
New-Item -ItemType Directory -Path $folder | Out-Null
Write-Host "Results in $folder"
$timer = [Diagnostics.Stopwatch]::StartNew()
$source = Join-Path $repo 'godot'
function Get-BalanceManifest {
    # Enumerate again on every check so an added dependency is visible too.
    $files = @(Get-ChildItem -LiteralPath $source -File)
    $files += Get-ChildItem -LiteralPath "$source\map" -File -Recurse
    $paths = @($files | Where-Object Extension -in '.gd','.json','.csv','.tres','.res' | ForEach-Object FullName)
    $paths += @("$source\project.godot","$source\tests\map_balance_run.gd","$PSScriptRoot\test-map.ps1","$PSScriptRoot\balance-map.ps1")
    foreach ($file in ($paths | Sort-Object)) {
        "$( (Get-FileHash -LiteralPath $file).Hash )  $($file.Substring($repo.Length+1))"
    }
}
function Assert-BalanceManifest {
    if (((Get-BalanceManifest) -join [Environment]::NewLine) -cne $baseline) { throw "Source drift at seed $current. Start a new run." }
}
# Keep the engine readable by Godot and prevent replacement during the run.
$engineHandle = [IO.File]::Open($Engine,'Open','Read','Read')
try {
    $manifest = Get-BalanceManifest
    $baseline = $manifest -join [Environment]::NewLine
    @("$((Get-FileHash -InputStream $engineHandle).Hash)  Godot engine") + $manifest | Set-Content -Encoding UTF8 "$folder\sources.txt"
    $matches = 0
    $winsA = 0
    $firstWins = 0
    $totalRounds = 0
    $byField = @{}
    $log = Join-Path $repo '.playtest\automated-map_balance_run.log'
    for ($i=0; $i -lt $Pairs; $i++) {
        $current = $Seed+$i
        Write-Host "Pair $($i+1)/$Pairs   Seed $current   $A vs $B   $Goal VP"
        $flags = @("--seed=$current","--pairs=1","--goal=$Goal","--a=$A","--b=$B","--budget=$Budget","--other-budget=$OtherBudget","--games=$runs")
        Assert-BalanceManifest
        try {
            & "$PSScriptRoot\test-map.ps1" -Engine $Engine -FixedStep -Script 'res://tests/map_balance_run.gd' -UserArgs $flags -TimeoutSeconds 600 | Out-Null
        } catch {
            if (Test-Path $log) { Copy-Item -LiteralPath $log -Destination "$folder\failed-$current.log" }
            throw
        }
        Assert-BalanceManifest
        $lines = @(Get-Content -Encoding UTF8 -LiteralPath $log | Where-Object { $_.StartsWith('OASIS_BALANCE ') } | ForEach-Object { $_.Substring(14) })
        if ($lines.Count -ne $runs) { throw "Incomplete run for seed $current" }
        if (Select-String -LiteralPath $log -Pattern 'Invalid search action' -Quiet) { throw "Invalid branch at seed $current" }
        $games = @($lines | ForEach-Object { $_ | ConvertFrom-Json })
        if ($runs -eq 2 -and ($games[0].fields -join '|') -ne ($games[1].fields -join '|')) { throw 'Mismatched battlefield deal' }
        for ($j=0;$j -lt $runs;$j++) {
            $g = $games[$j]
            if ($g.budgets[$j] -ne $Budget -or $g.budgets[1-$j] -ne $OtherBudget) { throw 'Wrong search budget' }
            if ($g.error -or $g.winner -notin 0,1 -or $g.seed -ne $current -or $g.swap -ne [bool]$j -or $g.seats[$j] -ne $A -or $g.seats[1-$j] -ne $B -or $g.goal -ne $Goal) { throw "Unexpected game record at $current" }
            if (!$g.actions.Count) { throw "Missing action trace at $current" }
        }
        if ($same -and !$UniqueOnly) {
            # Godot emits sorted dictionary keys. Compare every field except seat-swap metadata.
            $games[1].swap = $false
            if ((ConvertTo-Json -InputObject $games[0] -Compress -Depth 100) -cne (ConvertTo-Json -InputObject $games[1] -Compress -Depth 100)) {
                Copy-Item -LiteralPath $log -Destination "$folder\failed-$current.log"
                throw "Replay mismatch at seed $current"
            }
        }
        $count = if ($same) { 1 } else { 2 }
        for ($j=0; $j -lt $count; $j++) {
            $g = $games[$j]
            $winsA += [int]($g.winner -eq $j)
            $firstWins += [int]($g.winner -eq 0)
            $totalRounds += $g.rounds
            $matches++
            for ($slot=0; $slot -lt 3; $slot++) {
                $title = $g.fields[$slot]
                $key = "$title/$slot"
                if (!$byField.ContainsKey($key)) {
                    $byField[$key] = [pscustomobject]@{
                        Field=$title; Position=@('Left','Middle','Right')[$slot]
                        Games=0; Rounds=0; FirstVP=0; SecondVP=0; UnclaimedRounds=0; Battles=0
                    }
                }
                $record = $byField[$key]
                $record.Games++
                $record.Rounds += $g.rounds
                $record.Battles += @($g.battles | Where-Object at -eq $slot).Count
                foreach ($round in $g.scoring) {
                    $award = $round.fields[$slot]
                    if ($award.at -ne $slot) { throw 'Unexpected scoring order' }
                    if ($award.seat -eq 0) { $record.FirstVP += $award.points }
                    elseif ($award.seat -eq 1) { $record.SecondVP += $award.points }
                    else { $record.UnclaimedRounds++ }
                }
            }
            [pscustomobject]@{Seed=$g.seed;First=$g.seats[0];Second=$g.seats[1];FirstVP=$g.scores[0];SecondVP=$g.scores[1];Winner=$g.seats[$g.winner];Seat=$g.winner+1;Rounds=$g.rounds;Goal=$Goal;Left=$g.fields[0];Middle=$g.fields[1];Right=$g.fields[2];Draft=($g.draft.card -join ' / ');Battles=$g.battles.Count} | Export-Csv -Path "$folder\games.csv" -NoTypeInformation -Encoding UTF8 -Append
        }
        if (!$UniqueOnly) { [IO.File]::AppendAllLines("$folder\pairs.jsonl",[string[]]$lines,[Text.UTF8Encoding]::new($false)) }
        [IO.File]::AppendAllLines("$folder\matches.jsonl",[string[]]$lines[0..($count-1)],[Text.UTF8Encoding]::new($false))
        $byField.Values | Sort-Object Field,Position | Export-Csv -Path "$folder\fields.csv" -Encoding UTF8 -NoTypeInformation
        $summary = @(
            "Map | $Goal VP | $matches games | $($i+1) unique seeds | Seed range $Seed to $current"
            "Search budgets $Budget vs $OtherBudget"
            if ($UniqueOnly) { "Both bots $A. One execution per seed." }
            elseif ($same) { "Both bots $A. $($i+1) matching replays excluded from aggregates." }
            else { "A ($A) wins $winsA | B ($B) wins $($matches-$winsA)" }
            "First seat wins $firstWins | Second seat wins $($matches-$firstWins)"
            "Average rounds $([Math]::Round($totalRounds/$matches,2)) | Elapsed $([Math]::Round($timer.Elapsed.TotalSeconds,1)) seconds"
        )
        $summary | Set-Content -Encoding UTF8 "$folder\summary.txt"
        $summary | Write-Host
    }
} finally { $engineHandle.Dispose() }
