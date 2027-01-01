# Two development seeds only. Repetition is for throughput, never win rate.
param([ValidateRange(1,8)][int]$Workers=4,[ValidateRange(1,8)][int]$Pairs=4)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$run = Join-Path $repo '.playtest\native-map'
$binary = Join-Path $run 'match.exe'
$seeds = @(538733,531407)
$cases = @(
    @{Trace="$run\match.trace"; Summary='222 decisions 1212 branches'}
    @{Trace="$run\531407-match.trace"; Summary='168 decisions 825 branches'}
)
$digests = [ordered]@{}
foreach ($file in @($binary,$cases[0].Trace,$cases[1].Trace)) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $file" }
    $digests[$file] = (Get-FileHash -LiteralPath $file).Hash
}
$dir = Join-Path $run ('throughput-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
$live = @{}
$rows = @()
$count = 2*$Pairs
$index = 0
$timer = [Diagnostics.Stopwatch]::StartNew()
try {
    while ($rows.Count -lt $count) {
        while ($index -lt $count -and $live.Count -lt $Workers) {
            $case = $index%2
            $argsForRun = @(('"'+$cases[$case].Trace+'"'),$seeds[$case])
            $proc = Start-Process -FilePath $binary -WindowStyle Hidden -PassThru -ArgumentList $argsForRun -RedirectStandardOutput "$dir\$index.out" -RedirectStandardError "$dir\$index.err"
            $live[$index] = $proc
            $index++
        }
        foreach ($i in @($live.Keys)) {
            $child = $live[$i]
            if (!$child.HasExited) {continue}
            $child.WaitForExit()
            $out = [IO.File]::ReadAllText("$dir\$i.out")
            $expected = 'PASS autonomous match '+$cases[$i%2].Summary
            if ($child.ExitCode -ne 0 -or !$out.Contains($expected) -or $out -notmatch 'NATIVE seed (\d+) seconds ([\d.]+)' -or [int]$Matches[1] -ne $seeds[$i%2]) {
                throw "Unverified game $i. See $dir"
            }
            $rows += [ordered]@{seed=$seeds[$i%2];seconds=[double]$Matches[2];cpu=$child.TotalProcessorTime.TotalSeconds}
            $child.Dispose()
            $live.Remove($i)
        }
        if ($timer.Elapsed.TotalSeconds -gt 600) {throw 'Throughput check timeout'}
        if ($live.Count) {Start-Sleep -Milliseconds 20}
    }
} finally {
    foreach ($child in $live.Values) {
        if (!$child.HasExited) {$child.Kill(); $child.WaitForExit()}
        $child.Dispose()
    }
}
$timer.Stop()
foreach ($file in $digests.Keys) {
    if ((Get-FileHash -LiteralPath $file).Hash -ne $digests[$file]) {throw "Changed during measurement: $file"}
}
$seconds = $timer.Elapsed.TotalSeconds
$result = [ordered]@{workers=$Workers;games=$count;uniqueSeeds=2;wall=$seconds;secondsPerCompletion=$seconds/$count;
    hashes=$digests;records=$rows}
$result | ConvertTo-Json -Depth 4 | Set-Content "$dir\result.json" -Encoding utf8
Write-Output "PASS $count games on $Workers workers in $seconds s, $($seconds/$count) s/completion. $dir"
