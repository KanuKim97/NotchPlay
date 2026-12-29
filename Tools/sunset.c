// Seamless 12-second sunset drive. Pipe RGB frames into ffmpeg.
#include <math.h>
#include <stdio.h>
#define W 768
#define H 432
unsigned char rgb[H][W][3];
double clamp(double a){return fmin(1,fmax(0,a));}
int main(void){
 for(int frame=0; frame<360; frame++){
  double t=frame/360., angle=2*M_PI*t;
  for(int i=0;i<W;i++){
   double x=i-W/2, u=x/95;
   double ridge=232+32*sin(u*2)+13*sin(u*6)+5*cos(u*19)+2*sin(u*50)-fabs(x)*.17;
   double near=279+17*cos(u*3)+8*sin(u*9)+2*sin(u*42)-fabs(x)*.24;
   for(int y=0;y<H;y++){
    double a=clamp(y/245.), d=hypot(x,y-155), glow=clamp(1-d/210);
    double r=28+215*a+80*glow,g=14+38*a+60*glow,b=80+72*a;
    unsigned hash=(unsigned)(i+y*W)*2654435761u;
    if(y<137 && hash%1249==0) {r=g=b=175+75*cos(angle+i);}
    if(d<82 && (y<151 || y%13> (y-150)/13)){r=255;g=246-.84*(y-73);b=148-.43*(y-73);}
    if(y>ridge){r=90;g=32;b=121;}
    if(y>near){r=34;g=18;b=72;}
    if(y>=263){
     double z=(y-262.)/170, bend=64*sin(angle)*(1-z)*z;
     double w=fabs(x-bend)/z, phase=3/z-12*t;
     double stripe=phase-floor(phase);
     r=27;g=14;b=56;
     if(w>275){
      double grid=fabs(remainder(w,82));
      if(grid<1.7 || stripe<.05){r=164;g=46;b=157;}
     } else {
      r+=z*23;b+=z*30;
      if(w>262){r=255;g=54;b=146;}
      if(fabs(w-89)<5 && stripe<.48){r=255;g=199;b=147;}
     }
    }
    rgb[y][i][0]=fmin(255,r); rgb[y][i][1]=g; rgb[y][i][2]=b;
   }
  }
  fwrite(rgb,1,sizeof rgb,stdout);
 }
}
