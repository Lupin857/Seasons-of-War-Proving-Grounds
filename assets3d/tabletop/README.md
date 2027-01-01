# Wooden tabletop trial

## Live hand-rubbed walnut option

The existing --oiled test flag and oil asset names now preview a glossy oil finish over the same walnut. Archive earlier shots before rerunning. The top starts with the live sky response, attenuates the broad fill and tightens highlights over polished grain. A 14-unit sample replaces 19.5 units, shrinking scratch lengths by about 28 percent. The .008 to .012 edge transition matches revision 3. Joint shading estimates light loss from the measured plank boundaries and depth below world Y = 0. After checking the GLB dimensions, the live model raises its matte backing from -0.36 to -0.01 to fill the joins beneath the lips. This assumes a level test table at its original height. Check both the joint view and opening for bright orange bevels or black stripes.

Place the supplied 2048-square dark walnut PNG in `.playtest/oil-reference.png`. With the fitted GLB from the steps below, run these commands in PowerShell 7.

```powershell
pwsh -NoProfile -File assets3d/tabletop/bake-oil.ps1
.\tools\test-map.ps1 -Script res://tests/tabletop_graybox.gd -Rendered -UserArgs @('--oiled')
```

Add `--standard` for 1920 × 1080 or `--opening` for the scroll. The comparison keeps the original plane and applies the oil finish to the planks only. The original table is the default. F6 Materials selects the imported version. After rebuilding, copy tabletop.glb, oil-reference.png and oil-relief.png from .playtest into godot/art/map/table and reimport before testing. The --oiled test uses the game assets. The shader samples a different strip per board without tiling. The material uses the existing F6 walnut controls.

The reference PNG supplies sRGB color. Load all other PNGs as linear data. The standalone normal uses tangent space with positive Y up. Height is brighter on raised grain. Roughness is darker on smooth, polished wood and lighter in recesses. These maps estimate relief and finish from local contrast in the supplied color image.

The packed alternative stores normal X and Y in red and green, height in blue and roughness in alpha. Preserve alpha as data, without premultiplication or transparency processing. Use this packed map with the custom shader or use the standalone maps in a standard material. Keep metallic at zero.

Read the [brief](brief.md) and [parts](parts.json) together. Run in Windows PowerShell at the repository root. Review the fit report before using a new revision. Stop on any failure. Generated assets and captures are private.

```powershell
node assets3d/tabletop/check.cjs
if ($LASTEXITCODE) { throw 'Plan failed' }
$blender = 'C:\Program Files\Blender Foundation\Blender 5.3\blender.exe'
$process = Start-Process -FilePath $blender -WindowStyle Hidden -Wait -PassThru -ArgumentList '--background','--factory-startup','--python-exit-code','1','--python','assets3d/tabletop/build.py'
if ($process.ExitCode) { throw 'Blender failed' }
node assets3d/tabletop/check.cjs .playtest/tabletop.glb
if ($LASTEXITCODE) { throw 'Export failed' }
$test = 'res://tests/tabletop_graybox.gd'
.\tools\test-map.ps1 -Script $test -Rendered
.\tools\test-map.ps1 -Script $test -Rendered -UserArgs @('--opening')
.\tools\test-map.ps1 -Script $test -Rendered -UserArgs @('--standard')
.\tools\test-map.ps1 -Script $test -Rendered -UserArgs @('--standard','--opening')
.\tools\blind-pair.ps1 -Views table-opening,table-game,table-joint,standard-game,standard-opening -Prefix trial
```

Record the pair key privately before review. Use a fresh prefix for each revision. The default capture uses the saved gameplay lights. The opening uses lighting C with the same pose for both samples. The joint view is diagnostic only, with the regular screen overlay still in place. The fit check uses a neutral override on both surfaces so Blender material transfer is outside this trial. The GLB is loaded directly in the test and stays outside game exports.
