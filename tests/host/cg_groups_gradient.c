/* Deterministic host checks of the production ordinary blend/geometry math.
 * Independent double reference; no native guest execution implied. */
#include "../../src/appkit/cgtransparency_model.h"
#include "../../src/appkit/nsgradient_geometry.h"
#include <assert.h>
#include <stdio.h>
#include <float.h>
int main(void) {
 size_t stride=0,bytes=0;
 assert(mw_group_surface_size(101,17,&stride,&bytes)&&stride==404&&bytes==6868);
 assert(!mw_group_surface_size(0,17,&stride,&bytes)&&!mw_group_surface_size(SIZE_MAX,2,&stride,&bytes));
 assert(!mw_group_surface_size(16,SIZE_MAX,&stride,&bytes));
 uint8_t mask[256];for(unsigned i=0;i<256;i++)mask[i]=i;
 mw_group_inner_clip(mask,256);assert(!mask[0]);for(int i=1;i<256;i++)assert(mask[i]==255);
 unsigned groups=0,geometry=0,stops=0;
 const float red[]={1,0,0,1},blue[]={0,0,1,1};
 for(int a=0;a<=64;a++)for(int clip=0;clip<=64;clip++)for(int back=0;back<=16;back++){
    float group[4]={0},target[4]={0,back/16.f,0,back/16.f};
    mw_group_source_over(red,group,1,1);mw_group_source_over(blue,group,1,1);
    assert(group[0]==0 && group[2]==1 && group[3]==1);
    mw_group_source_over(group,target,a/64.f,clip/64.f);
    double t=(double)a*clip/4096.,d=back/16.;
    assert(fabs(target[0])<1e-6&&fabs(target[1]-d*(1-t))<1e-6&&fabs(target[2]-t)<1e-6&&fabs(target[3]-(t+d*(1-t)))<1e-6);groups++;
 }
 for(int w=1;w<=40;w+=3)for(int h=1;h<=40;h+=3)for(int angle=-360;angle<=360;angle+=5){
    MWGradientPoint a,b; assert(mw_nsgradient_axial(-7,3,w,h,angle,&a,&b));
    double dx=b.x-a.x,dy=b.y-a.y,min=DBL_MAX,max=-DBL_MAX;
    for(int i=0;i<2;i++)for(int j=0;j<2;j++){
      double t=((-7+i*w-a.x)*dx+(3+j*h-a.y)*dy)/(dx*dx+dy*dy);
      if(t<min)min=t;
      if(t>max)max=t;
    }
    assert(fabs(min)<1e-12&&fabs(max-1)<1e-12);geometry++;
 }
 for(int w=1;w<20;w++)for(int h=1;h<20;h++)for(int rx=-4;rx<=4;rx++)for(int ry=-4;ry<=4;ry++){
    MWGradientPoint c; double r;assert(mw_nsgradient_radial(3,4,w,h,rx*.25,ry*.25,&c,&r));
    double max=0;for(int i=0;i<2;i++)for(int j=0;j<2;j++){double v=hypot(3+i*w-c.x,4+j*h-c.y);if(v>max)max=v;}
    assert(fabs(r-max)<1e-12);geometry++;
 }
 double raw[]={1,0,0,0, 0,1,0,1, 0,0,1,.25};MWGradientStop s[3];assert(mw_gradient_stops(s,raw,NULL,3,3));
 for(int i=0;i<=1000;i++){double t=i/1000.,rgba[4];float p[4];mw_gradient_components(s,3,t,rgba);mw_gradient_sample(s,3,t,p);
    double u=t<.5?t*2:(t-.5)*2;
    double e[4]={t<.5?1-u:0,t<.5?u:1-u,t<.5?0:u,t<.5?u:1-u*.75};
    for(int k=0;k<4;k++){assert(fabs(rgba[k]-e[k])<1e-12);assert(fabs(p[k]-e[k]*(k==3?1:e[3]))<1e-6);}stops++;
 }
 printf("PASS group blend: %u cases; NSGradient axis/radius: %u cases; straight and premultiplied stop interpolation: %u cases\n",groups,geometry,stops);
}
