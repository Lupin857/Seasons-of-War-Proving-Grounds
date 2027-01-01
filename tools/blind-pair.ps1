param([Parameter(Mandatory)][string[]]$Views,[string]$Left='plane',[string]$Right='boards',[string]$Prefix='pair')
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$dir=Join-Path (Split-Path -Parent $PSScriptRoot) '.playtest'
$order=@($Left,$Right) | Get-Random -Count 2
foreach($view in $Views){
    if($view -notmatch '^[a-z0-9-]+$' -or $Prefix -notmatch '^[a-z0-9-]+$'){throw 'Invalid name'}
    $width=1200
    foreach($i in 0,1){
        $src=[Drawing.Image]::FromFile((Join-Path $dir "$view-$($order[$i]).png"))
        try{
            if(!$i){
                $height=[int]($src.Height*$width/$src.Width)
                $dest=[Drawing.Bitmap]::new($width,2*($height+34))
                $g=[Drawing.Graphics]::FromImage($dest)
                $g.Clear([Drawing.Color]::FromArgb(27,29,29))
                $g.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $font=[Drawing.Font]::new('Segoe UI',13,[Drawing.FontStyle]::Bold)
            }
            $y=$i*($height+34)
            $g.DrawString(@('A','B')[$i],$font,[Drawing.Brushes]::Wheat,10,($y+3))
            $g.DrawImage($src,0,($y+34),$width,$height)
        }finally{$src.Dispose()}
    }
    $dest.Save((Join-Path $dir "$Prefix-$view.png"),[Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose()
    $dest.Dispose()
    $font.Dispose()
}
Write-Output "A = $($order[0]), B = $($order[1])"
