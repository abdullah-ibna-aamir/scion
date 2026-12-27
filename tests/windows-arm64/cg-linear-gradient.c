/* Ordinary public axial gradient drawing into detached sample pixels. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define W 16
#define H 4
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-linear-gradient:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static unsigned c(const uint8_t*p,int x,int y,int channel){return p[4*((H-1-y)*W+x)+channel];}
static bool near(unsigned a,unsigned b){return a+1>=b&&a<=b+1;}
static bool rgba(const uint8_t*p,int x,int y,unsigned r,unsigned g,unsigned b,unsigned a){
    return near(c(p,x,y,0),r)&&near(c(p,x,y,1),g)&&near(c(p,x,y,2),b)&&near(c(p,x,y,3),a);
}
int main(void){
    uint8_t px[W*H*4]={0};
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB(),gray=CGColorSpaceCreateDeviceGray();CHECK(rgb&&gray);
    CGContextRef ctx=CGBitmapContextCreate(px,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);CHECK(ctx);
    CGFloat stops[]={1,0,0,1,0,0,1,1},locations[]={.25,.75};
    CGGradientRef g=CGGradientCreateWithColorComponents(rgb,stops,locations,2);CHECK(g);
    CGGradientRef retained=CGGradientRetain(g);CHECK(retained);CGGradientRelease(g);
    stops[0]=0;locations[0]=0; /* copies, not borrowed arrays */
    CGFloat grayscale[]={0,.5,1,.5};
    CGGradientRef translucent=CGGradientCreateWithColorComponents(gray,grayscale,NULL,2);CHECK(translucent);
    CGColorSpaceRelease(rgb);CGColorSpaceRelease(gray);
    CGContextSetShouldAntialias(ctx,false);
    CGPoint start=CGPointMake(4,0),end=CGPointMake(12,0);
    CGContextDrawLinearGradient(ctx,retained,start,end,0);
    CHECK(rgba(px,3,1,0,0,0,0)&&rgba(px,4,1,255,0,0,255));
    CHECK(rgba(px,7,1,159,0,96,255)&&rgba(px,11,1,0,0,255,255)&&rgba(px,12,1,0,0,0,0));

    memset(px,0,sizeof px);CGContextDrawLinearGradient(ctx,retained,start,end,kCGGradientDrawsBeforeStartLocation);
    CHECK(rgba(px,0,1,255,0,0,255)&&rgba(px,15,1,0,0,0,0));
    memset(px,0,sizeof px);CGContextDrawLinearGradient(ctx,retained,start,end,kCGGradientDrawsAfterEndLocation);
    CHECK(rgba(px,0,1,0,0,0,0)&&rgba(px,15,1,0,0,255,255));
    /* Regions omitted by drawing flags are not painted, even in Copy. */
    for(size_t i=0;i<sizeof px;i+=4){px[i]=255;px[i+1]=255;px[i+2]=0;px[i+3]=255;}
    CGContextSaveGState(ctx);CGContextSetBlendMode(ctx,kCGBlendModeCopy);
    CGContextDrawLinearGradient(ctx,retained,start,end,0);
    CHECK(rgba(px,1,1,255,255,0,255)&&rgba(px,5,1,255,0,0,255)&&rgba(px,14,1,255,255,0,255));
    CGContextRestoreGState(ctx);
    memset(px,0,sizeof px);CGContextDrawLinearGradient(ctx,translucent,CGPointMake(0,0),CGPointMake(16,0),0);
    CHECK(rgba(px,8,1,68,68,68,128)&&rgba(px,0,1,4,4,4,128));
    /* Clip in device coordinates, then transform user gradient axis. */
    memset(px,0,sizeof px);CGContextSaveGState(ctx);CGContextClipToRect(ctx,CGRectMake(7,0,4,H));
    CGContextTranslateCTM(ctx,2,0);CGContextScaleCTM(ctx,2,1);
    CGContextDrawLinearGradient(ctx,retained,CGPointMake(2,0),CGPointMake(6,0),
        kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
    CHECK(rgba(px,6,1,0,0,0,0)&&rgba(px,7,1,255,0,0,255)&&rgba(px,9,1,159,0,96,255)&&rgba(px,11,1,0,0,0,0));
    CGContextRestoreGState(ctx);
    /* Y axis follows user coordinates, not top-down bitmap rows. */
    memset(px,0,sizeof px);CGContextDrawLinearGradient(ctx,retained,CGPointMake(0,0),CGPointMake(0,H),0);
    CHECK(rgba(px,4,0,255,0,0,255)&&rgba(px,4,H-1,0,0,255,255));
    CGContextRelease(ctx);CGGradientRelease(retained);CGGradientRelease(translucent);
    puts("PASS cg-linear-gradient: owned RGB/gray stops, endpoint extension, alpha, CTM, clip and Copy exclusion");
    return 0;
}
