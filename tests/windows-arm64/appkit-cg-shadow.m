/* Ordinary detached Quartz and NSShadow painting. A group casts one
 * shadow, global alpha is honored, and clipping is applied to output. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#define W 24
#define H 14
#define CHECK(x) do{if(!(x)){fprintf(stderr,"appkit-cg-shadow:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static const uint8_t *ptr(const uint8_t *p,int x,int y){return p+4*((H-1-y)*W+x);}
static int pixel(const uint8_t *p,int x,int y,int r,int g,int b,int a){
 p=ptr(p,x,y);return abs(p[0]-r)<=2&&abs(p[1]-g)<=2&&abs(p[2]-b)<=2&&abs(p[3]-a)<=2;
}
int main(void){@autoreleasepool {
 uint8_t data[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CHECK(c);CGContextSetShouldAntialias(c,false);
 CGColorRef blue=CGColorCreate(rgb,(CGFloat[]){0,0,1,.5});CHECK(blue);
 CGContextSetShadowWithColor(c,CGSizeMake(5,2),0,blue);
 CGContextSetRGBFillColor(c,1,0,0,1);CGContextFillRect(c,CGRectMake(2,3,3,3));
 CHECK(pixel(data,3,4,255,0,0,255)&&pixel(data,8,6,0,0,128,128)&&pixel(data,8,3,0,0,0,0));
 CGContextSaveGState(c);CGContextSetShadowWithColor(c,CGSizeZero,0,NULL);
 CGContextFillRect(c,CGRectMake(2,9,2,2));CHECK(pixel(data,3,10,255,0,0,255)&&pixel(data,8,12,0,0,0,0));
 CGContextRestoreGState(c);memset(data,0,sizeof data);
 CGContextSetAlpha(c,.5);CGContextSetRGBFillColor(c,1,0,0,.5);
 CGContextFillRect(c,CGRectMake(2,3,3,3));
 CHECK(pixel(data,3,4,64,0,0,64)&&pixel(data,8,6,0,0,32,32));
 CGContextSetAlpha(c,1);memset(data,0,sizeof data);
 CGContextSetShadow(c,CGSizeMake(5,0),0);CGContextSetRGBFillColor(c,1,1,1,1);
 CGContextFillRect(c,CGRectMake(2,3,3,3));CHECK(pixel(data,8,4,0,0,0,85));
 /* Even though the source shape is entirely outside the clip, its
  * translated shadow is visible within the clip. */
 CGContextSetShadowWithColor(c,CGSizeMake(6,0),0,blue);memset(data,0,sizeof data);
 CGContextSaveGState(c);CGContextClipToRect(c,CGRectMake(8,0,4,H));
 CGContextFillRect(c,CGRectMake(2,3,3,3));CGContextRestoreGState(c);
 CHECK(pixel(data,3,4,0,0,0,0)&&pixel(data,9,4,0,0,128,128));
 /* Isolated group shadow, not the individually painted overlapping shapes. */
 memset(data,0,sizeof data);CGContextSetShadowWithColor(c,CGSizeMake(9,0),0,blue);
 CGContextBeginTransparencyLayer(c,NULL);
 CGContextSetRGBFillColor(c,1,0,0,1);CGContextFillRect(c,CGRectMake(2,3,4,3));
 CGContextSetRGBFillColor(c,0,1,0,1);CGContextFillRect(c,CGRectMake(4,3,4,3));
 CGContextEndTransparencyLayer(c);
 CHECK(pixel(data,3,4,255,0,0,255)&&pixel(data,5,4,0,255,0,255));
 CHECK(pixel(data,12,4,0,0,128,128)&&pixel(data,14,4,0,0,128,128)&&pixel(data,16,4,0,0,128,128));
 /* Blur produces a gradual nonempty halo around the translated mask. */
 memset(data,0,sizeof data);CGContextSetShadowWithColor(c,CGSizeMake(8,0),4,blue);
 CGContextSetRGBFillColor(c,1,1,1,1);CGContextFillRect(c,CGRectMake(2,3,4,4));
 int middle=ptr(data,12,5)[3],edge=ptr(data,9,5)[3];
 CHECK(middle>edge&&edge>0&&middle<129&&pixel(data,22,11,0,0,0,0));
 /* NSShadow set uses the current ordinary CGContext and can be removed. */
 NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
 CHECK(ctx);[NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];
 NSShadow *sh=[[NSShadow alloc]init];CHECK(sh.shadowColor&&sh.shadowBlurRadius==0);
 sh.shadowOffset=NSMakeSize(5,0);sh.shadowColor=[NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:.5];
 NSShadow *copy=[sh copy];CHECK(copy!=sh&&copy.shadowOffset.width==5&&copy.shadowColor);
 memset(data,0,sizeof data);[copy set];[[NSColor whiteColor] setFill];NSRectFill(NSMakeRect(2,3,3,3));
 CHECK(pixel(data,3,4,255,255,255,255)&&pixel(data,8,4,0,0,128,128));
 sh.shadowColor=nil;[sh set];memset(data,0,sizeof data);NSRectFill(NSMakeRect(2,3,3,3));
 CHECK(pixel(data,8,4,0,0,0,0));
 [copy release];[sh release];[NSGraphicsContext restoreGraphicsState];CGColorRelease(blue);CGColorSpaceRelease(rgb);CGContextRelease(c);
 puts("PASS appkit-cg-shadow: color/offset/global alpha, clip, isolated group, blur halo and NSShadow state");return 0;
}}
