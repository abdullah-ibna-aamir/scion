/* Separate ordinary chroma-key color range extraction from RGB/BGRX and gray. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define W 6
#define H 2
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-image-chroma-key:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static int px(const uint8_t*p,int x,int y,int r,int g,int b,int a){
 p+=4*(y*W+x);return abs(p[0]-r)<=1&&abs(p[1]-g)<=1&&abs(p[2]-b)<=1&&abs(p[3]-a)<=1;
}
static CGImageRef create(CGColorSpaceRef cs,const uint8_t *p,size_t n,size_t w,size_t h,size_t bpp,size_t bpr,CGBitmapInfo f){
 CGDataProviderRef d=CGDataProviderCreateWithData(NULL,p,n,NULL);
 CGImageRef i=CGImageCreate(w,h,8,bpp,bpr,cs,f,d,NULL,false,kCGRenderingIntentPerceptual);
 CGDataProviderRelease(d);return i;
}
int main(void){
 uint8_t target[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB(),gs=CGColorSpaceCreateDeviceGray();
 CGContextRef c=CGBitmapContextCreate(target,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CHECK(c);CGContextSetInterpolationQuality(c,kCGInterpolationNone);
 /* B,G,R,pad with padded rows. Crop away the leading pixel so provider
  * offset and stride cannot be confused with output dimensions. */
 const uint8_t bgra[56]={
  100,100,100,7, 0,180,0,9, 20,255,20,12, 21,240,5,77, 4,179,3,4, 0,0,255,6, 99,88,77,66,
  50,50,50,7, 20,200,20,0, 0,180,21,7, 0,255,0,1, 255,0,0,99, 0,255,255,0, 1,2,3,4
 };
 CGImageRef full=create(rgb,bgra,sizeof bgra,6,2,32,28,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little);
 CGImageRef source=CGImageCreateWithImageInRect(full,CGRectMake(1,0,5,2));CHECK(source);
 CGImageRelease(full);
 CGFloat range[]={0,20,180,255,0,20};
 CGImageRef keyed=CGImageCreateWithMaskingColors(source,range);CHECK(keyed);
 CHECK(CGImageGetWidth(keyed)==5&&CGImageGetHeight(keyed)==2&&CGImageGetRenderingIntent(keyed)==kCGRenderingIntentPerceptual);
 CHECK(!CGImageCreateWithMaskingColors(keyed,range));
 CHECK(!CGImageCreateWithMaskingColors(source,(CGFloat[]){20,0,180,255,0,20}));
 CGContextDrawImage(c,CGRectMake(0,0,5,2),keyed);
 CHECK(px(target,0,0,0,0,0,0)&&px(target,1,0,0,0,0,0)&&px(target,2,0,5,240,21,255)&&px(target,3,0,3,179,4,255)&&px(target,4,0,255,0,0,255));
 CHECK(px(target,0,1,0,0,0,0)&&px(target,1,1,21,180,0,255)&&px(target,2,1,0,0,0,0)&&px(target,3,1,0,0,255,255)&&px(target,4,1,255,255,0,255));
 CGImageRelease(keyed);
 memset(target,0,sizeof target);CGContextDrawImage(c,CGRectMake(0,0,5,2),source);
 CHECK(px(target,0,0,0,180,0,255)&&px(target,1,0,20,255,20,255));CGImageRelease(source);
 const uint8_t vals[]={63,64,128,129,255,0};
 CGImageRef gray=create(gs,vals,sizeof vals,6,1,8,6,kCGImageAlphaNone);
 CGImageRef gkey=CGImageCreateWithMaskingColors(gray,(CGFloat[]){64,128});CHECK(gkey);
 CGImageRelease(gray);memset(target,0,sizeof target);CGContextDrawImage(c,CGRectMake(0,1,6,1),gkey);
 CHECK(px(target,0,0,63,63,63,255)&&px(target,1,0,0,0,0,0)&&px(target,2,0,0,0,0,0)&&px(target,3,0,129,129,129,255)&&px(target,4,0,255,255,255,255)&&px(target,5,0,0,0,0,255));
 CGImageRelease(gkey);CGColorSpaceRelease(rgb);CGColorSpaceRelease(gs);CGContextRelease(c);
 puts("PASS cg-image-chroma-key: inclusive per-channel byte ranges, BGRX crop/stride, grayscale and immutable source");return 0;
}
