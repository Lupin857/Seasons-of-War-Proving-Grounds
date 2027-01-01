# Run with pwsh. Source 3 = brushed field, 4 = hammering. Private material study.
param([string]$Directory="$PSScriptRoot/../../.playtest/bowl-stock")
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Console,System.Drawing.Common,System.Drawing.Primitives,System.Private.Windows.Core,System.Private.Windows.GdiPlus -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class BowlMaps {
    const int N=1024, L=N*N;
    static byte[] Load(string name) {
        using(var b=new Bitmap(name)) {
            if(b.Width!=N || b.Height!=N) throw new Exception("Expected 1024 square");
            var s=b.LockBits(new Rectangle(0,0,N,N),ImageLockMode.ReadOnly,PixelFormat.Format24bppRgb);
            var data=new byte[3*L];
            Marshal.Copy(s.Scan0,data,0,data.Length);
            b.UnlockBits(s);
            return data;
        }
    }
    static void Measure(string name,byte[] data) {
        for(int axis=0;axis<2;axis++) {
            double border=0, field=0;
            for(int i=0;i<L;i++) {
                int pos=axis==0?i%N:i/N;
                int j=i+(pos==0?N-1:-1)*(axis==0?1:N);
                for(int c=0;c<3;c++) {
                    double v=Math.Abs(data[3*i+c]-data[3*j+c]);
                    if(pos==0) border+=v; else field+=v;
                }
            }
            Console.WriteLine("{0} {1} seam/typical step {2:F2}/{3:F2}",name,axis==0?"X":"Y",border/(3*N),field/(3*(L-N)));
        }
    }
    static void Save(string dir,string name,byte[] data) {
        Measure(name,data);
        using(var b=new Bitmap(N,N,PixelFormat.Format24bppRgb)) {
            var s=b.LockBits(new Rectangle(0,0,N,N),ImageLockMode.WriteOnly,b.PixelFormat);
            Marshal.Copy(data,0,s.Scan0,data.Length);
            b.UnlockBits(s);
            b.Save(dir+name+".png",ImageFormat.Png);
        }
    }
    static double[] Light(byte[] a) {
        var v=new double[L];
        for(int i=0;i<L;i++) v[i]=(.21*a[3*i+2]+.72*a[3*i+1]+.07*a[3*i])/255;
        return v;
    }
    // Toroidal triangular filter keeps the UV seam continuous through the bake.
    static double[] Blur(double[] a,int r) {
        for(int pass=0;pass<4;pass++) {
            var b=new double[L];
            for(int y=0;y<N;y++) {
                double sum=0;
                for(int k=-r;k<=r;k++) sum+=a[y*N+(N+k)%N];
                for(int x=0;x<N;x++) {
                    b[x*N+y]=sum/(2*r+1);
                    sum+=a[y*N+(x+r+1)%N]-a[y*N+(N+x-r)%N];
                }
            }
            a=b;
        }
        return a;
    }
    static byte B(double x) {return (byte)Math.Round(255*Math.Clamp(x,0,1));}
    public static void Bake(string dir) {
        var art=Load(dir+"source-3.png"); var relief=Load(dir+"source-4.png");
        Measure("brushed",art); Measure("hammered",relief);
        var field=Light(art); var dents=Light(relief);
        var broad=Blur(field,54); var brush=Blur(field,3);
        var form=Blur(dents,5); var light=Blur(dents,37);
        var h=new double[L]; var rgb=new byte[3*L]; var normal=new byte[3*L];
        var height=new byte[3*L]; var rough=new byte[3*L]; var metal=new byte[3*L];
        for(int i=0;i<L;i++) {
            double scratch=field[i]-brush[i], wave=form[i]-light[i];
            h[i]=.5+.42*Math.Tanh(6*wave);
            double wear=Math.Clamp(-scratch*6-.15,0,1);
            for(int c=0;c<3;c++) {
                int k=3*i+c;
                rgb[k]=B(.72*(art[k]/255.0-broad[i])+.28*(field[i]-broad[i])+(c==0?.46:c==1?.68:.81));
                height[k]=B(h[i]);
                rough[k]=B(.29+Math.Min(.19,Math.Abs(scratch)*1.7)+wave*.38+.12*wear);
                metal[k]=B(.985-.25*wear);
            }
        }
        for(int i=0;i<L;i++) {
            int x=i%N;
            double dx=h[i-x+(x+N-1)%N]-h[i-x+(x+1)%N];
            double dy=h[(i+N)%L]-h[(i+L-N)%L];
            double z=1/Math.Sqrt(1+4*(dx*dx+dy*dy));
            normal[3*i+2]=B(.5+dx*z); normal[3*i+1]=B(.5+dy*z); normal[3*i]=B(.5+.5*z);
        }
        Save(dir,"albedo",rgb);Save(dir,"normal",normal);Save(dir,"height",height);
        Save(dir,"roughness",rough);Save(dir,"metallic",metal);
    }
}
"@
[BowlMaps]::Bake((Resolve-Path $Directory).Path+'/')
