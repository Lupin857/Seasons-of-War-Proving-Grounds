using System;
using System.Drawing;
using System.Drawing.Drawing2D;

// Coordinates are relative to the center of a 328px medallion.
// Rasterize once at 3x, then sample that master at each printed size.
static class Stamp {
 static Color Shade(Color c, double v) {
  return Color.FromArgb(Math.Min(255,(int)(v*c.R)),Math.Min(255,(int)(v*c.G)),Math.Min(255,(int)(v*c.B)));
 }
 static void Metal(Graphics g,GraphicsPath p,Color c,Bitmap wear) {
  var state=g.Save();
  g.TranslateTransform(0,3);
  using(var sh=new Pen(Color.FromArgb(170,8,6,4),6)){sh.LineJoin=LineJoin.Round;g.DrawPath(sh,p);}
  g.Restore(state);
  using(var ink=new LinearGradientBrush(new Point(-65,-112),new Point(65,112),Shade(c,1.22),Shade(c,.79))){
   ink.InterpolationColors=new ColorBlend{Positions=new float[]{0,.26f,.59f,.88f,1},Colors=new[]{Shade(c,1.18),Shade(c,.95),Shade(c,.84),Shade(c,1.07),Shade(c,.88)}};
   g.FillPath(ink,p);
  }
  var clip=g.Save();g.SetClip(p,CombineMode.Intersect);
  g.DrawImage(wear,-164,-164,328,328);
  g.TranslateTransform(0,1);
  using(var edge=new Pen(Color.FromArgb(135,255,246,220),3)){edge.LineJoin=LineJoin.Round;g.DrawPath(edge,p);}
  g.Restore(clip);
  using(var edge=new Pen(Shade(c,.6),1.3f)){edge.LineJoin=LineJoin.Round;g.DrawPath(edge,p);}
 }
 static void Disk(Graphics g,int r,Color c,Bitmap wear){
  using(var p=new GraphicsPath()){p.AddEllipse(-r,-r,r*2,r*2);Metal(g,p,c,wear);}
 }
 static void Helmet(GraphicsPath p) {
  p.AddBezier(0,-119,13,-95,76,-101,87,-25);
  p.AddBezier(87,-25,104,16,66,10,91,73);
  p.AddLine(91,73,30,119);
  p.AddLine(30,119,23,50);
  p.AddBezier(23,50,20,20,79,36,79,-4);
  p.AddBezier(79,-4,79,-26,27,-15,0,-12);
  p.AddBezier(0,-12,-27,-15,-79,-26,-79,-4);
  p.AddBezier(-79,-4,-79,36,-20,20,-23,50);
  p.AddLine(-23,50,-30,119);
  p.AddLine(-30,119,-91,73);
  p.AddBezier(-91,73,-66,10,-104,16,-87,-25);
  p.AddBezier(-87,-25,-76,-101,-13,-95,0,-119);
  p.CloseFigure();
 }
 static void Tent(Graphics g,GraphicsPath p,Color c,Bitmap wear){
  p.AddBezier(-107,-17,-90,-35,-47,-51,-28,-59);
  p.AddLine(-28,-59,-28,-73);
  p.AddBezier(-28,-73,-14,-79,14,-79,28,-73);
  p.AddLine(28,-73,28,-59);
  p.AddBezier(28,-59,47,-51,90,-35,107,-17);
  p.AddLine(107,-17,107,58);
  p.AddBezier(107,58,88,69,56,73,20,76);
  p.AddLine(20,76,20,18);p.AddLine(20,18,-20,18);p.AddLine(-20,18,-20,76);
  p.AddBezier(-20,76,-56,73,-88,69,-107,58);p.CloseFigure();
  Metal(g,p,c,wear);
  using(var line=new Pen(Shade(c,.35),2.5f)){
   g.DrawBezier(line,-107,-10,-62,5,62,5,107,-10);
   g.DrawLine(line,-28,-59,28,-59);
   g.DrawEllipse(line,-26,-76,52,7);
   foreach(int i in new[]{1,-1}){
    g.DrawLine(line,8*i,-59,42*i,0);g.DrawLine(line,23*i,-59,81*i,-4);
    g.DrawBezier(line,20*i,34,50*i,33,80*i,31,107*i,22);
   }
  }
 }
 public static Bitmap Make(string name,Color c,Bitmap brass) {
  var b=new Bitmap(990,990);
  using(var g=Graphics.FromImage(b))using(var p=new GraphicsPath(FillMode.Winding))using(var wear=new Bitmap(328,328)){
   var rng=new Random(6);
   for(int y=0;y<328;y++)for(int x=0;x<328;x++){
    int value=brass.GetPixel(x+200,y+100).G-148+rng.Next(-13,14);
    wear.SetPixel(x,y,Color.FromArgb(Math.Min(70,Math.Abs(value)),value<0?Color.Black:Color.White));
   }
   g.SmoothingMode=SmoothingMode.AntiAlias;g.TranslateTransform(495,495);g.ScaleTransform(3,3);
   using(var rim=new LinearGradientBrush(new Point(0,-164),new Point(0,164),Shade(c,1.12),Shade(c,.69))){
    g.FillEllipse(rim,-164,-164,328,328);
    g.FillEllipse(Brushes.Black,-154,-154,308,308);
    g.FillEllipse(rim,-152,-152,304,304);
   }
   using(var field=new LinearGradientBrush(new Point(0,-142),new Point(0,142),Color.FromArgb(22,19,18),Color.FromArgb(51,47,44))){
    g.FillEllipse(field,-143,-143,286,286);
    using(var cut=new GraphicsPath()){cut.AddEllipse(-164,-164,328,328);g.SetClip(cut);g.DrawImage(wear,-164,-164,328,328);g.ResetClip();}
    using(var edge=new Pen(Color.FromArgb(95,6,5,4),5))g.DrawEllipse(edge,-143,-143,286,286);
   }
   switch(name) {
    case "unit":case "drifter":Helmet(p);Metal(g,p,c,wear);break;
    case "token":
     p.FillMode=FillMode.Alternate;p.AddPolygon(new Point[]{new Point(0,-112),new Point(70,0),new Point(0,112),new Point(-70,0)});
     p.AddRectangle(new Rectangle(-21,-21,42,42));Metal(g,p,c,wear);break;
    case "support":Tent(g,p,c,wear);break;
    case "equipment":
     Disk(g,74,Shade(c,.78),wear);Disk(g,21,c,wear);Disk(g,15,Shade(c,.77),wear);
     p.AddBezier(-50,53,3,22,73,-11,96,-91);p.AddBezier(96,-91,98,-18,29,16,-43,63);p.CloseFigure();
     p.AddPolygon(new Point[]{new Point(-53,51),new Point(-45,61),new Point(-83,88),new Point(-91,78)});
     Metal(g,p,c,wear);
     // Local x follows the guard. The blade rises along negative y.
     var grip=g.Save();
     g.TranslateTransform(-49,56);g.RotateTransform(55);
     using(var guard=new GraphicsPath()){
      guard.AddBezier(-34,-9,-27,-9,-22,-3,-9,-5);
      guard.AddLine(-9,-5,0,-10);guard.AddLine(0,-10,9,-5);
      guard.AddBezier(9,-5,22,-3,27,-9,34,-9);
      guard.AddBezier(34,-9,30,-1,19,3,9,4);
      guard.AddLine(9,4,0,9);guard.AddLine(0,9,-9,4);
      guard.AddBezier(-9,4,-19,3,-30,-1,-34,-9);
      guard.CloseFigure();Metal(g,guard,c,wear);
     }
     using(var inset=new SolidBrush(Shade(c,.5)))g.FillPolygon(inset,new Point[]{new Point(0,-5),new Point(5,0),new Point(0,5),new Point(-5,0)});
     g.Restore(grip);
     g.TranslateTransform(-86,83);Disk(g,9,c,wear);break;
    default:
     // Three equal spokes radiating from the exact center.
     float inner=(float)(Math.Acos(11.0/37)*180/Math.PI);
     float outer=(float)(Math.Acos(11.0/26)*180/Math.PI);
     for(int i=0;i<3;i++){
      float angle=i*120;
      float cx=(float)(-96*Math.Sin(angle*Math.PI/180));
      float cy=(float)(96*Math.Cos(angle*Math.PI/180));
      p.AddArc(cx-26,cy-26,52,52,angle-outer,180+2*outer);
      p.AddArc(-37,-37,74,74,angle+180-inner,2*inner-60);
     }
     p.CloseFigure();p.StartFigure();p.AddArc(-18,-18,36,36,0,-360);p.CloseFigure();Metal(g,p,c,wear);break;
   }
  }
  return b;
 }
}


