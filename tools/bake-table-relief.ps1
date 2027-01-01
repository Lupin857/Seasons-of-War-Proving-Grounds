# Offline processing for the four stock surfaces. Run with pwsh on Windows
# after replacing source art. Output is linear data, one RGB map per print.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not ('OasisRelief' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing.Common,System.Drawing.Primitives,System.Private.Windows.Core,System.Private.Windows.GdiPlus -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

public static class OasisRelief {
    static byte[] Read(string file, int width, int height) {
        using (var source = new Bitmap(file))
        using (var image = new Bitmap(width, height, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(image)) {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(source, 0, 0, width, height);
            }
            var bits = image.LockBits(new Rectangle(0,0,width,height),ImageLockMode.ReadOnly,image.PixelFormat);
            byte[] bytes = new byte[bits.Stride * height];
            Marshal.Copy(bits.Scan0, bytes, 0, bytes.Length);
            image.UnlockBits(bits);
            return bytes;
        }
    }

    // Exclude cutouts from the local average so a transparent fringe does
    // not turn into a bright bevel. Wrap all wood samples over tile seams.
    static float[] Blur(float[] a, int w, int h, int radius, bool wrap) {
        var tmp = new float[a.Length];
        var result = new float[a.Length];
        for (int y=0; y<h; y++) {
            for (int x=0; x<w; x++) {
                float sum = 0;
                int count = 0;
                for (int i=-radius; i<=radius; i++) {
                    int u = wrap ? (x+i+w)%w : Math.Clamp(x+i,0,w-1);
                    float v = a[y*w+u];
                    if (v >= 0) { sum += v; count++; }
                }
                tmp[y*w+x] = count > 0 ? sum/count : -1;
            }
        }
        for (int y=0; y<h; y++) {
            for (int x=0; x<w; x++) {
                float sum = 0;
                int count = 0;
                for (int i=-radius; i<=radius; i++) {
                    int v = wrap ? (y+i+h)%h : Math.Clamp(y+i,0,h-1);
                    float val = tmp[v*w+x];
                    if (val >= 0) { sum += val; count++; }
                }
                result[y*w+x] = count > 0 ? sum/count : -1;
            }
        }
        return result;
    }

    static byte Pack(double value) => (byte)Math.Round(Math.Clamp(value,0,1)*255);

    public static void Bake(string dir, string name, int w, int h) {
        var art = Read(dir + name + ".png",w,h);
        bool paper = name=="parchment", wood = name=="walnut";
        var grain = paper ? Read(dir+"parchment-grain.png",512,512) : null;
        var luma = new float[w*h];
        for (int i=0; i<luma.Length; i++) {
            int k=4*i;
            luma[i] = art[k+3] < 80 ? -1 : .30f*art[k+2]+.56f*art[k+1]+.14f*art[k];
        }
        // Two frequency bands retain long folds and minute scratches
        // while suppressing the illumination and dye in the photograph.
        var fine = Blur(luma,w,h,2,wood);
        var coarse = Blur(luma,w,h,18,wood);
        var height = new float[w*h];
        for (int y=0; y<h; y++) {
            for (int x=0; x<w; x++) {
                int i=y*w+x;
                if (luma[i]<0) { height[i]=.5f; continue; }
                float micro = luma[i]-fine[i];
                float macro = fine[i]-coarse[i];
                float delta;
                if (paper) {
                    float fiber = grain[4*((y%512)*512+x%512)]-128;
                    delta = .017f*micro+.012f*macro+.0025f*fiber;
                } else if (wood) {
                    delta = .004f*micro+.0045f*macro;
                } else {
                    // Stitched edges have bright thread that stands proud of the weave.
                    float binding = Math.Clamp((luma[i]-86f)*.002f,0,.20f);
                    delta = .009f*micro+.009f*macro+binding;
                }
                height[i] = Math.Clamp(.5f+delta,.06f,.94f);
            }
        }
        // Tangent X points right and Y towards decreasing texture V.
        // Z is recovered at shading time, leaving blue free for height.
        using (var dst = new Bitmap(w,h,PixelFormat.Format24bppRgb)) {
            var bits = dst.LockBits(new Rectangle(0,0,w,h),ImageLockMode.WriteOnly,dst.PixelFormat);
            byte[] bytes = new byte[bits.Stride*h];
            for (int y=0; y<h; y++) {
                int up=wood ? (y+h-1)%h : Math.Max(y-1,0);
                int down=wood ? (y+1)%h : Math.Min(y+1,h-1);
                for (int x=0; x<w; x++) {
                    int left=wood ? (x+w-1)%w : Math.Max(x-1,0);
                    int right=wood ? (x+1)%w : Math.Min(x+1,w-1);
                    double nx = height[y*w+left]-height[y*w+right];
                    double ny = height[down*w+x]-height[up*w+x];
                    double inv = .5/Math.Sqrt(nx*nx+ny*ny+1);
                    int p=bits.Stride*y+3*x;
                    bytes[p] = Pack(height[y*w+x]);
                    bytes[p+1] = Pack(.5+ny*inv);
                    bytes[p+2] = Pack(.5+nx*inv);
                }
            }
            Marshal.Copy(bytes,0,bits.Scan0,bytes.Length);
            dst.UnlockBits(bits);
            dst.Save(dir+name+"-relief.png",ImageFormat.Png);
        }
    }
}
'@
}
$table = (Resolve-Path "$PSScriptRoot/../godot/art/map/table").Path + '/'
[OasisRelief]::Bake($table, 'walnut', 1024, 1024)
[OasisRelief]::Bake($table, 'parchment', 2048, 1366)
foreach ($name in 'blue-mat', 'red-mat') {
    [OasisRelief]::Bake($table, $name, 2048, 416)
}
