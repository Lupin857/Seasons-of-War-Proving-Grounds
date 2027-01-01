# Frozen opening reference

Run from the Oasis root in PowerShell. Keep the current game running untouched. Use the automated runner serially and inspect its log on failure.

```powershell
.\tools\test-map.ps1 -Script res://tests/map_lighting_lab.gd -Rendered -UserArgs @('--cycles-reference')
$blender = 'C:\Program Files\Blender Foundation\Blender 5.3\blender.exe'
$p = Start-Process -FilePath $blender -WindowStyle Hidden -PassThru -Wait -ArgumentList '--background','--factory-startup','--python-exit-code','1','--python','assets3d/lighting/cycles.py','--','--samples','24','--width','3440'
if ($p.ExitCode) { throw 'Cycles render failed' }
.\tools\compare-lighting.ps1
```

Keep the generated blend beside its external PNG textures in .playtest. The exporter samples the actual Godot camera projection, sun, top and reverse artwork, raw relief and the frozen shader bend. The original flat walnut spans the frame in all three renders. No new plank geometry is present. The comparison sheets resize or crop all three images identically without color correction.

Cycles uses a Standard display transform, exposure multiplier 1.76, environment strength 0.21, up to four diffuse bounces and denoising. A sky approximates the game’s indirect illumination. Godot's canopy modulation, post contrast, specular response, packed relief data and artistic shading have no exact Cycles equivalent. Use this reference for spatial cues, not a colorimetric ground truth.

The revised material overrides are for this frozen shot only. Adding --skip-export to the Godot user arguments is safe for a lighting-only iteration if the baseline is unchanged. Re-export and re-render when the fixture, camera, source lighting or art changes.
