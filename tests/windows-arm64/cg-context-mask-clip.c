/* Synthetic alpha clipping: 8-bit image masks and DeviceGray masks. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define W 12
#define H 8
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-context-mask-clip:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static unsigned a(const uint8_t*p,int x,int y){return p[4*((H-1-y)*W+x)+3];}
static bool near(unsigned actual,unsigned expected){return actual+1>=expected&&actual<=expected+1;}
static bool blank(const uint8_t*p,size_t n){for(size_t i=0;i<n;i++)if(p[i])return false;return true;}
static void paint(CGContextRef c){CGContextSetAlpha(c,1);CGContextSetRGBFillColor(c,1,1,1,1);CGContextFillRect(c,CGRectMake(0,0,W,H));}
int main(void){
    uint8_t data[]={0,128,255,255,64,0};
    CGDataProviderRef p=CGDataProviderCreateWithData(NULL,data,sizeof data,NULL);CHECK(p);
    CGColorSpaceRef gray=CGColorSpaceCreateDeviceGray(),rgb=CGColorSpaceCreateDeviceRGB();CHECK(gray&&rgb);
    CGImageRef mask=CGImageMaskCreate(3,2,8,8,3,p,NULL,false);
    CGImageRef image=CGImageCreate(3,2,8,8,3,gray,kCGImageAlphaNone,p,NULL,false,kCGRenderingIntentDefault);
    CGImageRef smooth=CGImageCreate(3,2,8,8,3,gray,kCGImageAlphaNone,p,NULL,true,kCGRenderingIntentDefault);
    CHECK(mask&&image&&smooth);CGDataProviderRelease(p);CGColorSpaceRelease(gray);
    uint8_t px[W*H*4]={0};
    CGContextRef c=CGBitmapContextCreate(px,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(rgb);CHECK(c);
    CGContextSetShouldAntialias(c,false);CGContextSetInterpolationQuality(c,kCGInterpolationNone);
    CGRect rect=CGRectMake(2,2,6,4);
    /* Image mask = inverse sample; grayscale image = sample. Clipping
     * alone never paints and does not use the current global alpha. */
    CGContextSaveGState(c);CGContextSetAlpha(c,0);CGContextClipToMask(c,rect,mask);
    CHECK(blank(px,sizeof px));paint(c);
    CHECK(near(a(px,2,5),255)&&near(a(px,4,5),127)&&a(px,6,5)==0);
    CHECK(a(px,2,2)==0&&near(a(px,4,2),191)&&near(a(px,6,2),255)&&a(px,1,5)==0);
    CGContextRestoreGState(c);memset(px,0,sizeof px);
    CGContextSaveGState(c);CGContextClipToMask(c,rect,image);paint(c);
    CHECK(a(px,2,5)==0&&near(a(px,4,5),128)&&near(a(px,6,5),255));
    CHECK(near(a(px,2,2),255)&&near(a(px,4,2),64)&&a(px,6,2)==0);
    /* Successive masks multiply alpha and respect saved/restored state. */
    memset(px,0,sizeof px);CGContextSaveGState(c);
    CGContextClipToMask(c,rect,image);paint(c);
    CHECK(near(a(px,4,5),64)&&near(a(px,4,2),16)&&near(a(px,6,5),255));
    CGContextRestoreGState(c);memset(px,0,sizeof px);paint(c);
    CHECK(near(a(px,4,5),128)&&near(a(px,4,2),64));
    CGContextRestoreGState(c);memset(px,0,sizeof px);
    CGContextSaveGState(c);CGContextClipToRect(c,CGRectMake(4,0,4,H));
    CGContextTranslateCTM(c,2,1);CGContextClipToMask(c,CGRectMake(0,1,6,4),image);
    CGContextTranslateCTM(c,-2,-1);paint(c);
    CHECK(a(px,2,2)==0&&near(a(px,4,5),128)&&near(a(px,6,5),255)&&a(px,8,5)==0);
    CGContextRestoreGState(c);memset(px,0,sizeof px);
    /* Interpolated mask alpha has intermediate values at sample transitions. */
    CGContextSaveGState(c);CGContextSetInterpolationQuality(c,kCGInterpolationHigh);
    CGContextClipToMask(c,rect,smooth);paint(c);
    CHECK(a(px,3,5)>0&&a(px,3,5)<128&&a(px,5,5)>128&&a(px,5,5)<255);
    CGContextRestoreGState(c);memset(px,0,sizeof px);
    CGContextSaveGState(c);CGContextClipToMask(c,CGRectMake(20,20,3,2),image);paint(c);
    CHECK(blank(px,sizeof px));CGContextRestoreGState(c);paint(c);
    CHECK(a(px,0,0)==255&&a(px,W-1,H-1)==255);
    CGContextRelease(c);CGImageRelease(mask);CGImageRelease(image);CGImageRelease(smooth);
    puts("PASS cg-context-mask-clip: inverse/gray alpha, multiplication, CTM, interpolation and save/restore");
    return 0;
}
