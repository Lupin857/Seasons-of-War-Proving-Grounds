# Private release check. Never runs or overwrites the designer's executable.
param([switch]$CleanPlayer)
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
Push-Location $repo
try {
$stage = & "$PSScriptRoot\stage-native-player.ps1"
$s=$stage.root
$p=$stage.project
New-Item -Type Directory -Force "$s\.playtest" | Out-Null
$utf8=[Text.UTF8Encoding]::new($false)
if ($CleanPlayer) {
    if ((Get-FileHash "$p\project.godot").Hash -ne (Get-FileHash "$repo\godot\project.godot").Hash -or
        (Get-ChildItem "$p\package_*.gd") -or (Select-String -Path "$p\project.godot" -Pattern 'NativePackageCheck')) { throw 'Unexpected test assets or settings' }
} else {
Copy-Item tools/native-bridge/package_smoke.gd.in "$p\package_smoke.gd"
Copy-Item tools/native-bridge/package_visibility.gd.in "$p\package_visibility.gd"
$cfg=[io.file]::ReadAllText("$p\project.godot")
$cfg=$cfg.Replace('Oasis - The Bazaar','Oasis - Native Diagnostic').Replace('Oasis - Map Playtest','Oasis - Native Diagnostic')
[io.file]::WriteAllText("$p\project.godot",$cfg,$utf8)
if (!$cfg.Contains('NativePackageCheck=')) { [io.file]::AppendAllText("$p\project.godot",([Environment]::NewLine+'[autoload]'+[Environment]::NewLine+'NativePackageCheck="*res://package_smoke.gd"'+[Environment]::NewLine),$utf8) }
}
$portable="$s\editor"
$t="$portable\editor_data\export_templates\4.6.2.stable"
New-Item -Type Directory -Force $t|Out-Null
if (!(Test-Path "$portable\godot.exe")) {Copy-Item "$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe" "$portable\godot.exe";Copy-Item "$env:APPDATA\Godot\export_templates\4.6.2.stable\windows_release_x86_64.exe" $t;New-Item "$portable\_sc_" -Type File|Out-Null}
$run=[io.file]::ReadAllText("$s\tools\test-map.ps1")
$run=$run -replace '(?m)^\s*\$options = @.*--path.*$',('    $options = @(''--audio-driver'',''Dummy'',''--log-file'',(''"'' + $log + ''"''))')
$run=$run -replace '(?m)^\s*\$options \+= @.*--script.*$',('    $options += @(''--'',''--native-package-check'')')
if ($run.Contains("--path") -or $run.Contains("--script") -or !$run.Contains("--native-package-check")) {throw 'Unexpected test-map launcher'}
[io.file]::WriteAllText("$s\tools\test-map.ps1",$run,$utf8)
if ($CleanPlayer) {
    $run=$run.Replace("@('--','--native-package-check')","@('--verbose','--quit-after','300')")
    if (!$run.Contains('--quit-after')) { throw 'Unexpected diagnostic launcher' }
    [io.file]::WriteAllText("$s\tools\test-map.ps1",$run,$utf8)
}
$engine="$portable\godot.exe"
$binary="$s\.playtest\Oasis-Native.exe"
$log="$s\.playtest\export.log"
if (!('OasisTestErrors' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class OasisTestErrors {
    [DllImport("kernel32.dll")] public static extern uint GetErrorMode();
    [DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);
}
'@
}
$gate=[IO.File]::Open("$PWD\.playtest\test-map.lock",'OpenOrCreate','ReadWrite','None')
try {
    $mode=[OasisTestErrors]::GetErrorMode()
    try {
    [void][OasisTestErrors]::SetErrorMode($mode -bor 3)
    $proc=Start-Process -FilePath $engine -WindowStyle Hidden -WorkingDirectory $s -ArgumentList @('--headless','--path',('"' + $p + '"'),'--audio-driver','Dummy','--log-file',('"' + $log + '"'),'--export-release','"Map Playtest"',('"' + $binary + '"')) -PassThru
    } finally { [void][OasisTestErrors]::SetErrorMode($mode) }
    if (!$proc.WaitForExit(300000)) { $proc.Kill(); throw 'Export timed out' }
    Get-Content $log -Tail 4
    if ($proc.ExitCode -or !(Test-Path $binary) -or (Select-String -Path $log -Pattern 'SCRIPT ERROR|Program crashed|^ERROR: (?!Failed to read the root certificate store)')) { throw 'Check export log' }
    if ((Get-FileHash "$s\.playtest\bridge.dll").Hash -ne $stage.runtime['bridge.dll']) {throw 'DLL mismatch'}
    if ($CleanPlayer) {
        if (Select-String -Path $log -Pattern 'package_smoke|package_visibility|NativePackageCheck') {throw 'Diagnostic script exported'}
        & "$s\tools\test-map.ps1" -Script res://desktop.tscn -FixedStep -TimeoutSeconds 80 -Engine $binary
    } else {
        & "$s\tools\test-map.ps1" -Script res://package_smoke.gd -FixedStep -TimeoutSeconds 80 -Engine $binary
    }
} finally {$gate.Dispose()}
$kind=if ($CleanPlayer) {'clean'} else {'diagnostic'}
node "$PSScriptRoot/native-bridge/player-pair.cjs" "$s/.playtest" $kind
if ($LASTEXITCODE) {throw 'Package check did not pass'}
Write-Output "Verified $kind package $binary"
$testLog=if ($CleanPlayer) {'automated-desktop.log'} else {'automated-package_smoke.log'}
$verified=[ordered]@{clean=$CleanPlayer.IsPresent;session=$stage.manifest;patch=$stage.patch;inputs=$stage.inputs;
    exportLog=(Get-FileHash $log).Hash;testLog=(Get-FileHash "$s\.playtest\$testLog").Hash;
    exe=(Get-FileHash $binary).Hash;dll=$stage.runtime['bridge.dll'];stage=(Get-FileHash "$s\stage.json").Hash}
[IO.File]::WriteAllText("$s\verified.json",($verified | ConvertTo-Json -Depth 5),$utf8)
} finally { Pop-Location }
