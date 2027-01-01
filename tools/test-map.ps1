param(
    [Parameter(Mandatory)][string[]]$Script,
    [switch]$Rendered,
    [switch]$FixedStep,
    [string]$Engine = "$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe",
    [int]$TimeoutSeconds = 120,
    [string[]]$UserArgs = @(),
    [ValidateSet("vulkan","d3d12")][string]$RenderingDriver,
    [switch]$ForegroundPacing
)
$ErrorActionPreference = 'Stop'
if ($ForegroundPacing -and (!$Rendered -or $FixedStep -or $Script.Count -ne 1 -or $Script[0] -ne 'res://tests/map_fullscreen_test.gd')) {
    throw 'Foreground pacing requires the rendered fullscreen benchmark and real-time frames.'
}
$repo = Split-Path -Parent $PSScriptRoot
$output = Join-Path $repo '.playtest'
New-Item -ItemType Directory -Force -Path $output | Out-Null
if (!(Test-Path -LiteralPath $Engine -PathType Leaf)) { throw "Missing Godot at $Engine" }
if (!('OasisTestErrors' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class OasisTestErrors {
    [DllImport("kernel32.dll")] public static extern uint GetErrorMode();
    [DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);
}
'@
}
# One Godot process at a time, even across parallel test shells.
$lock = [IO.File]::Open("$output\test-map.lock",'OpenOrCreate','ReadWrite','None')
try {
    foreach ($file in $Script) {
        $name = [IO.Path]::GetFileNameWithoutExtension($file)
        $log = "$output\automated-$name.log"
        $options = @('--path',"`"$repo\godot`"",'--audio-driver','Dummy','--log-file',"`"$log`"")
        if ($Rendered) { $options += @('--rendering-method','forward_plus','--max-fps','60') }
        else { $options += '--headless' }
        if ($RenderingDriver) {
            if (!$Rendered) { throw 'RenderingDriver requires -Rendered' }
            $options += @('--rendering-driver',$RenderingDriver)
        }
        if ($FixedStep) { $options += @('--fixed-fps','60') }
        $options += @('--script',"`"$file`"")
        if ($UserArgs.Count) { $options += '--'; $options += $UserArgs }
        # Child inherits SEM_FAILCRITICALERRORS and SEM_NOGPFAULTERRORBOX.
        # Restore this shell immediately. Do not alter Windows or the player's launcher.
        $prior = [OasisTestErrors]::GetErrorMode()
        try {
            [void][OasisTestErrors]::SetErrorMode($prior -bor 3)
            $style = if ($ForegroundPacing) { 'Normal' } else { 'Hidden' }
            $child = Start-Process -FilePath $Engine -ArgumentList $options -WindowStyle $style -PassThru
        } finally { [void][OasisTestErrors]::SetErrorMode($prior) }
        if (!$child.WaitForExit($TimeoutSeconds * 1000)) {
            $child.Kill()
            $child.WaitForExit()
            throw "Timeout in $file. See $log"
        }
        Get-Content -LiteralPath $log -Tail 6
        if ($child.ExitCode -ne 0 -or (Select-String -LiteralPath $log -Pattern 'SCRIPT ERROR:|SHADER ERROR:|^FAIL:|Program crashed')) {
            throw "Stopped at $file (exit $($child.ExitCode)). See $log"
        }
    }
} finally { $lock.Dispose() }
