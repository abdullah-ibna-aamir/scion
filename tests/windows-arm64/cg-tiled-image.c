/* Ordinary public bitmap API; synthetic pixels only, no real app or window. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define CHECK(c) do { if(!(c)){fprintf(stderr,"cg-tiled-image:%d: %s\n",__LINE__,#c);return 1;} }while(0)
enum { W=7,H=5 };
static const uint8_t swatch[4][4]={{255,0,0,255},{0,255,0,255},{0,0,255,255},{255,255,255,255}};
static CGContextRef newContext(uint8_t *p,size_t w,size_t h) {
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(p,w,h,8,w*4,cs,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs); return c;
}
static CGImageRef image(const void *data,size_t w,size_t h,bool smoothing) {
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider=CGDataProviderCreateWithData(NULL,data,w*h*4,NULL);
    CGImageRef i=CGImageCreate(w,h,8,32,w*4,cs,kCGImageAlphaPremultipliedLast,provider,NULL,smoothing,kCGRenderingIntentDefault);
    CGDataProviderRelease(provider); CGColorSpaceRelease(cs); return i;
}
/* Integer-aligned independent model uses destination cells, not Scion's
 * inverse matrix or periodic sampler. */
static int phase(int cell,int period) {
    while(cell<0)cell+=period;
    while(cell>=period)cell-=period;
    return cell;
}
static const uint8_t *expected(int x,int y,int ox,int oy,int sx,int sy) {
    int cx=phase(x-ox,sx*2)/sx, cy=1-phase(y-oy,sy*2)/sy;
    return swatch[cy*2+cx];
}
static bool grid(const uint8_t *p,int ox,int oy,int sx,int sy,bool clipped) {
    for(int row=0;row<H;row++)for(int col=0;col<W;col++) {
        int y=H-1-row;
        const uint8_t *q=p+4*(row*W+col);
        if(clipped && !(col>=2&&col<5&&y>=1&&y<4)) {
            if(memcmp(q,(uint8_t[]){0,0,0,0},4))return false;
        } else if(memcmp(q,expected(col,y,ox,oy,sx,sy),4))return false;
    }
    return true;
}
static int tiles(void) {
    uint8_t pixels[W*H*4]={0};
    CGContextRef c=newContext(pixels,W,H); CGImageRef i=image(swatch,2,2,false);
    CHECK(c && i);
    CGContextMoveToPoint(c,1,1); CGContextAddLineToPoint(c,3,2);
    CGPathRef before=CGContextCopyPath(c); CHECK(before);
    CGContextDrawTiledImage(c,CGRectMake(0,0,2,2),i);
    CHECK(grid(pixels,0,0,1,1,false));
    CGPathRef after=CGContextCopyPath(c); CHECK(after && CGPathEqualToPath(before,after));
    CGPathRelease(after); CGPathRelease(before);

    memset(pixels,0,sizeof pixels);
    CGContextDrawTiledImage(c,CGRectMake(1,1,2,2),i); /* negative phase */
    CHECK(grid(pixels,1,1,1,1,false));

    memset(pixels,0,sizeof pixels); CGContextSaveGState(c);
    CGContextClipToRect(c,CGRectMake(2,1,3,3));
    CGContextDrawTiledImage(c,CGRectMake(1,1,2,2),i);
    CHECK(grid(pixels,1,1,1,1,true)); CGContextRestoreGState(c);

    memset(pixels,0,sizeof pixels); CGContextSaveGState(c);
    CGContextTranslateCTM(c,1,1); CGContextScaleCTM(c,2,1);
    CGContextDrawTiledImage(c,CGRectMake(0,0,2,2),i);
    CHECK(grid(pixels,1,1,2,1,false)); CGContextRestoreGState(c);

    memset(pixels,0,sizeof pixels); CGContextSaveGState(c);
    CGContextConcatCTM(c,CGAffineTransformMake(0,1,-1,0,7,0));
    CGContextDrawTiledImage(c,CGRectMake(0,0,2,2),i);
    for(int row=0;row<H;row++)for(int col=0;col<W;col++)
        CHECK(!memcmp(pixels+4*(row*W+col),expected(H-1-row,6-col,0,0,1,1),4));
    CGContextRestoreGState(c);

    memset(pixels,0,sizeof pixels); CGContextSaveGState(c);
    CGContextSetAlpha(c,.5);
    CGContextDrawTiledImage(c,CGRectMake(0,0,2,2),i);
    for(int row=0;row<H;row++)for(int col=0;col<W;col++) {
        const uint8_t *source=expected(col,H-1-row,0,0,1,1);
        for(int k=0;k<4;k++)CHECK(pixels[4*(row*W+col)+k]==(source[k]?128:0));
    }
    CGContextRestoreGState(c);
    /* Fractional clip coverage survives painting. */
    memset(pixels,0,sizeof pixels); CGContextSaveGState(c);
    CGContextClipToRect(c,CGRectMake(.25,1,1.5,1));
    CGContextDrawTiledImage(c,CGRectMake(0,0,2,2),i);
    for(int row=0;row<H;row++)for(int col=0;col<W;col++) {
        unsigned a=pixels[4*(row*W+col)+3];
        if(row==H-2&&col<2)CHECK(a>=190&&a<=192); else CHECK(a==0);
    }
    CGContextRestoreGState(c);
    memset(pixels,0,sizeof pixels);
    CGContextDrawTiledImage(c,CGRectMake(0,0,0,2),i);
    CGContextSaveGState(c); CGContextScaleCTM(c,0,1);
    CGContextDrawTiledImage(c,CGRectMake(0,0,2,2),i); CGContextRestoreGState(c);
    for(size_t n=0;n<sizeof pixels;n++)CHECK(pixels[n]==0);
    CGImageRelease(i); CGContextRelease(c);
    puts("PASS tiling: orientation, phase, clip, alpha, scaled and rotated CTM, preserved path");
    return 0;
}

static bool sharpSwatch(const uint8_t *p) {
    for(int x=0;x<16;x++){
        uint8_t expected=x%8<4?0:255;
        if(p[4*x]!=expected || p[4*x+1]!=expected || p[4*x+2]!=expected || p[4*x+3]!=255)return false;
    }
    return true;
}
static int filters(void) {
    static const uint8_t source[8]={0,0,0,255, 255,255,255,255};
    uint8_t p[16*4]={0}; CGContextRef c=newContext(p,16,1); CHECK(c);
    CGImageRef nearest=image(source,2,1,false), smooth=image(source,2,1,true); CHECK(nearest&&smooth);
    CGContextDrawTiledImage(c,CGRectMake(0,0,8,1),nearest); CHECK(sharpSwatch(p));
    CGContextDrawTiledImage(c,CGRectMake(0,0,8,1),smooth);
    CHECK(!memcmp(p,p+32,32) && p[0]>0 && p[0]<128 && p[28]>128 && p[28]<255);
    CGContextSetInterpolationQuality(c,kCGInterpolationNone);
    CGContextDrawTiledImage(c,CGRectMake(0,0,8,1),smooth); CHECK(sharpSwatch(p));
    CGImageRelease(nearest); CGImageRelease(smooth); CGContextRelease(c);
    puts("PASS tiling filtering: nearest, periodic bilinear seam, context None");
    return 0;
}
int main(void) {
    if(tiles()||filters())return 1;
    puts("PASS cg-tiled-image"); return 0;
}
