param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9-]+$')][string]$Run)
$ErrorActionPreference='Stop'
$local=Join-Path $PSScriptRoot '../.playtest'
$root=Join-Path $local $Run
$lock=[IO.File]::Open((Join-Path $local 'test-map.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $manifest=Get-Content (Join-Path $root 'manifest.json') -Raw|ConvertFrom-Json
    foreach($entry in $manifest.hashes.PSObject.Properties){
        if((Get-FileHash -LiteralPath (Join-Path $root $entry.Name)).Hash -ne $entry.Value){throw "Changed pilot source $($entry.Name)"}
    }
    foreach($id in @('smoke','910031','910032','910033')){
        $log=Join-Path $root ".playtest/automated-pilot_$id.log"
        $checkpoint=Join-Path $root "$id.json"
        $resume=($id -ne 'smoke' -and (Test-Path $checkpoint))
        if(!$resume){ & (Join-Path $root 'tools/test-map.ps1') -FixedStep -Script "res://tests/pilot_$id.gd" -TimeoutSeconds 10800 |Out-Null }
        if(Select-String -LiteralPath $log -Pattern 'Invalid search action|Illegal sampled response|SCRIPT ERROR|^FAIL|Program crashed'){throw "Invalid run in $log"}
        if($id -eq 'smoke'){
            if(!(Select-String -LiteralPath $log -Pattern '^PASS isolated Hard pair smoke')){throw 'Control AI smoke failed'}
            Write-Output 'Both versions passed the isolated tactical smoke test'
            continue
        }
        $pair=@(Get-Content $log|Where-Object {$_ -like 'OASIS_BALANCE *'}|ForEach-Object {$_.Substring(14)|ConvertFrom-Json})
        if($pair.Count -ne 2){throw "Missing result in $log"}
        for($i=0;$i -lt 2;$i++){
            $game=$pair[$i]
            if($game.seed -ne [int]$id -or $game.swap -ne [bool]$i -or $game.seats[$i] -ne 'adaptive' -or $game.seats[1-$i] -ne 'previous' -or $game.goal -ne 10 -or $game.winner -notin @(0,1) -or $game.error -or $game.scores[$game.winner] -lt 10 -or $game.scores[$game.winner] -le $game.scores[1-$game.winner]){throw "Invalid result in $log"}
        }
        if(($pair[0].fields -join ',') -ne ($pair[1].fields -join ',')){throw 'Different opening fields'}
        $encoded=ConvertTo-Json -InputObject $pair -Depth 14 -Compress
        if($resume){
            if((Get-Content $checkpoint -Raw).Trim() -ne $encoded){throw "Checkpoint disagrees with original log $id"}
        }else{ $encoded | Set-Content -LiteralPath $checkpoint -Encoding UTF8 }
        Write-Output "Verified seed $id, winners $($pair[0].winner) $($pair[1].winner)"
    }
} finally {$lock.Dispose()}
