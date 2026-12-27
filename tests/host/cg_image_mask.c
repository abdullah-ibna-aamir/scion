/* Independent reference for ordinary byte masks, premultiplied modulation,
 * color-key ranges and padded/cropped bounded image buffer layouts. */
#include "../../src/appkit/cgimage_mask_model.h"
#include "../../src/appkit/cgbitmap_sampling.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
typedef struct{float rgba[2][4];} Ramp;
static void texel(const void *p,int x,int y,float out[4]){
 (void)y;x=x<0?0:x>1?1:x;const Ramp *r=p;for(int k=0;k<4;k++)out[k]=r->rgba[x][k];
}
int main(void){
 unsigned maskcases=0,keycases=0,layoutcases=0,scalecases=0;
 for(int v=0;v<256;v++){
  assert(mw_image_stencil8((uint8_t)v,0,1)==255-v&&mw_image_stencil8((uint8_t)v,1,0)==v);
  for(int a=0;a<256;a++){
    float rgba[]={a/255.f,a/255.f*.5f,0,a/255.f};mw_image_apply_alpha(rgba,v/255.f);
    int ref=(a*v+127)/255,r=(int)floorf(rgba[0]*255+.5f),alpha=(int)floorf(rgba[3]*255+.5f);
    assert(r==ref&&alpha==ref&&fabs(rgba[1]-rgba[0]*.5)<1e-7);
    maskcases++;
  }
 }
 const int off[]={2,1,0};
 for(int r=0;r<256;r+=7)for(int g=0;g<256;g+=7)for(int b=0;b<256;b+=7){
  uint8_t p[]={(uint8_t)b,(uint8_t)g,(uint8_t)r,255};double bounds[]={14,98,63,189,35,126};
  assert(mw_image_key_bounds(bounds,3));
  bool expected=r>=14&&r<=98&&g>=63&&g<=189&&b>=35&&b<=126;
  assert(mw_image_key_matches(p,off,bounds,3)==expected);keycases++;
 }
 for(int x=0;x<256;x++){uint8_t p=(uint8_t)x;int o=0;double bounds[]={64,128};assert(mw_image_key_matches(&p,&o,bounds,1)==(x>=64&&x<=128));keycases++;}
 assert(!mw_image_key_bounds((double[]){-1,42},1)&&!mw_image_key_bounds((double[]){50,42},1)&&!mw_image_key_bounds((double[]){0,256},1));
 for(size_t w=1;w<=12;w++)for(size_t h=1;h<=12;h++)for(size_t bytes=1;bytes<=4;bytes++)for(size_t stride=1;stride<=50;stride++)for(size_t offset=0;offset<=6;offset++){
  size_t needed=offset+(h-1)*stride+w*bytes;
  assert(mw_image_layout_valid(w,h,bytes,stride,offset,needed)==(stride>=w*bytes));
  assert(!mw_image_layout_valid(w,h,bytes,stride,offset,needed-1));layoutcases++;
 }
 assert(!mw_image_layout_valid(SIZE_MAX,2,4,4,0,64)&&!mw_image_layout_valid(2,SIZE_MAX,4,8,0,64));
 Ramp ramp={{{0,0,0,0},{1,1,1,1}}};
 for(int w=1;w<=1000;w++)for(int x=0;x<w;x++){
  float result[4];double u=(x+.5)*2/w;
  mw_bitmap_sample(&ramp,texel,u,.5,false,result);
  double expected=fmax(0,fmin(1,u-.5));
  assert(fabs(result[0]-expected)<1e-6);scalecases++;
 }
 printf("PASS mask alpha=%u; byte color key=%u; provider bounds=%u; scaled mask samples=%u\n",maskcases,keycases,layoutcases,scalecases);
}
