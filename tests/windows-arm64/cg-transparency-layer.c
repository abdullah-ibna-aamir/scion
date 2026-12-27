/* Isolated CoreGraphics group opacity, nested bounds, state and clip. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define W 12
#define H 8
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-transparency-layer line %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int pixel(const uint8_t *p,int x,int y,int r,int g,int b,int a){
 p+=4*((H-1-y)*W+x);
 return abs(p[0]-r)<=1&&abs(p[1]-g)<=1&&abs(p[2]-b)<=1&&abs(p[3]-a)<=1;
}
int main(void){
 uint8_t data[W*H*4]={0};
 CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CGColorSpaceRelease(rgb);CHECK(c);
 CGContextSetAlpha(c,.5);
 CGContextBeginTransparencyLayer(c,NULL);
 CGContextSetRGBFillColor(c,1,0,0,1);CGContextFillRect(c,CGRectMake(1,1,5,4));
 CGContextSetRGBFillColor(c,0,0,1,1);CGContextFillRect(c,CGRectMake(4,1,5,4));
 CHECK(pixel(data,4,3,0,0,0,0));
 CGContextEndTransparencyLayer(c);
 CHECK(pixel(data,2,3,128,0,0,128)&&pixel(data,5,3,0,0,128,128)&&pixel(data,8,3,0,0,128,128));
 CHECK(pixel(data,0,0,0,0,0,0));
 /* Apply the inherited fractional clip only once despite two opaque paints. */
 memset(data,0,sizeof data);
 CGContextSaveGState(c);CGContextClipToRect(c,CGRectMake(.5,0,6,H));
 CGContextBeginTransparencyLayer(c,NULL);
 CGContextSetRGBFillColor(c,1,0,0,1);
 CGContextFillRect(c,CGRectMake(0,0,W,H));CGContextFillRect(c,CGRectMake(0,0,W,H));
 CGContextEndTransparencyLayer(c);CGContextRestoreGState(c);
 CHECK(pixel(data,0,3,64,0,0,64)&&pixel(data,1,3,128,0,0,128)&&pixel(data,8,3,0,0,0,0));
 /* The nested layer contributes its own alpha to the outer transparent layer.
  * BeginWithRect bounds the inner fill, and both CTM and fill state recover. */
 memset(data,0,sizeof data);
 CGContextSetRGBFillColor(c,0,1,0,1);
 CGContextBeginTransparencyLayer(c,NULL);
 CGContextSetAlpha(c,.5);
 CGContextBeginTransparencyLayerWithRect(c,CGRectMake(3,2,4,3),NULL);
 CGContextTranslateCTM(c,1,0);CGContextSetRGBFillColor(c,1,0,0,1);
 CGContextFillRect(c,CGRectMake(-1,0,W,H));
 CGContextEndTransparencyLayer(c);
 CHECK(CGAffineTransformEqualToTransform(CGContextGetCTM(c),CGAffineTransformIdentity));
 CGContextFillRect(c,CGRectMake(0,0,2,1));
 CGContextEndTransparencyLayer(c);
 CHECK(pixel(data,4,3,64,0,0,64)&&pixel(data,2,3,0,0,0,0)&&pixel(data,7,3,0,0,0,0));
 CHECK(pixel(data,1,0,0,64,0,64));
 CGContextFillRect(c,CGRectMake(9,0,2,1));CHECK(pixel(data,9,0,0,128,0,128));
 /* Group blend applies to the isolated composite, not each child paint. */
 memset(data,0,sizeof data);CGContextSetAlpha(c,1);
 CGContextSetRGBFillColor(c,.5,.5,.5,1);CGContextFillRect(c,CGRectMake(0,0,W,H));
 CGContextSetBlendMode(c,kCGBlendModeMultiply);CGContextSetAlpha(c,.5);
 CGContextBeginTransparencyLayer(c,NULL);
 CGContextSetRGBFillColor(c,1,0,0,1);CGContextFillRect(c,CGRectMake(2,2,6,4));
 CGContextSetRGBFillColor(c,0,1,0,1);CGContextFillRect(c,CGRectMake(4,2,6,4));
 CGContextEndTransparencyLayer(c);
 CHECK(pixel(data,3,3,128,64,64,255)&&pixel(data,5,3,64,128,64,255)&&pixel(data,11,0,128,128,128,255));
 CGContextRelease(c);
 puts("PASS cg-transparency-layer: group opacity, once-only clip, nested bounded state, group Multiply");return 0;
}
