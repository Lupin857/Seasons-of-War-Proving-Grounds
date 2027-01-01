using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
public static class Backs {
 static Graphics g;
 static Bitmap brass;
 static Color color,light;
 static int cl(double a){return (int)Math.Max(0,Math.Min(255,a));}
 static Color mul(Color a,double x,int extra=0){return Color.FromArgb(cl(a.R*x+extra),cl(a.G*x+extra),cl(a.B*x+extra));}
 static Color at(Color c,int a){return Color.FromArgb(a,c);}
 static Pen p(int alpha,float w){return new Pen(at(light,alpha),w);}
 static PointF pt(float x,float y,double a,float r){return new PointF(x+r*(float)Math.Cos(a),y+r*(float)Math.Sin(a));}
 static PointF[] poly(float x,float y,float r,float r2,int n,double start=0) {
  PointF[] arr=new PointF[n*2];
  for(int i=0;i<n*2;i++)arr[i]=pt(x,y,start+i*Math.PI/n,(i%2==0?r:r2));
  return arr;
 }
 static GraphicsPath round(int z,int r){
  var a=new GraphicsPath();
  a.AddArc(z,z,r,r,180,90);a.AddArc(750-z-r,z,r,r,270,90);a.AddArc(750-z-r,1050-z-r,r,r,0,90);a.AddArc(z,1050-z-r,r,r,90,90);a.CloseFigure();return a;
 }
 static void circle(int x,int y,int r,Pen pen){g.DrawEllipse(pen,x-r,y-r,2*r,2*r);}
 static Bitmap stamp;
 static void mark(int x,int y,int rad,bool flip=false){
  var save=g.Save();
  g.TranslateTransform(x,y);
  if(flip)g.RotateTransform(180);
  circle(0,0,rad+2,p(235,4));
  g.DrawImage(stamp,-rad-1,-rad-1,2*rad+2,2*rad+2);
  g.Restore(save);
 }
 static void card(string name,string file,Color metal){
  Bitmap a=new Bitmap(file+".png");
  bool order=name=="blue"||name=="red";
  if(stamp!=null)stamp.Dispose(); stamp=Stamp.Make(name,metal,brass);  Bitmap b=new Bitmap(750,1050);
  int rs=0,gs=0,bs=0,k=0;
  for(int y=720;y<940;y++)for(int x=7;x<19;x++){
   Color c=a.GetPixel(x,y);rs+=c.R;gs+=c.G;bs+=c.B;k++;
  }
  color=Color.FromArgb(rs/k,gs/k,bs/k);
  light=mul(color,1.03,109);
  Console.WriteLine(name+" "+color);
  int[,] patch=new int[230,12];
  for(int y=0;y<230;y++)for(int x=0;x<12;x++)patch[y,x]=a.GetPixel(x+7,y+720).R-color.R;
  if(order) {
   color = name=="blue" ? indigo : crimson;
   light = antique;

  }
  Random rng=new Random(17);
  for(int y=0;y<1050;y++)for(int x=0;x<750;x++){
   var c=brass.GetPixel(x,(int)(y*.95));
   double noise=(c.G-148)*.49+patch[rng.Next(230),rng.Next(12)]*.12+rng.Next(-7,8);
   double d=Math.Pow((x-375)/375.0,2)+Math.Pow((y-525)/525.0,2);
   double glow=1.06-.23*d+.14*Math.Cos(.006*x+.004*y-2);
   b.SetPixel(x,y,mul(color,glow,(int)noise));
  }
  g=Graphics.FromImage(b);g.SmoothingMode=SmoothingMode.AntiAlias;g.InterpolationMode=InterpolationMode.HighQualityBicubic;
  var st=g.Save();g.SetClip(round(42,16));
  var thin=p(40,1.5f);var dark=new Pen(at(Color.Black,39),2f);
  for(int i=-4;i<=4;i++)for(int j=-5;j<=5;j++){
   int x=375+i*120,y=525+j*120;
   g.DrawPolygon(dark,poly(x,y+2,70.3f,38,8));g.DrawPolygon(thin,poly(x,y,70.3f,38,8));
   g.DrawPolygon(thin,poly(x,y,45,24,8));g.DrawPolygon(p(54,2),poly(x,y,16,7,4));
  }
  g.Restore(st);
  g.DrawPath(new Pen(mul(color,.31),23),round(11,56));g.DrawPath(p(178,3),round(15,52));g.DrawPath(p(206,4),round(30,34));
  g.DrawPath(p(110,2),round(42,16));
  for(int f=0;f<2;f++) {
   var bak=g.Save();if(f==1){g.TranslateTransform(750,1050);g.RotateTransform(180);}
   g.DrawLines(p(179,3),new Point[]{new Point(48,238),new Point(236,51),new Point(514,51),new Point(702,238)});
   g.DrawLines(p(151,2),new Point[]{new Point(48,252),new Point(238,64),new Point(512,64),new Point(702,252)});
   for(int j=-3;j<=3;j++){
    float r=20-Math.Abs(j)*3;
    g.DrawPolygon(p(192,2),poly(375+j*37,93,r,r*.52f,4));
   }
   g.DrawLines(p(167,3),new Point[]{new Point(48,397),new Point(375,127),new Point(702,397)});
   g.DrawLines(p(119,2),new Point[]{new Point(48,409),new Point(375,139),new Point(702,409)});
   g.DrawPolygon(p(198,3),poly(375,193,34,15,4));
   g.DrawPolygon(p(186,2),poly(375,193,20,8,4));
   if(order) {
    var gold = new SolidBrush(at(antique,248));
    if(name=="red"){
     g.FillPolygon(gold,poly(651,99,46,26,12));
     circle(651,99,22,new Pen(mul(crimson,.55),4));
    } else {
     var moon=new GraphicsPath();
     moon.AddArc(614,62,74,74,53,254);
     moon.AddArc(634,64,60,70,286,-212);
     moon.CloseFigure();
     g.FillPath(gold,moon);
     g.FillPolygon(gold,poly(678,99,13,5,4));
    }
   } else {
   g.DrawPolygon(p(174,3),poly(651,99,42,17,8));
   g.FillPolygon(new SolidBrush(at(light,150)),poly(651,99,20,8,4)); }
   g.Restore(bak);
  }
  for(int j=0;j<16;j++){
   double theta=j*Math.PI/8;
   var tri=new PointF[]{pt(375,525,theta-.23,196),pt(375,525,theta,j%2==0?288:242),pt(375,525,theta+.23,196)};
   g.FillPolygon(new SolidBrush(at(mul(color,.32),136)),tri);g.DrawPolygon(p(169,3),tri);
   var q=pt(375,525,theta,j%2==0?255:225);
   g.FillEllipse(new SolidBrush(at(light,224)),q.X-4,q.Y-4,8,8);
  }
  circle(375,525,206,p(185,3));circle(375,525,199,p(140,2));
  circle(375,525,183,new Pen(mul(color,.55),26));
  for(int i=0;i<96;i++){
   double a1=i*Math.PI/48;
   g.DrawLine(p(i%4==0?225:139,i%4==0?3:2),pt(375,525,a1,175),pt(375,525,a1,i%4==0?194:187));
  }
  mark(375,525,164);
  mark(98,98,54);
  mark(652,952,54,true);
  g.Dispose();
  var outp=new Bitmap(750,1050);g=Graphics.FromImage(outp);g.SmoothingMode=SmoothingMode.AntiAlias;
  g.FillPath(new TextureBrush(b),round(0,76));outp.Save(name+".png",ImageFormat.Png); g.Dispose();outp.Dispose();b.Dispose();a.Dispose();
 }
 static Color indigo,crimson,antique;
 static Color tint(Color ink,Color target,double original){
  double gray=(ink.R*.35+ink.G*.40+ink.B*.25);
  double excess=Math.Max(0,gray-original);
  var c=mul(target,Math.Min(1.0,gray/original),cl(excess*1.20));
  return Color.FromArgb(ink.A,c);
 }
 static void face(string team,string title) {
  var img=new Bitmap(""+title+".png");
  var basecol=team=="blue"?indigo:crimson;
  for(int y=0;y<img.Height;y++)for(int x=0;x<750;x++) {
   bool titleframe=y<119 && (y>=10 || x<172+y) && (y<33 || y>=94 || x<145 || x>721+Math.Min(20,Math.Min(y-33,94-y)*.6));
   bool rail=y>=653 && (y<680 || x<=25 || x>=725 || y>1000 || (y>765 && y<836 && x<33) || (y>992 && x>224 && x<372));
   if(!titleframe && !rail && !(x<143 && y<136 && y>110 && (x-74)*(x-74)+(y-66)*(y-66)<4900)) continue;
   var c=img.GetPixel(x,y);
   if(c.B<=c.G+2 || c.B<c.R || c.R+9<c.G)continue;
   img.SetPixel(x,y,tint(c,basecol,91));
  }
  // The front stamps share a common embossing. Align to the original print.
  using(var gs=Graphics.FromImage(img)){
   gs.InterpolationMode=InterpolationMode.HighQualityBicubic;
   gs.DrawImage(stamp,7,2,132,132);
  }
  img.Save(team+"-"+title+".png",ImageFormat.Png);img.Dispose();
 }
 public static void Render(string blue,string red,string metal){
  indigo=ColorTranslator.FromHtml(blue);crimson=ColorTranslator.FromHtml(red);antique=ColorTranslator.FromHtml(metal);
  brass=new Bitmap("brass.png");
  card("unit","000",Color.FromArgb(165,163,162));
  card("drifter","43",Color.FromArgb(98,160,136));
  card("token","28",Color.FromArgb(110,146,122));
  card("support","090",Color.FromArgb(173,141,110));
  card("equipment","127",Color.FromArgb(205,164,109));
  foreach(var team in new string[]{"blue","red"}){
   card(team,"produce",antique);
   foreach(var title in new string[]{"shop","mobilize","produce"})face(team,title);
  }
 }
}
