/* A retained detached image with ordinary alpha/stencil mask and crop. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define W 4
#define H 2
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-image-mask-composite:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static int px(const uint8_t*p,int x,int y,int r,int g,int b,int a){
 p+=4*(y*W+x);return abs(p[0]-r)<=2&&abs(p[1]-g)<=2&&abs(p[2]-b)<=2&&abs(p[3]-a)<=2;
}
static CGImageRef rgba(CGColorSpaceRef cs,const uint8_t *p,size_t n){
 CGDataProviderRef d=CGDataProviderCreateWithData(NULL,p,n,NULL);
 CGImageRef i=CGImageCreate(W,H,8,32,20,cs,kCGImageAlphaPremultipliedLast,d,NULL,false,kCGRenderingIntentRelativeColorimetric);
 CGDataProviderRelease(d);return i;
}
static CGImageRef gray(CGColorSpaceRef cs,const uint8_t *p,bool smooth){
 CGDataProviderRef d=CGDataProviderCreateWithData(NULL,p,2,NULL);
 CGImageRef i=CGImageCreate(2,1,8,8,2,cs,kCGImageAlphaNone,d,NULL,smooth,kCGRenderingIntentDefault);
 CGDataProviderRelease(d);return i;
}
static CGImageRef stencil(const uint8_t *p,const CGFloat *decode){
 CGDataProviderRef d=CGDataProviderCreateWithData(NULL,p,2,NULL);
 CGImageRef i=CGImageMaskCreate(2,1,8,8,2,d,decode,false);
 CGDataProviderRelease(d);return i;
}
int main(void){
 const uint8_t pixels[40]={
  255,0,0,255, 0,128,0,128, 0,0,255,255, 80,40,0,128, 11,22,33,44,
  255,255,255,255, 90,0,0,90, 0,255,255,255, 0,0,128,128, 55,66,77,88
 };
 uint8_t target[W*H*4]={0};
 CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB(),gs=CGColorSpaceCreateDeviceGray();
 CGContextRef c=CGBitmapContextCreate(target,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CGImageRef source=rgba(rgb,pixels,sizeof pixels);
 CGImageRef gmask=gray(gs,(uint8_t[]){255,64},false);
 CGImageRef imask=stencil((uint8_t[]){0,191},NULL);
 CHECK(c&&source&&gmask&&imask&&CGImageIsMask(imask)&&!CGImageIsMask(gmask));
 CGImageRef a=CGImageCreateWithMask(source,gmask),b=CGImageCreateWithMask(source,imask);
 CHECK(a&&b&&!CGImageIsMask(a)&&CGImageGetWidth(a)==4&&CGImageGetHeight(a)==2);
 CHECK(CGImageGetRenderingIntent(a)==kCGRenderingIntentRelativeColorimetric);
 CHECK(!CGImageCreateWithMask(a,gmask));
 CGContextSetInterpolationQuality(c,kCGInterpolationNone);
 CGContextDrawImage(c,CGRectMake(0,0,W,H),a);
 CHECK(px(target,0,0,255,0,0,255)&&px(target,1,0,0,128,0,128)&&px(target,2,0,0,0,64,64)&&px(target,3,0,20,10,0,32));
 CHECK(px(target,0,1,255,255,255,255)&&px(target,2,1,0,64,64,64)&&px(target,3,1,0,0,32,32));
 uint8_t expected[W*H*4];memcpy(expected,target,sizeof expected);memset(target,0,sizeof target);
 CGImageRelease(imask);CGImageRelease(gmask);
 CGContextDrawImage(c,CGRectMake(0,0,W,H),b);CHECK(!memcmp(target,expected,sizeof target));
 CGImageRef crop=CGImageCreateWithImageInRect(b,CGRectMake(2,0,2,2));CHECK(crop);
 CGImageRelease(b);CGImageRelease(a);
 memset(target,0,sizeof target);CGContextDrawImage(c,CGRectMake(0,0,2,2),crop);
 CHECK(px(target,0,0,0,0,64,64)&&px(target,1,0,20,10,0,32));CGImageRelease(crop);
 /* A reversed stencil decode switches the polarity once, not twice. */
 CGImageRef reverse=stencil((uint8_t[]){0,255},(CGFloat[]){1,0});
 CGImageRef rev=CGImageCreateWithMask(source,reverse);CHECK(rev);CGImageRelease(reverse);
 memset(target,0,sizeof target);CGContextDrawImage(c,CGRectMake(0,0,W,H),rev);
 CHECK(px(target,0,0,0,0,0,0)&&px(target,2,0,0,0,255,255));CGImageRelease(rev);
 /* Bilinear scaling of the mask is independent of source interpolation. */
 CGImageRef ramp=gray(gs,(uint8_t[]){0,255},true);
 CGImageRef smooth=CGImageCreateWithMask(source,ramp);CHECK(smooth);CGImageRelease(ramp);CGImageRelease(source);
 memset(target,0,sizeof target);CGContextDrawImage(c,CGRectMake(0,0,W,H),smooth);
 CHECK(px(target,0,0,0,0,0,0)&&px(target,1,0,0,32,0,32)&&px(target,2,0,0,0,191,191)&&px(target,3,0,80,40,0,128));
 CGImageRelease(smooth);CGColorSpaceRelease(rgb);CGColorSpaceRelease(gs);CGContextRelease(c);
 puts("PASS cg-image-mask-composite: alpha/stencil polarity, source alpha, scale, decode, independent crop and ownership");return 0;
}
