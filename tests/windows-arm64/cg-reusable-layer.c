/* A reusable public CGLayer is separate from a transparency group or
 * destination. Draw cache, mutate it, then composite scaled copies. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define W 22
#define H 14
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-reusable-layer:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static int pixel(const uint8_t*p,int x,int y,int r,int g,int b,int a){
 p+=4*((H-1-y)*W+x);return abs(p[0]-r)<=2&&abs(p[1]-g)<=2&&abs(p[2]-b)<=2&&abs(p[3]-a)<=2;
}
int main(void){
 uint8_t data[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CGColorSpaceRelease(rgb);CHECK(c);CGContextSetShouldAntialias(c,false);CGContextSetInterpolationQuality(c,kCGInterpolationNone);
 CGLayerRef layer=CGLayerCreateWithContext(c,CGSizeMake(4,3),NULL);
 CHECK(layer);CGSize size=CGLayerGetSize(layer);CHECK(size.width==4&&size.height==3);
 CGContextRef l=CGLayerGetContext(layer);CHECK(l&&l!=c);
 CGContextSetShouldAntialias(l,false);CGContextSetRGBFillColor(l,1,0,0,1);CGContextFillRect(l,CGRectMake(0,0,2,3));
 CGContextSetRGBFillColor(l,0,0,1,1);CGContextFillRect(l,CGRectMake(2,0,2,3));
 CHECK(pixel(data,2,2,0,0,0,0));
 CGContextDrawLayerAtPoint(c,CGPointMake(1,1),layer);
 CHECK(pixel(data,1,2,255,0,0,255)&&pixel(data,4,2,0,0,255,255)&&pixel(data,5,2,0,0,0,0));
 /* Retain independent cache and mutate only its own backing. */
 CGLayerRef kept=CGLayerRetain(layer);CGLayerRelease(layer);CHECK(kept);
 CGContextSetRGBFillColor(l,0,1,0,1);CGContextFillRect(l,CGRectMake(0,0,2,3));
 CGContextDrawLayerInRect(c,CGRectMake(8,1,8,6),kept);
 CHECK(pixel(data,1,2,255,0,0,255)&&pixel(data,9,3,0,255,0,255)&&pixel(data,14,5,0,0,255,255));
 CGContextSaveGState(c);CGContextClipToRect(c,CGRectMake(2,9,3,4));CGContextSetAlpha(c,.5);
 CGContextDrawLayerAtPoint(c,CGPointMake(1,9),kept);CGContextRestoreGState(c);
 CHECK(pixel(data,1,10,0,0,0,0)&&pixel(data,2,10,0,128,0,128)&&pixel(data,4,10,0,0,128,128));
 /* The source context is live for reuse and can be cleared and redrawn
  * without retroactively changing already composited destinations. */
 CGContextClearRect(l,CGRectMake(0,0,4,3));CGContextSetRGBFillColor(l,1,1,1,1);
 CGContextFillRect(l,CGRectMake(1,1,2,1));
 CGContextDrawLayerAtPoint(c,CGPointMake(17,9),kept);
 CHECK(pixel(data,18,10,255,255,255,255)&&pixel(data,17,10,0,0,0,0)&&pixel(data,9,3,0,255,0,255));
 CGLayerRelease(kept);
 CGLayerRef frac=CGLayerCreateWithContext(c,CGSizeMake(2.5,1.5),NULL);
 CHECK(frac);size=CGLayerGetSize(frac);CHECK(size.width==2.5&&size.height==1.5);
 CGLayerRelease(frac);CGContextRelease(c);
 puts("PASS cg-reusable-layer: live context, cached drawing, independent mutation, scale, clip, alpha and reference lifetime");return 0;
}
