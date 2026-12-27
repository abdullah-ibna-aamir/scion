/* Detached bitmap verifies independent current color spaces and paint state. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"cg-context-color-state:%d: %s\n",__LINE__,#x); return 1; } } while (0)
enum { W=10,H=4 };
static void fill(CGContextRef c,int x) { CGContextFillRect(c,CGRectMake(x,0,1,1)); }
static void stroke(CGContextRef c) {
    const CGPoint points[]={{1,2},{7,2}};
    CGContextStrokeLineSegments(c,points,2);
}
static bool stroke_grid(const uint8_t *p,const uint8_t expected[4]) {
    const uint8_t clear[4]={0};
    for(int row=0;row<H;row++)for(int x=0;x<W;x++) {
        bool on=(x>=1&&x<7&&row>=1&&row<3);
        if(memcmp(p+4*(row*W+x),on?expected:clear,4))return false;
    }
    return true;
}

int main(void) {
    uint8_t p[W*H*4]={0};
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB(),gray=CGColorSpaceCreateDeviceGray();
    CGColorSpaceRef named=CGColorSpaceCreateWithName(kCGColorSpaceLinearGray);
    CHECK(rgb&&gray&&named);
    CHECK(CGColorSpaceGetModel(rgb)==kCGColorSpaceModelRGB);
    CHECK(CGColorSpaceGetModel(gray)==kCGColorSpaceModelMonochrome);
    CHECK(CGColorSpaceGetModel(named)==kCGColorSpaceModelMonochrome);
    CGColorSpaceRelease(named);
    CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
    CHECK(c); CGContextSetShouldAntialias(c,false);
    const CGFloat white[]={1,1}, halfgray[]={.5,1}, translucent[]={1,.5};
    const CGFloat magenta[]={1,0,1,1}, blue[]={0,0,1,1}, green[]={0,1,0,1};
    const CGFloat darkgray[]={.25,1}, lightgray[]={.75,1};

    /* Initial black is represented as gray. Explicit space selection resets
     * color to opaque black; its current model selects array arity. */
    CGContextSetFillColor(c,white);fill(c,0);
    CGContextSetRGBFillColor(c,1,0,0,1);
    CGContextSetFillColorSpace(c,gray);fill(c,1);
    CGContextSetFillColor(c,halfgray);fill(c,2);
    CGContextSaveGState(c);
    CGContextSetRGBFillColor(c,0,1,0,1);
    CGContextSetFillColor(c,magenta);fill(c,3);
    CGContextRestoreGState(c);
    CGContextSetFillColor(c,translucent);fill(c,4);
    CGColorRef color=CGColorCreateGenericRGB(1,0,0,1); CHECK(color);
    CGContextSetFillColorWithColor(c,color);CGColorRelease(color);
    CGContextSetFillColor(c,blue);fill(c,5);
    CGContextSetFillColorSpace(c,rgb);fill(c,6);
    CGContextSetFillColor(c,green);fill(c,7);
    CGContextSetGrayFillColor(c,.25,1);
    CGContextSetFillColor(c,lightgray);fill(c,8);
    color=CGColorCreateGenericGray(1,1); CHECK(color);
    CGContextSetFillColorWithColor(c,color);CGColorRelease(color);
    CGContextSetFillColor(c,darkgray);fill(c,9);
    const uint8_t expected[W][4]={{255,255,255,255},{0,0,0,255},
        {128,128,128,255},{255,0,255,255},{128,128,128,128},
        {0,0,255,255},{0,0,0,255},{0,255,0,255},{191,191,191,255},{64,64,64,255}};
    for(int row=0;row<H;row++)for(int x=0;x<W;x++)
        CHECK(!memcmp(p+4*(row*W+x),row==H-1?expected[x]:(uint8_t[]){0,0,0,0},4));

    /* The independent stroke space must survive the caller releasing its
     * reference, saving and restoring state, and changes to the fill model. */
    CGContextSetStrokeColorSpace(c,gray);CGColorSpaceRelease(gray);
    CGContextSetFillColorSpace(c,rgb);
    CGContextSetLineWidth(c,2);
    memset(p,0,sizeof p);stroke(c);CHECK(stroke_grid(p,(uint8_t[]){0,0,0,255}));
    memset(p,0,sizeof p);CGContextSetStrokeColor(c,translucent);stroke(c);
    CHECK(stroke_grid(p,(uint8_t[]){128,128,128,128}));
    CGContextSaveGState(c);
    memset(p,0,sizeof p);CGContextSetRGBStrokeColor(c,1,0,0,1);
    CGContextSetStrokeColor(c,green);stroke(c);
    CHECK(stroke_grid(p,(uint8_t[]){0,255,0,255}));
    CGContextRestoreGState(c);
    memset(p,0,sizeof p);CGContextSetStrokeColor(c,halfgray);stroke(c);
    CHECK(stroke_grid(p,(uint8_t[]){128,128,128,255}));
    color=CGColorCreateGenericRGB(1,0,0,1);CHECK(color);
    CGContextSetStrokeColorWithColor(c,color);CGColorRelease(color);
    memset(p,0,sizeof p);CGContextSetStrokeColor(c,blue);stroke(c);
    CHECK(stroke_grid(p,(uint8_t[]){0,0,255,255}));
    CGContextSetStrokeColorSpace(c,rgb);CGColorSpaceRelease(rgb);
    memset(p,0,sizeof p);stroke(c);CHECK(stroke_grid(p,(uint8_t[]){0,0,0,255}));
    CGContextSetGrayStrokeColor(c,0,1);
    memset(p,0,sizeof p);CGContextSetStrokeColor(c,lightgray);stroke(c);
    CHECK(stroke_grid(p,(uint8_t[]){191,191,191,255}));
    color=CGColorCreateGenericGray(1,1);CHECK(color);
    CGContextSetStrokeColorWithColor(c,color);CGColorRelease(color);
    memset(p,0,sizeof p);CGContextSetStrokeColor(c,darkgray);stroke(c);
    CHECK(stroke_grid(p,(uint8_t[]){64,64,64,255}));
    CGContextRelease(c);
    puts("PASS cg-context-color-state: gray and RGB fill/stroke arrays, independent model state and save/restore");
    return 0;
}
