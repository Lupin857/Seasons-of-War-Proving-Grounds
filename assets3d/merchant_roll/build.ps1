$ErrorActionPreference='Stop'
$root=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out=Join-Path $root '.playtest'
New-Item -ItemType Directory -Path $out -Force|Out-Null
$blender='C:\Program Files\Blender Foundation\Blender 5.3\blender.exe'
$job=Start-Process -FilePath $blender -ArgumentList @('--background','--factory-startup','--threads','4','--python-exit-code','1','--python',('"'+$PSScriptRoot+'\build.py"')) -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput "$out\roll-build.log" -RedirectStandardError "$out\roll-errors.log"
if ($job.ExitCode -ne 0) {Get-Content "$out\roll-build.log" -Tail 12;Get-Content "$out\roll-errors.log" -Tail 12;throw "Blender failed."}
Get-Item "$out\roll.glb","$out\roll-angle.png","$out\roll-plan.png"
node "$PSScriptRoot\check.cjs"
if ($LASTEXITCODE -ne 0) { throw "Roll fit failed" }
