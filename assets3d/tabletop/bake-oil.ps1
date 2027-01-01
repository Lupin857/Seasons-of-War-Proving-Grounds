# Run with pwsh. Copy repeat/oil-{reference,relief}.png into godot/art/map/table.
# Linear maps use the table_finish convention: tangent +X right, +Y up.
param([string]$Directory = "$PSScriptRoot/../../.playtest")
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Console,System.Drawing.Common,System.Drawing.Primitives,System.Private.Windows.Core,System.Private.Windows.GdiPlus -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class OasisOil {
    const int N = 2048;
    static byte[] Read(string path) {
        using(var b = new Bitmap(path)) {
            if (b.Width != N || b.Height != N) throw new ArgumentException("Expected 2048 square");
            var bits = b.LockBits(new Rectangle(0,0,N,N), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            var data = new byte[N*N*4];
            Marshal.Copy(bits.Scan0, data, 0, data.Length);
            b.UnlockBits(bits);
            return data;
        }
    }
    static void Save(string path, byte[] data, int rows=N) {
        using(var b = new Bitmap(N,rows,data.Length==4*N*rows ? PixelFormat.Format32bppArgb : PixelFormat.Format24bppRgb)) {
            var bits = b.LockBits(new Rectangle(0,0,N,rows), ImageLockMode.WriteOnly, b.PixelFormat);
            Marshal.Copy(data, 0, bits.Scan0, data.Length);
            b.UnlockBits(bits);
            b.Save(path,ImageFormat.Png);
        }
    }
    // Overlap the ends along the grain. Keep native texels and apply the
    // identical transition to both maps so the polish tracks each scratch.
    static void Repeat(string path, byte[] src) {
        const int pad=128, rows=N-2*pad, stride=N*4;
        var dst=new byte[rows*stride];
        Buffer.BlockCopy(src,pad*stride,dst,0,dst.Length);
        for(int x=0;x<N;x++) {
            double shift=22*Math.Sin(.013*x)+10*Math.Sin(.06*x);
            for(int d=-pad;d<pad;d++) {
                double t=Math.Clamp(.5+(d+shift)/180,0,1);
                t=t*t*(3-2*t);
                int a=(pad+d)*stride+4*x, b=a+rows*stride;
                int dest=((rows+d)%rows)*stride+4*x;
                for(int c=0;c<4;c++)
                    dst[dest+c]=(byte)Math.Round(src[b+c]*(1-t)+src[a+c]*t);
            }
        }
        Save(path,dst,rows);
    }
    // Two separable box passes per scale give a triangular falloff.
    static float[] Smooth(float[] source, int radius) {
        for(int pass=0; pass<4; pass++) {
            var target = new float[N*N];
            for(int row=0; row<N; row++) {
                int start = pass%2==0 ? row*N : row;
                int step = pass%2==0 ? 1 : N;
                double sum = 0;
                for(int i=-radius; i<=radius; i++) sum += source[start+step*Math.Max(0,i)];
                for(int x=0; x<N; x++) {
                    target[start+x*step] = (float)(sum/(radius*2+1));
                    sum += source[start+step*Math.Min(N-1,x+radius+1)];
                    sum -= source[start+step*Math.Max(0,x-radius)];
                }
            }
            source=target;
        }
        return source;
    }
    static byte Pack(double value) => (byte)Math.Round(255*Math.Clamp(value,0,1));
    public static void Bake(string prefix) {
        var art = Read(prefix+"reference.png");
        var lum = new float[N*N];
        for(int i=0;i<lum.Length;i++) {
            int k=i*4;
            if(art[k+3]!=255) throw new ArgumentException("Input must be opaque");
            lum[i]=.3f*art[k+2]+.56f*art[k+1]+.14f*art[k];
        }
        var fine=Smooth(lum,1);
        var broad=Smooth(lum,12);
        var h=new float[N*N];
        var r=new float[N*N];
        for(int i=0;i<h.Length;i++) {
            // Keep broad stain out of relief. Compress raised fibres more than pores.
            double grain=fine[i]-broad[i], mark=lum[i]-fine[i];
            double delta=.005*grain+.004*mark;
            h[i]=(float)(.5+(delta<0?.26:.13)*Math.Tanh(delta/.24));
            // Dark pits and narrow bright score lines both break the oil film.
            double pore=Math.Clamp(-delta/.16,0,1);
            double abrasion=Math.Clamp((mark-4)/22,0,1);
            r[i]=(float)(.38-.02*Math.Tanh(grain/12)+.105*pore+.085*abrasion);
        }
        var packed=new byte[4*N*N];
        var normal=new byte[3*N*N];
        var height=new byte[3*N*N];
        var rough=new byte[3*N*N];
        for(int y=0;y<N;y++) for(int x=0;x<N;x++) {
            int i=y*N+x, p=4*i, q=3*i;
            double dx=h[y*N+Math.Max(0,x-1)]-h[y*N+Math.Min(N-1,x+1)];
            double dy=h[Math.Min(N-1,y+1)*N+x]-h[Math.Max(0,y-1)*N+x];
            double inv=.5/Math.Sqrt(1+dx*dx+dy*dy);
            packed[p+2]=normal[q+2]=Pack(.5+dx*inv);
            packed[p+1]=normal[q+1]=Pack(.5+dy*inv);
            normal[q]=Pack(.5+inv);
            packed[p]=height[q]=height[q+1]=height[q+2]=Pack(h[i]);
            packed[p+3]=rough[q]=rough[q+1]=rough[q+2]=Pack(r[i]);
        }
        Save(prefix+"relief.png",packed);
        string dir=System.IO.Directory.CreateDirectory(System.IO.Path.Combine(System.IO.Path.GetDirectoryName(prefix),"repeat")).FullName;
        Repeat(System.IO.Path.Combine(dir,"oil-reference.png"),art);
        Repeat(System.IO.Path.Combine(dir,"oil-relief.png"),packed);
        Save(prefix+"normal.png",normal);
        Save(prefix+"height.png",height);
        Save(prefix+"roughness.png",rough);
        var check=Read(prefix+"relief.png");
        var hist=new int[4,256];
        for(int i=0;i<check.Length;i++) {
            if(check[i]!=packed[i]) throw new Exception("Packed data mismatch");
            hist[i%4,check[i]]++;
        }
        for(int c=0;c<4;c++) {
            int cumulative=0;
            double sum=0;
            int low=0, high=0;
            for(int v=0;v<256;v++) {
                sum+=v*(double)hist[c,v];
                cumulative+=hist[c,v];
                if(cumulative<N*N*.01) low=v+1;
                if(cumulative<N*N*.99) high=v+1;
            }
            Console.WriteLine("{0}: mean {1:F4}, p01 {2:F4}, p99 {3:F4}",new[]{"height","normal Y","normal X","roughness"}[c],sum/(N*N*255.0),low/255.0,high/255.0);
        }
    }
}
"@
[OasisOil]::Bake((Join-Path (Resolve-Path $Directory).Path 'oil-'))
