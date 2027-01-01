# Compose matched Godot and Cycles frames. No per-image color adjustments.
param([switch]$Board,[switch]$Effects,[switch]$LiveRoll,[switch]$GlobalBoard,[switch]$Edges,[switch]$FilterStudy)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$dir = Join-Path (Split-Path -Parent $PSScriptRoot) '.playtest'
$files = 'lab-ref-c','light-cycles','lab-ref-improved'
if ($Board) { $files = 'full-c','full-cycles','full-revised' }
$labels = 'Godot   /   C','Blender   /   Cycles','Godot   /   revised'
function Write-LightingSheet([string]$Name,[int]$X,[int]$Y,[int]$Width,[int]$Height,[double]$Scale,[switch]$Stack) {
    $w=[int]($Scale*$Width)
    $h=[int]($Scale*$Height)
    $cols = if ($Stack) {1} else {$files.Count}
    $rows = $files.Count/$cols
    $dest = [Drawing.Bitmap]::new([int](($w+12)*$cols+12),[int](($h+56)*$rows+12))
    $g = [Drawing.Graphics]::FromImage($dest)
    $font = [Drawing.Font]::new('Segoe UI',15,[Drawing.FontStyle]::Bold)
    try {
        $g.Clear([Drawing.Color]::FromArgb(26,28,28))
        $g.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode=[Drawing.Drawing2D.PixelOffsetMode]::Half
        for ($i=0; $i -lt $files.Count; $i++) {
            $src=[Drawing.Image]::FromFile((Join-Path $dir ($files[$i]+'.png')))
            try {
                $ratio=$src.Width/3440.0
                if ([math]::Abs($src.Height-$ratio*1440) -gt 1) {throw 'Camera aspect mismatch'}
                $dx=12+($i%$cols)*($w+12)
                $dy=[int][math]::Floor($i/$cols)*($h+56)
                $g.DrawString($labels[$i],$font,[Drawing.Brushes]::Wheat,$dx,($dy+12))
                $crop=[Drawing.Rectangle]::new(($X*$ratio),($Y*$ratio),($Width*$ratio),($Height*$ratio))
                $rect=[Drawing.Rectangle]::new($dx,($dy+52),$w,$h)
                $g.DrawImage($src,$rect,$crop,[Drawing.GraphicsUnit]::Pixel)
            } finally { $src.Dispose() }
        }
        $dest.Save((Join-Path $dir ($Name+'.png')),[Drawing.Imaging.ImageFormat]::Png)
    } finally { $g.Dispose(); $font.Dispose(); $dest.Dispose() }
}
if ($FilterStudy) {
    $files = 'global-after','global-hq','global-medium','global-smooth'
    $labels = 'Default filter','High filter','High   /   blur 0.75','Smooth paper mask'
    Write-LightingSheet 'global-mask' 370 370 340 420 1.2
    Write-LightingSheet 'global-hardware' 2450 660 290 190 1.3
    return
}
if ($Edges) {
    $files = 'global-furled','global-filter','global-hi','global-both'
    $labels = '4096   /   blur 0.5','4096   /   blur 1','8192   /   blur 0.5','8192   /   blur 1'
    Write-LightingSheet 'global-edge-test' 2500 50 390 390 1
    Write-LightingSheet 'global-shadow-test' 2450 660 290 190 1.3
    Write-LightingSheet 'global-curl-test' 380 370 320 400 1
    return
}
if ($GlobalBoard) {
    $files = 'global-before','global-after'
    $labels = 'Before','Shared lighting   /   slight curl'
    Write-LightingSheet 'global-pair' 0 0 3440 1440 .5
    Write-LightingSheet 'global-wide' 0 0 3440 1440 .375 -Stack
    $files = 'global-flat','global-after','global-furled'
    $labels = 'Flat','Slight curl','Higher curl'
    Write-LightingSheet 'global-curls' 260 0 605 1180 .85
    Write-LightingSheet 'global-right' 2550 0 690 1280 .8
    return
}
if ($LiveRoll) {
    $files = 'live-roll-saved','live-roll-balanced','lab-ref-improved'
    $labels = 'Game   /   saved lighting','Game   /   F6 Balanced board','Earlier study   /   lab only'
    Write-LightingSheet 'live-roll-compare' 1160 0 560 760 1
    return
}
if ($Effects) {
    $files = 'fx-current','full-cycles','fx-all'
    $labels = 'Godot C   /   SSAO + soft shadows','Blender   /   Cycles','Godot C   /   all four'
    Write-LightingSheet 'fx-three' 0 0 3440 1440 .5
    Write-LightingSheet 'fx-wide' 0 0 3440 1440 .375 -Stack
    Write-LightingSheet 'fx-detail' 2410 0 850 900 1
    if (Test-Path (Join-Path $dir 'fx-balanced.png')) {
        $files = 'fx-current','full-cycles','fx-balanced'
        $labels = 'Godot C','Blender   /   Cycles','Godot   /   Balanced board'
        Write-LightingSheet 'fx-best' 0 0 3440 1440 .375 -Stack
        Write-LightingSheet 'fx-best-edge' 465 300 440 280 1.5
        Write-LightingSheet 'fx-best-detail' 2410 0 850 900 .8
    }
    $files = 'fx-current','full-cycles','fx-rug'
    $labels = 'Godot C   /   fiber relief 1.0','Blender   /   Cycles','Godot C   /   fiber relief 0.15'
    Write-LightingSheet 'fx-textiles' 660 20 1000 315 1
    $files = 'fx-revised','fx-bias','fx-precision'
    $labels = 'Revised   /   original','Revised   /   normal bias 1.5','Revised   /   32-bit depth'
    Write-LightingSheet 'fx-lines' 465 300 440 280 1.75
    $files = 'fx-1k','fx-4k','fx-8k'
    $labels = '1024','4096','8192'
    Write-LightingSheet 'fx-resolution' 2130 448 605 395 1.2
    foreach ($name in 'ssao','ssil','probe','soft') {
        $files = 'fx-off',('fx-'+$name),'full-cycles'
        $labels = 'All four off',($name.ToUpper()+' only'),'Blender   /   Cycles'
        Write-LightingSheet ('fx-only-'+$name) 2370 0 915 920 .9
    }
    return
}
if ($Board) {
    Write-LightingSheet 'board-three' 0 0 3440 1440 .5
    Write-LightingSheet 'board-wide' 0 0 3440 1440 .375 -Stack
    Write-LightingSheet 'board-brass' 2450 490 850 940 .8
    Write-LightingSheet 'board-cloth' 755 390 700 850 1
    Write-LightingSheet 'board-edge' 2390 0 880 900 .8
    return
}
Write-LightingSheet 'light-three' 1040 0 1360 1440 .5
Write-LightingSheet 'light-close' 1160 0 560 760 1
Write-LightingSheet 'light-wide' 0 0 3440 1440 .375 -Stack
