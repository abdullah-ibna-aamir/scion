#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#define CHECK(k) do{if(!(k)){fprintf(stderr,"cg-nonseparable-blend:%d\n",__LINE__);return 1;}}while(0)
static int match(const uint8_t *p,const uint8_t *v){for(int i=0;i<4;i++)if(p[i]+1<v[i]||p[i]>v[i]+1)return 0;return 1;}
static void fill(CGContextRef c){CGContextBeginPath(c);CGContextAddRect(c,CGRectMake(0,0,2,1));CGContextFillPath(c);}
int main(void){
 uint8_t p[8];CGColorSpaceRef s=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(p,2,1,8,8,s,kCGImageAlphaPremultipliedLast);CHECK(c);CGColorSpaceRelease(s);
 CGContextClipToRect(c,CGRectMake(0,0,1,1));CGContextSetShouldAntialias(c,false);
 CGBlendMode modes[]={kCGBlendModeHue,kCGBlendModeSaturation,kCGBlendModeColor,kCGBlendModeLuminosity};
 const uint8_t opaque[][4]={{255,75,116,255},{43,165,209,255},{245,80,118,255},{14,154,204,255}};
 const uint8_t partial[][4]={{75,43,87,176},{56,51,101,176},{85,38,93,176},{69,56,98,176}};
 for(int i=0;i<4;i++){
   memset(p,0,sizeof p);memcpy(p,(uint8_t[]){30,170,220,255},4);
   CGContextSetBlendMode(c,modes[i]);CGContextSetAlpha(c,1);CGContextSetRGBFillColor(c,.9,.25,.4,1);fill(c);
   CHECK(match(p,opaque[i])&&p[7]==0);
   memcpy(p,(uint8_t[]){24,40,60,128},4);
   CGContextSetRGBFillColor(c,.8,.2,.65,.5);CGContextSetAlpha(c,.75);fill(c);
   CHECK(match(p,partial[i])&&p[7]==0);
   memset(p,0,sizeof p);fill(c);CHECK(match(p,(uint8_t[]){77,19,62,96}));
 }
 CGContextRelease(c);puts("PASS cg-nonseparable-blend: hue, saturation, color, luminosity, composited alpha and clip");return 0;
}
