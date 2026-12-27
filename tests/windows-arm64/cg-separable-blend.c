/* Pixel arithmetic for the eleven standard separable CG blend modes. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-separable-blend:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static bool near(unsigned a,unsigned b){return a+1>=b&&a<=b+1;}
static bool rgba(const uint8_t*p,unsigned r,unsigned g,unsigned b,unsigned a){return near(p[0],r)&&near(p[1],g)&&near(p[2],b)&&near(p[3],a);}
static void reset(uint8_t*p,unsigned r,unsigned g,unsigned b,unsigned a){for(int i=0;i<2;i++){p[4*i]=r;p[4*i+1]=g;p[4*i+2]=b;p[4*i+3]=a;}}
static void fill(CGContextRef c,CGRect r){CGContextBeginPath(c);CGContextAddRect(c,r);CGContextFillPath(c);}
int main(void){
    uint8_t p[8]={0};
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();CHECK(rgb);
    CGContextRef ctx=CGBitmapContextCreate(p,2,1,8,8,rgb,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(rgb);CHECK(ctx);
    CGContextSetShouldAntialias(ctx,false);
    static const CGBlendMode mode[]={kCGBlendModeMultiply,kCGBlendModeScreen,kCGBlendModeOverlay,
        kCGBlendModeDarken,kCGBlendModeLighten,kCGBlendModeColorDodge,kCGBlendModeColorBurn,
        kCGBlendModeSoftLight,kCGBlendModeHardLight,kCGBlendModeDifference,kCGBlendModeExclusion};
    static const uint8_t expected[][3]={{48,32,96},{207,160,224},{96,65,192},{64,64,128},
        {191,128,192},{255,171,255},{0,0,129},{96,96,192},{160,64,192},{127,64,65},{159,128,128}};
    CGRect whole=CGRectMake(0,0,2,1);
    CGContextSetRGBFillColor(ctx,.75,.25,.5,1);
    for(size_t n=0;n<sizeof mode/sizeof mode[0];n++){
        reset(p,64,128,192,255);CGContextSetBlendMode(ctx,mode[n]);fill(ctx,whole);
        CHECK(rgba(p,expected[n][0],expected[n][1],expected[n][2],255)&&
              rgba(p+4,expected[n][0],expected[n][1],expected[n][2],255));
    }
    CGContextSetBlendMode(ctx,kCGBlendModeMultiply);CGContextSaveGState(ctx);
    CGContextSetBlendMode(ctx,kCGBlendModeScreen);CGContextRestoreGState(ctx);
    reset(p,64,128,192,255);fill(ctx,whole);CHECK(rgba(p,48,32,96,255));
    /* Effective source alpha=.5*.75*.5; geometry spans half of each pixel.
     * Both colors and output alpha must match source-over of the blend. */
    reset(p,64,32,16,128);CGContextSetShouldAntialias(ctx,true);
    CGContextSetRGBFillColor(ctx,.8,.4,.2,.5);CGContextSetAlpha(ctx,.75);
    fill(ctx,CGRectMake(.5,0,1,1));
    CHECK(rgba(p,81,38,18,152)&&rgba(p+4,81,38,18,152));
    /* Over transparent backdrop, even a non-normal mode yields source. */
    reset(p,0,0,0,0);CGContextSetAlpha(ctx,1);CGContextSetBlendMode(ctx,kCGBlendModeColorBurn);fill(ctx,whole);
    CHECK(rgba(p,102,51,26,128)&&rgba(p+4,102,51,26,128));
    reset(p,64,128,192,255);CGContextSetRGBFillColor(ctx,1,1,1,0);fill(ctx,whole);
    CHECK(rgba(p,64,128,192,255));
    CGContextRelease(ctx);
    puts("PASS cg-separable-blend: eleven RGB blend functions, alpha/coverage, transparent pixels and saved mode");
    return 0;
}
