/* Independent numeric impulse/reference kernel, translated capture
 * coverage and bounded reusable logical backing dimensions. */
#include "../../src/appkit/cgshadow_model.h"
#include <assert.h>
#include <stdio.h>
int main(void){
 unsigned long kernel=0,shift=0,geometry=0,layer=0;
 float in[15*15],out[15*15];
 for(int w=1;w<=15;w++)for(int h=1;h<=15;h++)for(unsigned radius=0;radius<=5;radius++)for(int axis=0;axis<=1;axis++){
   for(int i=0;i<w*h;i++)in[i]=(float)((i*53+w*23+h*11)%256)/255;
   mw_shadow_box(in,out,w,h,radius,axis);
   for(int y=0;y<h;y++)for(int x=0;x<w;x++){
      double expected=0;for(int k=-(int)radius;k<=(int)radius;k++){
        int i=x+(axis?0:k),j=y+(axis?k:0);
        if(i>=0&&i<w&&j>=0&&j<h)expected+=in[j*w+i];
      }
      expected/=(2*radius+1);
      assert(fabs(out[y*w+x]-expected)<1e-6);kernel++;
   }
 }
 MWShadowBounds b={-3,4,7,9};
 for(int y=0;y<b.h;y++)for(int x=0;x<b.w;x++)in[y*b.w+x]=(float)(x+y)/16;
 for(int y=-6;y<=48;y++)for(int x=-18;x<=30;x++){
    double sx=x*.25-b.x,sy=y*.25-b.y;
    double fx=sx-floor(sx),fy=sy-floor(sy),expected=0;
    int ix=(int)floor(sx),iy=(int)floor(sy);
    for(int j=0;j<2;j++)for(int i=0;i<2;i++)
      if(ix+i>=0&&ix+i<b.w&&iy+j>=0&&iy+j<b.h)
        expected+=in[(iy+j)*b.w+ix+i]*(i?fx:1-fx)*(j?fy:1-fy);
    assert(fabs(mw_shadow_sample(in,b,x*.25,y*.25)-expected)<1e-6);shift++;
 }
 MWShadowBounds rejected;assert(!mw_shadow_bounds(1e8,1e8,1e8+3,1e8+2,0,0,6,6,-1e8,-1e8,2,&rejected));
 assert(mw_shadow_radius(0)==0&&mw_shadow_radius(1)==1&&mw_shadow_radius(5)==3&&mw_shadow_radius(1e6)==128);
 /* Verify that any visible source contribution is within the computed
  * capture extent, even when the source is outside destination clip. */
 for(int sx=-6;sx<=6;sx++)for(int sy=-6;sy<=6;sy++)for(int dx=-6;dx<=6;dx++)for(int dy=-6;dy<=6;dy++)for(unsigned r=0;r<=3;r++){
  MWShadowBounds bounds;
  bool valid=mw_shadow_bounds(sx,sy,sx+3,sy+2,0,0,6,6,dx,dy,r,&bounds);
  for(int y=sy;y<sy+2;y++)for(int x=sx;x<sx+3;x++){
    bool possible=x+dx+(int)(3*r)>=0&&x+dx-(int)(3*r)<6&&y+dy+(int)(3*r)>=0&&y+dy-(int)(3*r)<6;
    if(possible){assert(valid&&x>=bounds.x&&x<bounds.x+bounds.w&&y>=bounds.y&&y<bounds.y+bounds.h);geometry++;}
  }
 }
 for(int a=1;a<=200;a++)for(int c=1;c<=200;c++)for(size_t channels=1;channels<=3;channels+=2){
   size_t w,h;assert(mw_layer_dimensions(a/4.,c/4.,channels,&w,&h));
   assert(w==(size_t)((a+3)/4)&&h==(size_t)((c+3)/4));layer++;
 }
 size_t w,h;assert(!mw_layer_dimensions(0,1,3,&w,&h)&&!mw_layer_dimensions(1,NAN,3,&w,&h)&&!mw_layer_dimensions(1e9,1e9,3,&w,&h));
 printf("PASS shadow box samples=%lu, translated samples=%lu, capture contributions=%lu, layer dimensions=%lu\n",kernel,shift,geometry,layer);
}
