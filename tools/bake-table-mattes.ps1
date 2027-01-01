# Rebuild all three tabletop cutouts from the full-resolution, unmodified PNGs.
# pwsh ./tools/bake-table-mattes.ps1 -Paper ... -Indigo ... -Madder ...
param(
    [Parameter(Mandatory)][string]$Paper,
    [Parameter(Mandatory)][string]$Indigo,
    [Parameter(Mandatory)][string]$Madder,
    [string]$Output = (Join-Path $PSScriptRoot '../godot/art/map/table')
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not ('OasisMatte' -as [type])) {
Add-Type -ReferencedAssemblies System.Drawing.Common,System.Drawing.Primitives,System.Private.Windows.Core,System.Private.Windows.GdiPlus -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

public static class OasisMatte {
    static int Signal(byte[] p, int i, bool paper) {
        int k = i*4;
        return paper ? Math.Max(p[k], Math.Max(p[k+1],p[k+2]))
                     : 255-Math.Min(p[k], Math.Min(p[k+1],p[k+2]));
    }

    static byte Clamp(double n) => (byte)Math.Clamp((int)(n+.5),0,255);

    public static void Bake(string file,string dest,int width,int height,bool paper,bool madder) {
        using var src = new Bitmap(file);
        int w=src.Width, h=src.Height, n=w*h;
        if (w<width || h<height || Math.Abs((double)w/h - (double)width/height)>.01)
            throw new ArgumentException("Expected the uncropped full-resolution source: "+file);
        var rect = new Rectangle(0,0,w,h);
        var bits=src.LockBits(rect,ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
        byte[] p=new byte[4*n];
        Marshal.Copy(bits.Scan0,p,0,p.Length);
        src.UnlockBits(bits);

        // Key only where the background is connected to the outside. This
        // keeps the deep folds, worn spots and pale stitches completely solid.
        var outside=new byte[n];
        var queue=new int[n];
        int count=0;
        int cutoff=paper ? 113 : 126;
        void Visit(int i) {
            if (outside[i]==0 && Signal(p,i,paper)<cutoff) {
                outside[i]=1;
                queue[count++]=i;
            }
        }
        for(int x=0;x<w;x++){Visit(x); Visit(n-w+x);}
        for(int y=0;y<h;y++){Visit(y*w); Visit(y*w+w-1);}
        for(int i=0;i<count;i++){
            int a=queue[i];
            if(a%w>0)Visit(a-1);
            if(a%w<w-1)Visit(a+1);
            if(a>=w)Visit(a-w);
            if(a<n-w)Visit(a+w);
        }
        // Retain enclosed white gaps in knotted fringe, away from embroidery.
        if(!paper) for(int i=0;i<n;i++){
            int x=i%w,y=i/w;
            if((x<w*.016 || x>w*.984 || y<h*.015 || y>h*.985) &&
               Signal(p,i,false)<70) outside[i]=1;
        }

        // Keep the main connected piece, dropping detached background specks.
        count=0;
        void Keep(int i){
            if(outside[i]==0){outside[i]=2; queue[count++]=i;}
        }
        Keep((h/2)*w+w/2);
        for(int i=0;i<count;i++){
            int a=queue[i];
            if(a%w>0)Keep(a-1);
            if(a%w<w-1)Keep(a+1);
            if(a>=w)Keep(a-w);
            if(a<n-w)Keep(a+w);
        }
        if(count<n*.7) throw new InvalidOperationException("Check source matte: "+file);

        // Dark slivers trapped between fibres on this black-background scan
        // should take the adjacent torn edge's tone, not the scanner backdrop.
        if(paper) for(int i=0;i<n;i++) {
            int x=i%w, y=i/w;
            if(outside[i]!=2 || Signal(p,i,true)>75 ||
                (x>w*.05 && x<w*.95 && y>h*.05 && y<h*.95)) continue;
            for(int d=1;d<=24;d++){
                if(x<d || x>=w-d || y<d || y>=h-d) break;
                int j=i+d;
                if(Signal(p,j,true)<125)j=i-d;
                if(Signal(p,j,true)<125)j=i+d*w;
                if(Signal(p,j,true)<125)j=i-d*w;
                if(Signal(p,j,true)<125)continue;
                for(int c=0;c<3;c++)p[i*4+c]=p[j*4+c];
                break;
            }
        }

        // Sample the nearest uncontaminated foreground at the transition.
        // Infer fractional coverage along the line from backdrop to dye.
        for(int i=0;i<n;i++){
            int k=i*4;
            bool solid=outside[i]==2;
            int x=i%w,y=i/w;
            if(!solid && (x==0 || y==0 || x==w-1 || y==h-1 ||
                (outside[i-1]!=2 && outside[i+1]!=2 && outside[i-w]!=2 && outside[i+w]!=2))){
                p[k+3]=0;continue;
            }
            if(x<4 || x>=w-4 || y<4 || y>=h-4){
                p[k+3]=(byte)(solid?255:0);continue;
            }
            if(solid && outside[i-1]==2 && outside[i+1]==2 && outside[i-w]==2 && outside[i+w]==2)continue;
            int best=i,peak=Signal(p,i,paper);
            for(int d=1;d<=4;d++){
                foreach(int j in new[]{i+d,i-d,i+d*w,i-d*w}){
                    if(outside[j]!=2)continue;
                    int s=Signal(p,j,paper);
                    if (s>peak){peak=s;best=j;}
                }
                if(peak>=210)break;
            }
            int key=paper?8:3;
            double alpha=(Signal(p,i,paper)-key)/(double)Math.Max(1,peak-key);
            p[k+3]=Clamp(255*alpha);
            if(alpha<.96)for(int c=0;c<3;c++)p[k+c]=p[best*4+c];
        }
        // Keep the existing muted madder grade on the white-background export.
        if(madder)for(int i=0;i<p.Length;i+=4){
            double r=p[i+2],g=p[i+1],b=p[i];
            p[i+2]=Clamp(r*.82+g*.05);
            p[i+1]=Clamp(g*.82+r*.10);
            p[i]=Clamp(b*.85+r*.068);
        }

        using var matte = new Bitmap(w,h,PixelFormat.Format32bppArgb);
        bits=matte.LockBits(rect,ImageLockMode.WriteOnly,PixelFormat.Format32bppArgb);
        Marshal.Copy(p,0,bits.Scan0,p.Length);
        matte.UnlockBits(bits);
        // Filter on premultiplied colors to avoid white or black halos.
        using var reduced=new Bitmap(width,height,PixelFormat.Format32bppPArgb);
        using(var g=Graphics.FromImage(reduced)) {
            g.CompositingMode=CompositingMode.SourceCopy;
            g.InterpolationMode=InterpolationMode.HighQualityBilinear;
            g.PixelOffsetMode=PixelOffsetMode.Half;
            g.DrawImage(matte,new Rectangle(0,0,width,height),0,0,w,h,GraphicsUnit.Pixel);
        }
        reduced.Save(dest,ImageFormat.Png);
    }
}
'@
}
[OasisMatte]::Bake((Resolve-Path $Paper).Path,(Join-Path $Output 'parchment.png'),4095,2730,$true,$false)
[OasisMatte]::Bake((Resolve-Path $Indigo).Path,(Join-Path $Output 'blue-mat.png'),3072,622,$false,$false)
[OasisMatte]::Bake((Resolve-Path $Madder).Path,(Join-Path $Output 'red-mat.png'),3072,622,$false,$true)
