// Tinglan. A perspective, articulated relief and a separate corneal/lid pass.
// All coordinates are in a 1254-unit design square. The model is local to the
// widget. No global hooks, screen capture, helper process, or network I/O.
using System;
using System.Diagnostics;
using System.Windows;
using System.Windows.Media;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Tinglan {
    static class Fn {
        public static double Clamp(double v,double a,double b){return v<a?a:(v>b?b:v);}
        public static double Smooth(double a,double b,double t){
            double v=Clamp((t-a)/(b-a),0,1);return v*v*(3-2*v);
        }
        public static double Lerp(double a,double b,double t){return a+(b-a)*t;}
        public static double Sqr(double a){return a*a;}
        public static double Bell(double u,double v){return Math.Exp(-u*u-v*v);}
        public static uint Mix(uint a,uint b,int amount) {
            uint k=(uint)amount,inv=256-k;
            uint rb=((a&0xff00ff)*inv+(b&0xff00ff)*k)>>8;
            uint ag=(((a>>8)&0xff00ff)*inv+((b>>8)&0xff00ff)*k);
            return (rb&0xff00ff)|(ag&0xff00ff00);
        }
        public static uint Sample(uint[] tex,int n,double x,double y) {
            x=Clamp(x,0,n-1.002);y=Clamp(y,0,n-1.002);
            int u=(int)x,v=(int)y,p=v*n+u;
            int tx=(int)((x-u)*256),ty=(int)((y-v)*256);
            return Mix(Mix(tex[p],tex[p+1],tx),Mix(tex[p+n],tex[p+n+1],tx),ty);
        }
    }

    // Every channel has a different response. Semi-implicit integration runs
    // at a fixed upper step even after the WPF dispatcher stalls or is hidden.
    sealed class Spring {
        public double X,V;
        public void Step(double target,double f,double drag,double dt) {
            V+=(f*f*(target-X)-2*drag*f*V)*dt;X+=V*dt;
        }
    }

    // The upper and lower lids are different surfaces. The iris slides on a
    // sphere behind their aperture, with a fixed specular point in world light.
    // Silhouette anchors are listed from the outer corner to the tear duct.
    sealed class Eye {
        readonly double cx,cy,rx,ry,lash;
        readonly double[] curve;
        readonly uint skin;
        readonly bool reversed;
        public Eye(double x,double y,double r,double v,double thickness,uint tone,params double[] points) {
            cx=x;cy=y;rx=r;ry=v;lash=thickness;curve=points;skin=tone;
            reversed=points[0]>points[points.Length-3];
        }
        double At(double x,int channel) {
            int last=curve.Length-3,i=0;
            while(i+3<last && (reversed?x<curve[i+3]:x>curve[i+3]))i+=3;
            int a=Math.Max(0,i-3),b=Math.Min(last,i+6);
            double d=curve[i+3]-curve[i],t=Fn.Clamp((x-curve[i])/d,0,1);
            double p=curve[i+channel],q=curve[i+3+channel];
            double m=(q-curve[a+channel])/(curve[i+3]-curve[a])*d;
            double n=(curve[b+channel]-p)/(curve[b]-curve[i])*d;
            return p+(q-p)*t*t*(3-2*t)+m*t*(1-t)*(1-t)+n*t*t*(t-1);
        }
        public void Paint(uint[] tex,uint[] buf,int width,double gazeX,double gazeY,double blink,double t) {
            int z=curve.Length-3;
            double a=curve[0],b=curve[z],s=1254.0/width;
            double gx=gazeX*rx*.205,gy=gazeY*ry*.115;
            double irisSqueeze=1-.025*gazeX*gazeX;
            int lo=(int)(Math.Min(a,b)/s),hi=Math.Min(width-1,(int)(Math.Max(a,b)/s));
            for(int i=lo;i<=hi;i++){
                double x=(i+.5)*s;
                double u=Fn.Clamp((x-a)/(b-a),0,1);
                double top=At(x,1),btm=At(x,2);
                double span=btm-top;if(span<.5)continue;
                double arch=Math.Sin(Math.PI*u);
                double side=Fn.Smooth(0,.13,u)*Fn.Smooth(1,.89,u);
                double ink=Math.Min(span*.5,lash*(.38+.62*arch));
                double scleraTop=top+ink,scleraBottom=btm-5*side;
                double closed=Fn.Lerp(curve[1],curve[z+1],u)+ry*.58*arch;
                closed=Fn.Clamp(closed,top+ink*.34,btm-1);
                double lid=Fn.Lerp(scleraTop,closed,blink);
                double lower=Fn.Lerp(scleraBottom,closed,blink);
                double thick=ink*(1-.49*blink);
                double upperEdge=lid-thick;
                double cover=Fn.Smooth(0,.18,blink);
                double outerTail=1-Fn.Smooth(.05,.32,u);
                double pad=(5+lash*.70)*side;
                int start=Math.Max(0,(int)((top-pad)/s)-1);
                int end=Math.Min(width-1,(int)((btm+18*side)/s)+1);
                double off=(x-cx-gx)/rx/irisSqueeze;
                double origX=(x-cx)/rx;
                double sampleX=cx+off*rx;
                double upperLimit=At(sampleX,1)+ink+2;
                double lowerLimit=At(sampleX,2)-5;
                double blinkFade=Fn.Smooth(.03,.21,blink);
                for(int j=start;j<=end;j++){
                    double y=(j+.5)*s;
                    int ix=j*width+i;
                    uint color=tex[ix];
                    double oldY=(y-cy)/ry,dy=(y-cy-gy)/ry;
                    double circle=off*off+dy*dy;
                    // Only the interior of the aperture follows the eye. This
                    // keeps the kohl line, hair and sclera stationary.
                    if(y>scleraTop && y<scleraBottom && Math.Abs(origX)<1.39 && u>.12 && u<.93 && span>lash*1.6){
                        double eyeWeight=Fn.Smooth(scleraTop,scleraTop+4,y)*Fn.Smooth(scleraBottom,scleraBottom-4,y);
                        double fade=Fn.Smooth(.05,.19,Math.Abs(gazeX)*.18+Math.Abs(gazeY)*.10);
                        if(circle<1.08 && lowerLimit>upperLimit) {
                            double sy=Fn.Clamp(y-gy,upperLimit,lowerLimit);
                            uint c=Fn.Sample(tex,width,sampleX/s-.5,sy/s-.5);
                            color=Fn.Mix(color,c,(int)(255*eyeWeight*Fn.Smooth(1.08,.95,circle)));
                        }
                        if(circle>.96 && origX*origX+oldY*oldY<1.15) {
                            uint sclera=Fn.Mix(0xffe0d8df,0xfffffcfb,(int)(256*Fn.Smooth(scleraTop,scleraBottom,y)));
                            color=Fn.Mix(color,sclera,(int)(255*eyeWeight*Fn.Smooth(.96,1.07,circle)*fade));
                        }
                        if(circle<.9) {
                            double spot=Fn.Sqr((x-cx+rx*.29-gx*.32)/(rx*.074))+Fn.Sqr((y-cy-ry*.37-gy*.2)/(ry*.083));
                            if(spot<1)color=Fn.Mix(color,0xfffff7d4,(int)((1-spot)*(136+45*Math.Sin(3*t))));
                        }
                    }
                    if(cover>0) {
                        double frame=Fn.Smooth(top-pad-2,top-1,y)*Fn.Smooth(btm+18*side+2,btm+2*side,y)*Fn.Smooth(0,.051,u)*Fn.Smooth(1,.96,u);
                        if(y<lid+s || y>lower-s){
                            // Flesh under the falling lash is gently shaded.
                            double shade=Fn.Smooth(top-5,btm+14,y)*(.6+.4*arch);
                            uint blush=skin==0xfffff0e7?0xffffede6:skin==0xfff4eff1?0xfffbe1df:0xfffcd7ca;
                            uint tone=Fn.Mix(skin,blush,(int)(256*shade));
                            if(y<upperEdge)tone=Fn.Mix(tone,0xffdf997e,(int)(19*Fn.Smooth(upperEdge-12,upperEdge,y)));
                            double conceal=Math.Max(Fn.Smooth(lid+s,lid-s,y),Fn.Smooth(lower-s,lower+s,y));
                            color=Fn.Mix(color,tone,(int)(256*cover*frame*conceal));
                        }
                        double liner=Fn.Smooth(upperEdge-s,upperEdge+s*.3,y)*Fn.Smooth(lid+s,lid-s*.45,y);
                        double tip=Fn.Smooth(0,.04,u)*Fn.Smooth(1,.924,u);
                        if(liner>0){
                            uint kohl=skin==0xfffff0e7?0xff342342:Fn.Mix(0xff25191f,0xff5e342e,(int)(65+74*outerTail));
                            color=Fn.Mix(color,kohl,(int)(256*liner*tip*blinkFade));
                        }
                        if(blink>.07 && blink<.98 && y>=lower-1 && y<=lower+2.5 && y>lid+2)
                            color=Fn.Mix(color,0xff76433a,(int)(155*side*blinkFade));
                        if(blink>.32 && u<.33 && y>=lid-s && y<=lid+10) {
                            double f=(y-lid)/10;
                            double spike=Math.Min(Math.Abs(u-.143+.035*f),Math.Abs(u-.242+.023*f));
                            double taper=Fn.Smooth(.039-.025*f,.006-.015*f,spike)*Fn.Smooth(1,.13,f);
                            color=Fn.Mix(color,0xff3d2326,(int)(238*taper*Fn.Smooth(.32,.85,blink)));
                        }
                    }
                    buf[ix]=color;
                }
            }
        }
    }

    sealed class Anatomy {
        public double X,Y,Chin,Radius,DropX,DropY,DropLength,Wings;
        public bool Sleeping,Animal;
        public Eye Left,Right;
        public Anatomy(double x,double y,double chin,double radius,double dx,double dy,double length,double wings,Eye l,Eye r){
            X=x;Y=y;Chin=chin;Radius=radius;DropX=dx;DropY=dy;DropLength=length;Wings=wings;Left=l;Right=r;
        }
        public static Anatomy For(string key) {
            switch(key){
            case "classic":
                return new Anatomy(626,712,995,398,1019,689,254,0,
                  new Eye(488,804,76,86,26,0xfffff0e7, 342,786,786, 365,772,810, 395,756,835, 420,744,856, 443,736,882, 478,730,895, 520,724,891, 550,723,874, 565,724,847, 575,730,794, 579,739,739),
                  new Eye(797,763,75,83,27,0xfffff0e7, 914,691,691, 892,682,725, 870,680,793, 846,678,826, 807,678,846, 772,679,847, 747,681,839, 725,685,819, 710,691,780, 702,701,701));
            case "xhigh":
                return new Anatomy(627,754,1043,365,929,629,80,1,
                  new Eye(497,813,58,64,20,0xffffe7d9, 365,786,786, 392,777,816, 421,754,852, 461,741,874, 490,738,874, 533,751,868, 552,768,863, 570,803,803),
                  new Eye(768,811,58,65,20,0xffffe7d9, 896,786,786, 868,775,816, 837,751,853, 802,738,874, 770,736,874, 728,751,868, 708,768,862, 692,804,804));
            case "persistent":
                return new Anatomy(629,623,979,323,893,521,62,0,
                  new Eye(506,690,38,37,15,0xffffe6d9, 394,669,669, 416,667,684, 439,656,702, 467,650,718, 500,650,722, 532,657,719, 553,672,715, 573,701,701),
                  new Eye(755,686,38,37,15,0xffffe6d9, 864,665,665, 843,662,679, 817,651,702, 789,648,715, 756,649,718, 723,659,716, 704,673,714, 686,701,701));
            case "high":
                return new Anatomy(625,759,1026,360,936,623,89,1,
                  new Eye(491,834,61,54,18,0xffffe6da, 355,809,809, 381,804,840, 400,794,864, 428,786,883, 470,781,890, 508,784,885, 543,798,878, 566,826,826),
                  new Eye(767,834,61,54,18,0xffffe6da, 896,809,809, 872,804,840, 853,794,864, 825,786,883, 784,781,890, 748,784,885, 709,798,878, 690,826,826));
            case "max":
                return new Anatomy(630,637,982,321,905,577,74,.57,
                  new Eye(507,713,42,41,17,0xffffe8d9, 397,704,704, 421,689,711, 444,666,732, 468,660,751, 495,656,755, 528,661,749, 553,681,743, 572,713,713),
                  new Eye(752,711,42,41,17,0xffffe8d9, 864,700,700, 841,685,708, 818,665,731, 794,658,750, 767,654,753, 736,659,749, 706,678,744, 688,712,712));
            case "ultra":
                return new Anatomy(661,612,955,322,918,513,70,0,
                  new Eye(541,679,37,34,14,0xffffe5d9, 430,653,653, 455,651,667, 475,643,687, 501,641,708, 537,641,710, 564,650,707, 586,664,701, 606,691,691),
                  new Eye(780,679,37,34,14,0xffffe5d9, 886,653,653, 862,650,670, 839,642,688, 816,640,706, 786,641,709, 755,648,704, 732,666,702, 714,693,693));
            default:throw new ArgumentException("Unknown Tinglan stage");
            }
        }
    }

    // Rig vertices carry analytic rest depth and blend weights for the body,
    // curved skull, horn roots, chain of locks, ear jewel and two folding wings.
    struct Vertex {
        public double X,Y,Z,U,V,Head,Lock,Front,Wing,Bell,Pendant,Tail,Root,Light,Side;
        public int Link;
        public double LinkWeight;
    }
    struct ScreenVertex {public double X,Y,Inv,Tu,Tv;}
    public sealed class Portrait {
        const double Focal=2580.0, Design=1254.0;
        const int N=48;
        readonly int size,tw;
        readonly Anatomy face;
        readonly uint[] original,tex,pixels;
        readonly Vertex[] vertices=new Vertex[(N+1)*(N+1)];
        readonly ScreenVertex[] projected=new ScreenVertex[(N+1)*(N+1)];
        readonly Spring lookX=new Spring(),lookY=new Spring(),turn=new Spring(),tilt=new Spring(),lean=new Spring();
        readonly Spring chain=new Spring(),fly=new Spring(),tail=new Spring();
        readonly Spring[] hair={new Spring(),new Spring(),new Spring(),new Spring(),new Spring()};
        double time,blink,breath,previousYaw,previousRoll,glanceX,glanceY,impulse;
        double nextBlink=1.93,blinkSince=-100,secondBlink=-1,blinkDuration=.215;
        double yawCos,yawSin,rollCos,rollSin,pitchCos,pitchSin;
        int count=0;
        readonly Random random=new Random(83491);
        public string Key {get;private set;}
        public WriteableBitmap Frame {get;private set;}
        public double LookX {get{return lookX.X;}}
        public double LookY {get{return lookY.X;}}
        public double Yaw {get{return turn.X;}}
        public double LockEnd {get{return hair[4].X;}}
        public double Blink {get{return blink;}}
        public double Phase {get{return time;}}
        public int Count {get{return count;}}
        public Portrait(BitmapSource portrait,string pose,int displaySize) {
            Key=pose;face=Anatomy.For(pose);
            size=Math.Max(200,Math.Min(768,displaySize));
            tw=size>455?836:(size>315?627:418);
            tex=new uint[tw*tw];original=new uint[tw*tw];pixels=new uint[size*size];
            var source=new FormatConvertedBitmap(portrait,PixelFormats.Pbgra32,null,0);
            var small=new TransformedBitmap(source,new ScaleTransform(tw/(double)portrait.PixelWidth,tw/(double)portrait.PixelHeight));
            if(small.PixelWidth!=tw || small.PixelHeight!=tw)throw new InvalidOperationException("Unexpected texture size.");
            small.CopyPixels(original,tw*4,0);
            Array.Copy(original,tex,tex.Length);
            Frame=new WriteableBitmap(size,size,96,96,PixelFormats.Pbgra32,null);
            for(int j=0;j<=N;j++)for(int i=0;i<=N;i++){
                double x=i*Design/N,y=j*Design/N;
                vertices[j*(N+1)+i]=Bind(x,y);
            }
            Advance(.001,0,0,false,0);
        }
        Vertex Bind(double x,double y) {
            var v=new Vertex();
            double dx=(x-face.X)/face.Radius,dy=(y-face.Y)/(face.Chin-face.Y+35);
            double away=Math.Abs(dx);
            double side=x>face.X?1:-1;
            double skull=Math.Sqrt(Math.Max(0,1-dx*dx*.82-dy*dy*.87));
            double jaw=face.Chin-(face.Animal?54:110)*Math.Min(1.15,dx*dx);
            double head=1-Fn.Smooth(jaw-30,jaw+140,y);
            if(face.Sleeping)head*=1-Fn.Smooth(734,984,x);
            double band=Fn.Smooth(.58,1.27,away);
            double strands=band*Fn.Smooth(face.Y-290,face.Chin+54,y);
            double layer=.5+.5*Math.Sin(.026*x+.004*y);
            double wing=face.Wings*Fn.Smooth(1,1.44,away)*Fn.Smooth(face.Y-92,face.Y+224,y);
            if(face.Sleeping)wing=.66*Fn.Bell((x-990)/192,(y-623)/90);
            // The front of the nose and corneas are closer to the camera than
            // the ears. The horns curve away from the scalp towards the tips.
            double faceZ=-36+203*skull+28*Fn.Bell(dx*6,(dy-.4)*6);
            double hornZ=9-96*Fn.Smooth(face.Y-285,0,y);
            double torsoZ=35+78*Fn.Bell((x-face.X)/318,(y-1190)/375);
            double backZ=-68-53*layer;
            double z=Fn.Lerp(torsoZ,Fn.Lerp(faceZ,hornZ,Fn.Smooth(face.Y-180,face.Y-378,y)),head);
            z=Fn.Lerp(z,backZ,strands*.83);
            z=Fn.Lerp(z,-185,wing);
            double pendant=Fn.Bell((x-face.DropX)/44,(y-face.DropY-face.DropLength*.67)/(face.DropLength*.72));
            double momentum=Fn.Clamp((y-face.DropY)/face.DropLength,0,1);
            double ring=Fn.Bell((x-628)/91,(y-(face.Animal?838:1186))/96);
            double tailW=face.Animal?Fn.Smooth(face.Chin-84,face.Chin+145,y):0;
            double fore=Fn.Bell((x-face.X)/147,(y-face.Y+152)/178);
            double q=1-z/Focal;
            v.X=(x-face.X)*q;v.Y=(y-face.Y)*q;v.Z=z;
            v.U=Fn.Clamp(x/Design*tw-.5,0,tw-1.002);
            v.V=Fn.Clamp(y/Design*tw-.5,0,tw-1.002);
            v.Side=side;
            v.Head=head*(1-.72*strands)*(1-.88*wing);
            v.Lock=(face.Sleeping?.36:1)*strands*(1-wing)*(.52+.48*layer)*(1-tailW);
            v.Front=fore;
            v.Wing=wing;v.Light=layer;
            v.Pendant=pendant*momentum;
            v.Bell=ring*(1-tailW);
            v.Root=face.Animal?1:1-Fn.Smooth(Design-125,Design,y);
            v.Tail=tailW;
            double chainIndex=Fn.Clamp((y-250)/(Design-250)*4,0,3.9999);
            v.Link=(int)chainIndex;v.LinkWeight=chainIndex-v.Link;
            return v;
        }
        public void Tap() {impulse=1; if(!face.Sleeping)nextBlink=time+.075;}
        void Step(double dt,double targetX,double targetY,bool active) {
            time+=dt;double t=time;
            impulse*=Math.Exp(-dt*4.4);
            double arousal=face.Sleeping?.17:1.0;
            if(!active){
                targetX=.23*Math.Sin(t*1.18)+.12*Math.Sin(t*.54)-.14;
                targetY=-.09+.15*Math.Sin(t*.86+.76);
            }
            targetX=Fn.Clamp(targetX,-1,1)*arousal;
            targetY=Fn.Clamp(targetY,-1,1)*arousal;
            lookX.Step(targetX,23,.84,dt);lookY.Step(targetY,22,.83,dt);
            double swing=.010*Math.Sin(t*1.31)+.004*Math.Sin(t*2.43+.19);
            double nod=.0105*Math.Sin(t*1.89+.18);
            turn.Step(.122*targetX+arousal*swing,8.7,.89,dt);
            tilt.Step(.066*targetY+arousal*nod+.041*impulse,8.3,.9,dt);
            lean.Step(.037*targetX+arousal*(.016*Math.Sin(t*1.02)+.004*Math.Sin(t*2.1))-.022*impulse,6.5,.77,dt);
            double ay=(turn.V-previousYaw)/dt,ar=(lean.V-previousRoll)/dt;
            previousYaw=turn.V;previousRoll=lean.V;
            double force=Fn.Clamp(-ay*1.05+ar*3.1,-21,21);
            double wind=4.3*Math.Sin(t*1.79)+2.5*Math.Sin(t*2.45+.21);
            for(int j=0;j<hair.Length;j++){
                double parent=j==0?0:hair[j-1].X;
                double drive=parent*.88+(wind+.76*force)*(j+1)*.225;
                hair[j].Step(drive,11.8-j*.92,.69,dt);
            }
            chain.Step(Fn.Clamp(-19*lean.X+3.7*force+3*Math.Sin(t*2.8),-31,31),9.4,.28,dt);
            fly.Step(Math.Sin(t*1.77+.15)*.073+.016*Math.Sin(t*3.7)+.155*impulse,8.6,.62,dt);
            tail.Step(.062*Math.Sin(t*.83)+.010*Math.Sin(2*t)+.044*impulse,5.1,.71,dt);
            breath=.5-.47*Math.Cos(t*(face.Sleeping?1.52:1.77))-.068*Math.Sin(t*3.33);
            // Close in about 78 ms, pause, and open more gradually. Occasional
            // second blinks and brief changes in fixation avoid metronomic loops.
            if(t>=nextBlink){
                blinkSince=t;blinkDuration=(Key=="classic"?.31:.196)+.052*random.NextDouble();
                bool pair=secondBlink<0 && random.NextDouble()<.19;
                secondBlink=pair?t+.32:-1;
                nextBlink=pair?secondBlink:t+2.7+random.NextDouble()*2.5;
                glanceX=.17*(random.NextDouble()-.5);glanceY=.13*(random.NextDouble()-.5);
            }
            double at=(t-blinkSince)/blinkDuration;
            blink=face.Sleeping?0:(at<.38?Fn.Smooth(0,.38,at):(1-Fn.Smooth(.45,1,at)));
        }
        void Project() {
            double yaw=turn.X,pitch=-tilt.X,roll=lean.X;
            yawCos=Math.Cos(yaw);yawSin=Math.Sin(yaw);
            pitchCos=Math.Cos(pitch);pitchSin=Math.Sin(pitch);
            rollCos=Math.Cos(roll);rollSin=Math.Sin(roll);
            double scale=(face.Animal?.927:.953)*size/Design;
            double jewel=Fn.Clamp(chain.X,-15,15);
            double swing=fly.X;
            for(int k=0;k<vertices.Length;k++){
                Vertex v=vertices[k];
                double x=v.X,y=v.Y,z=v.Z;
                double x1=x*yawCos+z*yawSin,z1=z*yawCos-x*yawSin;
                double y1=y*pitchCos-z1*pitchSin,z2=z1*pitchCos+y*pitchSin;
                double rx=x1*rollCos-y1*rollSin,ry=x1*rollSin+y1*rollCos;
                // Shoulder, face and hanging locks sit at different depths.
                double h=v.Head,b=v.Root;
                double dx=Fn.Lerp(6.6*turn.X,rx-x+41*turn.X,h);
                double dy=Fn.Lerp(0,ry-y+26*tilt.X,h);
                double dz=(z2-z)*h;
                double hairDrive=Fn.Lerp(hair[v.Link].X,hair[v.Link+1].X,v.LinkWeight);
                dx+=v.Lock*(hairDrive+v.Side*(breath-.5)*12.3)+v.Front*hair[1].X*.54;
                dy+=v.Lock*(3.8*v.Light*hairDrive/10+breath*2.2);
                dz+=v.Lock*(18*breath+hairDrive*v.Side*.44);
                dx+=v.Pendant*jewel+v.Bell*jewel*.51;
                dy+=v.Pendant*(.009*jewel*jewel+.98*Math.Sin(time*1.73));
                dx+=v.Wing*v.Side*(Math.Cos(.59+swing)-.83094)*274;
                dy-=v.Wing*swing*268;
                dz+=v.Wing*(Math.Sin(.59+swing)-.55636)*265;
                dx+=v.Tail*(tail.X*109+v.Side*breath*2.4);
                dy+=v.Tail*tail.X*(x*.141);
                double breathe=(face.Sleeping?16.2:10.7)*(breath-.27);
                dy-=breathe*(.95-.43*h-.55*v.Tail);
                dx+=breath*v.Side*(1-h)*(1-v.Tail)*3.2;
                dz+=breath*(1-h)*7.8;
                dy-=impulse*6.8;
                x+=dx*b;y+=dy*b;z+=dz*b;
                // Pinhole projection; rest vertices are back-projected during
                // binding so the neutral expression reproduces the illustration.
                double inv=1/(1-z/Focal);
                double xx=face.X+x*inv,yy=face.Y+y*inv;
                double fill=Key=="persistent"?1+.053*Fn.Smooth(922,1130,yy)*Fn.Smooth(370,620,Math.Abs(xx-627)):1;
                double px=(xx-627)*scale*fill+size*.5-.5;
                double py=(yy-Design)*scale+size-.5-(face.Animal?size*.021:0);
                projected[k]=new ScreenVertex{X=px,Y=py,Inv=inv,Tu=v.U*inv,Tv=v.V*inv};
            }
        }

        // Perspective-correct textured triangles. Shared edges use the same
        // sample coordinates, so the alpha silhouette never splits at a joint.
        void PaintTriangle(ScreenVertex a,ScreenVertex b,ScreenVertex c) {
            double u=b.X-a.X,v=b.Y-a.Y,r=c.X-a.X,s=c.Y-a.Y,det=u*s-v*r;
            if(det<.00001)return;
            double id=1/det,da=s*id,db=-v*id,dc=-r*id,dd=u*id;
            int x0=(int)Math.Max(0,Math.Ceiling(Math.Min(a.X,Math.Min(b.X,c.X))));
            int x1=(int)Math.Min(size-1,Math.Floor(Math.Max(a.X,Math.Max(b.X,c.X))));
            int y0=(int)Math.Max(0,Math.Ceiling(Math.Min(a.Y,Math.Min(b.Y,c.Y))));
            int y1=(int)Math.Min(size-1,Math.Floor(Math.Max(a.Y,Math.Max(b.Y,c.Y))));
            double dy1=b.Inv-a.Inv,dy2=c.Inv-a.Inv,du1=b.Tu-a.Tu,du2=c.Tu-a.Tu,dv1=b.Tv-a.Tv,dv2=c.Tv-a.Tv;
            for(int y=y0;y<=y1;y++){
                double q=(x0-a.X)*da+(y-a.Y)*dc,w=(x0-a.X)*db+(y-a.Y)*dd;
                int address=size*y+x0;
                for(int x=x0;x<=x1;x++,address++,q+=da,w+=db) {
                    if(q<-.00001||w<-.00001||q+w>1.00001)continue;
                    double depth=1.0/(a.Inv+q*dy1+w*dy2);
                    double tx=(a.Tu+q*du1+w*du2)*depth,ty=(a.Tv+q*dv1+w*dv2)*depth;
                    pixels[address]=Fn.Sample(tex,tw,tx,ty);
                }
            }
        }
        void Draw() {
            if(face.Left!=null){
                double gx=Fn.Clamp(lookX.X+glanceX,-1,1),gy=Fn.Clamp(lookY.X+glanceY,-1,1);
                if(Key=="classic"){gx*=.38;gy*=.48;}
                face.Left.Paint(original,tex,tw,gx,gy,blink,time);
                face.Right.Paint(original,tex,tw,gx,gy,blink,time);
            }
            Project();
            Array.Clear(pixels,0,pixels.Length);
            for(int j=0;j<N;j++)for(int i=0;i<N;i++){
                int q=j*(N+1)+i;
                var a=projected[q];var b=projected[q+1];var c=projected[q+N+1];var d=projected[q+N+2];
                PaintTriangle(a,b,d);PaintTriangle(a,d,c);
            }
            Frame.WritePixels(new Int32Rect(0,0,size,size),pixels,size*4,0);
            count++;
        }
        public bool Hit(double u,double v){
            if(!(u>=0 && u<1 && v>=0 && v<1))return false;
            return (pixels[(int)(v*size)*size+(int)(u*size)]>>24)>10;
        }
        public void Advance(double seconds,double x,double y,bool hover,double overrideBlink) {
            double left=Fn.Clamp(seconds,.00001,.15);
            while(left>0){
                double dt=Math.Min(1.0/120,left);
                Step(dt,x,y,hover);
                left-=dt;
            }
            if(overrideBlink>=0 && !face.Sleeping)blink=Fn.Clamp(overrideBlink,0,1);
            Draw();
        }
    }

    // One adaptive clock per widget. All portrait rigs reuse the same clock.
    // Position is sampled in the element's own coordinates (mirroring included).
    public sealed class Player : IDisposable {
        readonly Image image;
        readonly Window win;
        readonly DispatcherTimer timer;
        readonly Stopwatch clock=Stopwatch.StartNew();
        readonly TranslateTransform data=new TranslateTransform();
        readonly TranslateTransform gauge=new TranslateTransform();
        readonly TranslateTransform header=new TranslateTransform();
        readonly TranslateTransform badge=new TranslateTransform();
        readonly SkewTransform cardPlane=new SkewTransform();
        readonly SkewTransform glass=new SkewTransform();
        readonly FrameworkElement panel,meter,row,glance;
        readonly ScaleTransform facing;
        readonly Spring panelX=new Spring(),panelY=new Spring();
        BitmapSource rest;
        Portrait model;
        double last,lastActive,lastComputed;
        bool playing,disposed;
        int samples;
        double totalCost;
        public string Error {get;private set;}
        public bool Enabled {get{return playing && model!=null && !disposed;}}
        public bool Running {get{return Enabled && timer.IsEnabled;}}
        public int Frames {get{return model==null?0:model.Count;}}
        public string Form {get{return model==null?"":model.Key;}}
        public double AverageRenderMs {get{return samples==0?0:Math.Round(totalCost*1000/samples,2);}}
        public Player(Window window,Image target) {
            win=window;image=target;facing=win.FindName("FacingScale") as ScaleTransform;
            panel=window.FindName("QuotaText") as FrameworkElement;
            meter=window.FindName("Solo") as FrameworkElement;
            row=window.FindName("HeaderRow") as FrameworkElement;
            glance=window.FindName("QuotaCharm") as FrameworkElement;
            if(panel!=null){
                var layers=new TransformGroup();
                layers.Children.Add(glass);layers.Children.Add(data);
                panel.RenderTransformOrigin=new Point(.5,.5);panel.RenderTransform=layers;
            }
            var shell=window.FindName("BubbleShape") as FrameworkElement;
            if(shell!=null){shell.RenderTransformOrigin=new Point(.53,.45);shell.RenderTransform=cardPlane;}
            if(meter!=null)meter.RenderTransform=gauge;
            if(row!=null)row.RenderTransform=header;
            if(glance!=null)glance.RenderTransform=badge;
            timer=new DispatcherTimer(DispatcherPriority.Background);
            timer.Interval=TimeSpan.FromMilliseconds(38);timer.Tick+=Tick;
            window.IsVisibleChanged+=VisibilityChanged;
            image.PreviewMouseLeftButtonDown+=Pressed;
            image.MouseEnter+=Entered;
        }
        public void Select(string key,BitmapSource source,int size) {
            if(disposed)return;
            if(model!=null && model.Key==key && Object.ReferenceEquals(source,rest) && Math.Abs(model.Frame.PixelWidth-size)<60)return;
            var next=new Portrait(source,key,size);
            model=next;rest=source;Error="";last=clock.Elapsed.TotalSeconds;
            if(playing)image.Source=model.Frame;
            Reconcile();
        }
        public void Play(bool enabled){
            if(disposed)return;
            playing=enabled;
            if(Enabled)image.Source=model.Frame;
            else if(model!=null && Object.ReferenceEquals(image.Source,model.Frame))image.Source=rest;
            Reconcile();
        }
        public void Clear(){
            Play(false);model=null;rest=null;
        }
        public bool Hit(double x,double y){
            return Enabled && Object.ReferenceEquals(image.Source,model.Frame) && model.Hit(x,y);
        }
        void VisibilityChanged(object sender,DependencyPropertyChangedEventArgs args){Reconcile();}
        void Reconcile(){
            if(Enabled && win.IsVisible){
                if(!timer.IsEnabled){
                    last=clock.Elapsed.TotalSeconds;
                    timer.Start();
                }
            }else{
                timer.Stop();
                data.X=data.Y=gauge.X=gauge.Y=header.X=header.Y=badge.X=badge.Y=0;
                cardPlane.AngleX=cardPlane.AngleY=glass.AngleX=glass.AngleY=0;
            }
        }
        void Entered(object sender,MouseEventArgs e){lastActive=clock.Elapsed.TotalSeconds;}
        void Pressed(object sender,MouseButtonEventArgs e){if(Enabled){model.Tap();lastActive=clock.Elapsed.TotalSeconds;}}
        void Tick(object sender,EventArgs args){
            if(!Enabled || !win.IsVisible){Reconcile();return;}
            try{
                double now=clock.Elapsed.TotalSeconds;
                double dt=Fn.Clamp(now-last,.001,.1);last=now;
                double w=image.ActualWidth,h=image.ActualHeight;
                if(w<=0 || h<=0 || (win.ContextMenu!=null && win.ContextMenu.IsOpen))return;
                var p=Mouse.GetPosition(image);
                double x=2*p.X/w-1,y=2*p.Y/h-1;
                double range=Math.Sqrt(x*x+y*y);
                bool nearby=range<3.65 && !image.IsMouseCaptured;
                if(nearby)lastActive=now;
                bool responsive=now-lastActive<1.4;
                int wait=responsive?28:(model.Key=="low"?65:46);
                if(timer.Interval.TotalMilliseconds!=wait)timer.Interval=TimeSpan.FromMilliseconds(wait);
                if(!nearby){x=0;y=0;}
                else{
                    double f=1.05*(1-Fn.Smooth(2.5,3.65,range));
                    x*=f;y*=f;
                }
                model.Advance(dt,x,y,nearby,-1);
                double tx=0,ty=0;
                if(panel!=null && panel.IsVisible && panel.ActualWidth>0 && panel.ActualHeight>0){
                    Point q=Mouse.GetPosition(panel);
                    tx=Fn.Clamp(2*q.X/panel.ActualWidth-1,-1,1);
                    ty=Fn.Clamp(2*q.Y/panel.ActualHeight-1,-1,1);
                    if(q.X<-50 || q.X>panel.ActualWidth+50 || q.Y<-50 || q.Y>panel.ActualHeight+50)tx=ty=0;
                }
                for(double step=dt;step>0;step-=.008){
                    panelX.Step(tx,13,.84,Math.Min(.008,step));panelY.Step(ty,13,.84,Math.Min(.008,step));
                }
                double direction=1;
                if(facing!=null && facing.ScaleX<0)direction=-1;
                glass.AngleY=.42*panelX.X;glass.AngleX=-.47*panelY.X;
                cardPlane.AngleY=direction*.36*panelX.X;cardPlane.AngleX=-direction*.49*panelY.X;
                data.X=panelX.X*.65;data.Y=panelY.X*.56;
                gauge.X=panelX.X*1.8;gauge.Y=panelY.X*1.5;
                header.X=-panelX.X*1.05;header.Y=-panelY.X*.64;
                badge.X=-model.LookX*.65;badge.Y=-1.02*Math.Sin(model.Phase*1.74)-.54*model.LookY;
                lastComputed=clock.Elapsed.TotalSeconds-now;
                if(samples>=240){totalCost*=.5;samples/=2;}
                samples++;totalCost+=lastComputed;
            }catch(Exception ex){
                Error=ex.GetType().Name+": "+ex.Message;
                Play(false);
            }
        }
        public void Dispose(){
            if(disposed)return;
            Clear();disposed=true;
            timer.Tick-=Tick;win.IsVisibleChanged-=VisibilityChanged;
            image.PreviewMouseLeftButtonDown-=Pressed;image.MouseEnter-=Entered;
        }
    }
}

