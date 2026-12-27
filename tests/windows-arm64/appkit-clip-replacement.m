/* Ordinary detached clip replacement, save/restore and grouped clip bounds. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define W 16
#define H 12
#define CHECK(x) do{if(!(x)){fprintf(stderr,"appkit-clip-replacement:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static int pixel(const uint8_t *p,int x,int y,int r,int g,int b,int a){
 p+=4*((H-1-y)*W+x);return abs(p[0]-r)<=2&&abs(p[1]-g)<=2&&abs(p[2]-b)<=2&&abs(p[3]-a)<=2;
}
int main(void){@autoreleasepool{
 uint8_t data[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CGColorSpaceRelease(rgb);CHECK(c);
 NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];CHECK(ctx);
 [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];
 CGContextSetShouldAntialias(c,false);
 CGContextSaveGState(c);CGContextClipToRect(c,CGRectMake(0,0,4,H));
 NSBezierPath *replacement=[NSBezierPath bezierPathWithRect:NSMakeRect(8,2,4,5)];
 [replacement setClip];CHECK(replacement.elementCount>0);
 CGContextSetRGBFillColor(c,1,0,0,1);CGContextFillRect(c,CGRectMake(0,0,W,H));
 CHECK(pixel(data,2,3,0,0,0,0)&&pixel(data,9,4,255,0,0,255)&&pixel(data,12,4,0,0,0,0));
 CGContextRestoreGState(c);
 /* CG reset does not consume the path or alter user transform or paint. */
 CGContextClipToRect(c,CGRectMake(0,0,1,H));CGContextMoveToPoint(c,2,2);CGContextAddLineToPoint(c,6,5);
 CGContextResetClip(c);CHECK(!CGContextIsPathEmpty(c)&&CGContextGetPathCurrentPoint(c).x==6);
 CGContextBeginPath(c);CGContextFillRect(c,CGRectMake(14,9,1,1));
 CHECK(pixel(data,14,9,255,0,0,255));CGContextSetRGBFillColor(c,0,1,0,1);
 /* Restoring a saved fractional clip restores the original coverage. */
 memset(data,0,sizeof data);CGContextSetShouldAntialias(c,true);
 CGContextClipToRect(c,CGRectMake(.5,0,4,H));CGContextSaveGState(c);
 CGContextResetClip(c);CGContextFillRect(c,CGRectMake(10,1,1,1));
 CGContextRestoreGState(c);CGContextFillRect(c,CGRectMake(0,0,W,H));
 CHECK(pixel(data,0,3,0,128,0,128)&&pixel(data,2,3,0,255,0,255)&&pixel(data,8,3,0,0,0,0)&&pixel(data,10,1,0,255,0,255));
 CGContextResetClip(c);CGContextSetShouldAntialias(c,false);
 /* A reset inside an ordinary isolated layer restores its drawable
  * inherited aperture, not the caller's entire bitmap. */
 memset(data,0,sizeof data);CGContextSaveGState(c);CGContextClipToRect(c,CGRectMake(2,2,5,5));
 CGContextBeginTransparencyLayerWithRect(c,CGRectMake(3,3,3,3),NULL);
 CGContextClipToRect(c,CGRectMake(3,3,1,1));CGContextResetClip(c);
 CGContextSetRGBFillColor(c,0,1,0,1);CGContextFillRect(c,CGRectMake(0,0,W,H));
 CGContextEndTransparencyLayer(c);CGContextRestoreGState(c);
 CHECK(pixel(data,3,3,0,255,0,255)&&pixel(data,5,5,0,255,0,255)&&pixel(data,2,2,0,0,0,0)&&pixel(data,6,5,0,0,0,0));
 /* Replacing with an even-odd path preserves the hole, rather than
  * intersecting the former disjoint clipping rectangle. */
 memset(data,0,sizeof data);CGContextClipToRect(c,CGRectMake(0,0,1,H));
 NSBezierPath *ring=[NSBezierPath bezierPathWithRect:NSMakeRect(3,2,10,8)];
 [ring appendBezierPathWithRect:NSMakeRect(6,4,4,4)];ring.windingRule=NSWindingRuleEvenOdd;[ring setClip];
 CGContextSetRGBFillColor(c,0,0,1,1);CGContextFillRect(c,CGRectMake(0,0,W,H));
 CHECK(pixel(data,4,3,0,0,255,255)&&pixel(data,7,5,0,0,0,0)&&pixel(data,1,5,0,0,0,0));
 CGContextResetClip(c);[NSGraphicsContext restoreGraphicsState];CGContextRelease(c);
 puts("PASS appkit-clip-replacement: disjoint replacement, reset, save/restore mask, layer bounds, even-odd hole");return 0;
}}
