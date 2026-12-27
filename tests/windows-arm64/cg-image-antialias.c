/* Pure public CoreGraphics C API. All pixel data is synthetic and local.
 * Verifies actual drawing results rather than merely checking a setter/getter. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#define CHECK(c) do { if (!(c)) { fprintf(stderr,"cg-image-antialias:%d: %s\n",__LINE__,#c); return 1; } } while(0)

static CGContextRef createContext(uint8_t *pixels, size_t w, size_t h) {
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(pixels,w,h,8,4*w,cs,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    return ctx;
}
static bool binaryAlpha(const uint8_t *p,size_t n) {
    bool painted=false;
    for(size_t i=0;i<n;i++) {
        unsigned a=p[i*4+3];
        if(a>0 && a<255)return false;
        if(a==255)painted=true;
    }
    return painted;
}
static bool fractionalAlpha(const uint8_t *p,size_t n) {
    for(size_t i=0;i<n;i++) if(p[i*4+3]>0 && p[i*4+3]<255)return true;
    return false;
}
static void drawFill(CGContextRef c,uint8_t *p) {
    memset(p,0,4*4*4);
    CGContextSetRGBFillColor(c,1,1,1,1);
    CGContextFillRect(c,CGRectMake(0.25,1,1.5,1));
}
static void drawStroke(CGContextRef c,uint8_t *p) {
    memset(p,0,4*4*4);
    CGContextSetRGBStrokeColor(c,1,1,1,1);
    CGContextSetLineWidth(c,1);
    CGContextBeginPath(c);
    CGContextMoveToPoint(c,0.25,1.75);
    CGContextAddLineToPoint(c,2.75,1.75);
    CGContextStrokePath(c);
}
static void drawClip(CGContextRef c,uint8_t *p) {
    memset(p,0,4*4*4); CGContextSaveGState(c);
    CGContextClipToRect(c,CGRectMake(0.25,1,1.5,1));
    CGContextSetRGBFillColor(c,1,1,1,1);
    CGContextFillRect(c,CGRectMake(0,0,4,4)); CGContextRestoreGState(c);
}
static int antialias(void) {
    uint8_t pixels[4*4*4]={0};
    CGContextRef c=createContext(pixels,4,4); CHECK(c);
    drawFill(c,pixels); CHECK(fractionalAlpha(pixels,16)); /* actual default */
    CGContextSaveGState(c);
    CGContextSetShouldAntialias(c,false);
    drawFill(c,pixels); CHECK(binaryAlpha(pixels,16));
    CGContextRestoreGState(c);
    drawFill(c,pixels); CHECK(fractionalAlpha(pixels,16)); /* should restored */
    CGContextSaveGState(c);
    CGContextSetAllowsAntialiasing(c,false);
    CGContextRestoreGState(c);
    CGContextSetShouldAntialias(c,true);
    drawFill(c,pixels); CHECK(binaryAlpha(pixels,16)); /* allow NOT restored */
    drawStroke(c,pixels); CHECK(binaryAlpha(pixels,16));
    drawClip(c,pixels); CHECK(binaryAlpha(pixels,16));
    CGContextSetAllowsAntialiasing(c,true);
    drawFill(c,pixels); CHECK(fractionalAlpha(pixels,16));
    drawStroke(c,pixels); CHECK(fractionalAlpha(pixels,16));
    drawClip(c,pixels); CHECK(fractionalAlpha(pixels,16));
    CGContextSetShouldAntialias(c,false);
    drawFill(c,pixels); CHECK(binaryAlpha(pixels,16)); /* both needed */
    CGContextRelease(c);
    puts("PASS antialias: context-owned allow gate and saved should gate, fill/stroke/clip");
    return 0;
}
static bool blackWhite(const uint8_t p[32]) {
    for(size_t x=0;x<8;x++) {
        uint8_t expected=x<4?0:255;
        if (p[x*4]!=expected || p[x*4+1]!=expected || p[x*4+2]!=expected || p[x*4+3]!=255)return false;
    }
    return true;
}
static bool smoothedBlackWhite(const uint8_t p[32]) {
    /* Intermediate colors are meaningful; precise quality algorithms vary. */
    return p[0]==0 && p[28]==255 && p[12]>0 && p[12]<128 &&
           p[16]>128 && p[16]<255 && p[15]==255 && p[19]==255;
}
static void drawImage(CGContextRef c,uint8_t *p,CGImageRef image) {
    memset(p,0,32); CGContextDrawImage(c,CGRectMake(0,0,8,1),image);
}
static int interpolation(void) {
    const uint8_t swatch[8]={0,0,0,255, 255,255,255,255};
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB(); CHECK(cs);
    CGDataProviderRef data=CGDataProviderCreateWithData(0,swatch,sizeof swatch,0); CHECK(data);
    CGImageRef smooth=CGImageCreate(2,1,8,32,8,cs,kCGImageAlphaPremultipliedLast,data,0,true,kCGRenderingIntentDefault);
    CGImageRef sharp=CGImageCreate(2,1,8,32,8,cs,kCGImageAlphaPremultipliedLast,data,0,false,kCGRenderingIntentDefault);
    CHECK(smooth && sharp && CGImageGetShouldInterpolate(smooth) && !CGImageGetShouldInterpolate(sharp));
    CGImageRef crop=CGImageCreateWithImageInRect(sharp,CGRectMake(0,0,2,1));
    CGImageRef sharpCopy=CGImageCreateCopy(sharp);
    CGImageRef colorCopy=CGImageCreateCopyWithColorSpace(crop,cs);
    CGImageRef smoothCrop=CGImageCreateWithImageInRect(smooth,CGRectMake(0,0,1,1));
    CGImageRef mask=CGImageMaskCreate(2,1,8,8,2,data,0,true);
    CHECK(crop && sharpCopy && colorCopy && smoothCrop && mask);
    CHECK(!CGImageGetShouldInterpolate(crop) && !CGImageGetShouldInterpolate(sharpCopy) &&
          !CGImageGetShouldInterpolate(colorCopy) && CGImageGetShouldInterpolate(smoothCrop) &&
          CGImageGetShouldInterpolate(mask));
    CGImageRelease(sharp); CGImageRelease(sharpCopy); CGImageRelease(crop); CGImageRelease(smoothCrop);
    CGImageRelease(mask); CGDataProviderRelease(data); CGColorSpaceRelease(cs);
    uint8_t dest[32]={0}; CGContextRef c=createContext(dest,8,1); CHECK(c);
    drawImage(c,dest,colorCopy); CHECK(blackWhite(dest));
    drawImage(c,dest,smooth); CHECK(smoothedBlackWhite(dest));
    CGContextSaveGState(c); CGContextSetInterpolationQuality(c,kCGInterpolationNone);
    drawImage(c,dest,smooth); CHECK(blackWhite(dest));
    CGContextRestoreGState(c);
    drawImage(c,dest,smooth); CHECK(smoothedBlackWhite(dest));
    CGContextSetInterpolationQuality(c,kCGInterpolationHigh);
    drawImage(c,dest,colorCopy); CHECK(blackWhite(dest));
    /* Pixel interpolation and antialiasing the image's drawn boundary are
     * distinct: the sharp bitmap has nearest sampling but a smooth edge. */
    memset(dest,0,32); CGContextDrawImage(c,CGRectMake(0.25,0,6.5,1),colorCopy);
    CHECK(fractionalAlpha(dest,8));
    CGContextSetAllowsAntialiasing(c,false);
    memset(dest,0,32); CGContextDrawImage(c,CGRectMake(0.25,0,6.5,1),colorCopy);
    CHECK(binaryAlpha(dest,8));
    CGImageRelease(smooth); CGImageRelease(colorCopy); CGContextRelease(c);
    puts("PASS interpolation: preserved image option and actual sampled colors");
    return 0;
}
int main(void) {
    if(antialias() || interpolation())return 1;
    puts("PASS cg-image-antialias");
    return 0;
}
