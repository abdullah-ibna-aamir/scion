/* Independent synthesized circle intersections and vector blend invariants. */
#include "../../src/appkit/cgradial_model.h"
#include "../../src/appkit/cgvectorblend_model.h"
#include <assert.h>
#include <stdio.h>
int main(void){
 unsigned geo=0,colors=0;double t;
 for(int rev=0;rev<2;rev++)for(int vx=-4;vx<=4;vx++)for(int vy=-4;vy<=4;vy++)for(int j=1;j<40;j++)for(int a=0;a<9;a++){
    double u=j/40.,r0=rev?20:2,r1=rev?2:20,r=r0+(r1-r0)*u;
    double x=u*vx+r*cos(a*.7),y=u*vy+r*sin(a*.7);
    assert(mw_radial_t(x,y,vx,vy,r0,r1,0,&t)&&fabs(t-u)<2e-12);geo++;
 }
 /* Two valid roots, latest applicable wins. Equal speed/radius derivative is linear. */
 assert(mw_radial_t(4,0,8,0,2,2,0,&t)&&fabs(t-.75)<1e-12);
 assert(mw_radial_t(4,0,8,0,1,9,0,&t)&&fabs(t-.1875)<1e-12);
 assert(!mw_radial_t(0,0,0,0,1,9,0,&t));
 assert(mw_radial_t(0,0,0,0,1,9,1,&t)&&t<0);
 assert(!mw_radial_t(0,20,8,0,2,2,3,&t));
 for(int a=0;a<125;a++)for(int j=0;j<125;j++){
    MWBlendRGB b={{a%5*.25,(a/5)%5*.25,(a/25)*.25}},s={{j%5*.25,(j/5)%5*.25,(j/25)*.25}};
    for(int mode=12;mode<=15;mode++){
      MWBlendRGB c=mw_vector_color(mode,b,s);double L=mode==15?mw_blend_lum(s):mw_blend_lum(b);
      assert(fabs(mw_blend_lum(c)-L)<1e-12);
      for(int k=0;k<3;k++)assert(c.c[k]>=-1e-12&&c.c[k]<=1+1e-12);
      double sat=mw_blend_sat(c);if(sat>1e-12){
        MWBlendRGB h=(mode==12||mode==14)?s:b;
        for(int k=0;k<3;k++)assert(fabs((c.c[k]-mw_blend_min(c))/sat-(h.c[k]-mw_blend_min(h))/mw_blend_sat(h))<1e-10);
      }
      colors++;
    }
 }
 printf("PASS radial geometry: %u synthesized circle intersections plus degeneracy and option checks; vector blends: %u luminance/hue/range comparisons\n",geo,colors);
}
