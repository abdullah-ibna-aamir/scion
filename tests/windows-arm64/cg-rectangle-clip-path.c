/* Detached public bitmap clipping: clip geometry and path lifetime. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"cg-rectangle-clip-path:%d: %s\n",__LINE__,#x); return 1; } } while (0)
enum { W=8,H=6 };

static bool grid(const uint8_t *pixels,int mode) {
    const uint8_t clear[4]={0,0,0,0}, red[4]={255,0,0,255};
    for(int row=0;row<H;row++)for(int x=0;x<W;x++) {
        int y=H-1-row;
        bool on=mode==0 ? false : mode==1 ? (x>=2&&x<6&&y>=1&&y<4) :
            mode==2 ? (x>=1&&x<7&&y>=1&&y<5 &&
                       ((x<4&&y<4) || (x>=3&&y>=3))) : true;
        if(memcmp(pixels+4*(row*W+x),on?red:clear,4)!=0)return false;
    }
    return true;
}
static void paint(CGContextRef c) {
    CGContextSetRGBFillColor(c,1,0,0,1);
    CGContextFillRect(c,CGRectMake(0,0,W,H));
}

int main(void) {
    uint8_t pixels[W*H*4]={0};
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB(); CHECK(cs);
    CGContextRef c=CGBitmapContextCreate(pixels,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs); CHECK(c);
    CGContextSetShouldAntialias(c,false);
    CGContextSaveGState(c);
    CGContextAddRect(c,CGRectMake(0,0,1,1));
    CHECK(!CGContextIsPathEmpty(c));
    CGContextClipToRect(c,CGRectMake(2,1,4,3));
    CHECK(CGContextIsPathEmpty(c));
    CGContextSetRGBFillColor(c,1,0,0,1);
    CGContextFillPath(c); /* prior path must not remain */
    CHECK(grid(pixels,0));
    paint(c); CHECK(grid(pixels,1));
    CGContextRestoreGState(c);
    CHECK(CGContextIsPathEmpty(c)); /* current path is not saved graphics state */
    memset(pixels,0,sizeof pixels);

    CGContextSaveGState(c);
    CGContextClipToRect(c,CGRectMake(1,1,6,4));
    CGContextAddRect(c,CGRectMake(7,0,1,1)); /* unrelated current path */
    const CGRect rects[]={{{0,0},{4,4}},{{3,3},{5,3}}};
    CGContextClipToRects(c,rects,2);
    CHECK(CGContextIsPathEmpty(c));
    CGContextFillPath(c); CHECK(grid(pixels,0));
    paint(c); CHECK(grid(pixels,2)); /* intersect existing clip with union */
    CGContextRestoreGState(c);
    CHECK(CGContextIsPathEmpty(c));
    memset(pixels,0,sizeof pixels);
    paint(c); CHECK(grid(pixels,3));

    /* A current path is not restored even if clipping follows CTM change. */
    memset(pixels,0,sizeof pixels);
    CGContextAddRect(c,CGRectMake(0,0,8,6));
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,2,1);
    CGContextClipToRect(c,CGRectMake(0,0,4,3));
    CHECK(CGContextIsPathEmpty(c));
    CGContextRestoreGState(c);
    CHECK(CGContextIsPathEmpty(c));
    CGContextFillPath(c);
    CHECK(grid(pixels,0));
    CGContextRelease(c);
    puts("PASS cg-rectangle-clip-path: clear current path, rectangle union, clip intersection and restore");
    return 0;
}
