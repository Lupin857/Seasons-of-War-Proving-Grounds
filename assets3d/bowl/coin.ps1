# Run with pwsh. Extend the gold outside the silhouette for mip filtering.
param([string]$Source = "$PSScriptRoot/../../.playtest/coin-original.png")
$ErrorActionPreference = 'Stop'
if ((Get-FileHash -LiteralPath $Source).Hash -ne 'E518D60D4C5E852611A61C9865DFB5E9DA6631537F83165F15C1BFA82D84D72D') {
    throw 'Expected the original 1024px three-wave coin PNG. Verify registration before changing sources.'
}
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Console,System.Drawing.Common,System.Drawing.Primitives,System.Private.Windows.Core,System.Private.Windows.GdiPlus -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
public static class CoinPadding {
    public static void Bake(string path, string output) {
        using var src = new Bitmap(path);
        using var dst = new Bitmap(1024,1024,PixelFormat.Format24bppRgb);
        // The face and every inlay pixel are inside radius 420. Only inspect
        // the outer annulus. Walk inward on each ray until it touches metal.
        const double center = 511.5;
        for(int y=0;y<1024;y++) for(int x=0;x<1024;x++) {
            var color = src.GetPixel(x,y);
            double u=x-center,v=y-center,r=Math.Sqrt(u*u+v*v);
            if (r>420 && color.R<45 && color.G<45 && color.B<45) {
                Color sample(double d) => src.GetPixel((int)Math.Round(center+u*d/r),(int)Math.Round(center+v*d/r));
                double edge=Math.Min(470,r);
                while(edge>420 && sample(edge).R<45) edge--;
                color=sample(edge-10);
            }
            dst.SetPixel(x,y,color);
        }
        dst.Save(output,ImageFormat.Png);
        using var check = new Bitmap(output);
        int same=0;
        for(int y=0;y<1024;y++) for(int x=0;x<1024;x++) {
            var original=src.GetPixel(x,y);
            if (original.ToArgb()==check.GetPixel(x,y).ToArgb()) {same++; continue;}
            if (original.R>=45 || original.G>=45 || original.B>=45 || Math.Pow(x-center,2)+Math.Pow(y-center,2)<=420*420)
                throw new Exception("Artwork altered");
        }
        Console.WriteLine("Unchanged source pixels: "+same);
    }
}
"@
[CoinPadding]::Bake((Resolve-Path -LiteralPath $Source).Path,"$PSScriptRoot/../../godot/art/map/table/water-face.png")
