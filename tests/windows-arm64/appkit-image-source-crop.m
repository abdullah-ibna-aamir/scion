/* Detached bitmap crop/point/scaled/flipped drawing used by UI image atlases. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#define W 18
#define H 12
#define CHECK(test) do{if(!(test)){fprintf(stderr,"appkit-image-source-crop:%d: %s\n",__LINE__,#test);return 1;}}while(0)
static int pixel(const uint8_t *p,int x,int row,int r,int g,int b,int a){
    p+=4*(row*W+x);return abs(p[0]-r)<=2&&abs(p[1]-g)<=2&&abs(p[2]-b)<=2&&abs(p[3]-a)<=2;
}
static int source(const uint8_t *p,int dx,int row,int sx,int sy){
    return pixel(p,dx,row,30+40*sx,20+60*sy,90,255);
}
int main(void){@autoreleasepool{
    NSBitmapImageRep *rep=[[[NSBitmapImageRep alloc]initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:3
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:16 bitsPerPixel:32]autorelease];
    CHECK(rep&&rep.bitmapData);
    for(int y=0;y<3;y++)for(int x=0;x<4;x++){
        uint8_t *p=rep.bitmapData+16*(2-y)+4*x;p[0]=30+40*x;p[1]=20+60*y;p[2]=90;p[3]=255;
    }
    NSImage *image=[[[NSImage alloc]initWithSize:NSMakeSize(4,3)]autorelease];
    [image addRepresentation:rep];CHECK(image.isValid);
    uint8_t dst[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef cg=CGBitmapContextCreate(dst,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);CHECK(cg);
    NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];CHECK(ctx);
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];
    ctx.shouldAntialias=NO;ctx.imageInterpolation=NSImageInterpolationNone;
    NSRect crop=NSMakeRect(1,1,2,1);
    [image drawAtPoint:NSMakePoint(3,4) fromRect:crop operation:NSCompositingOperationSourceOver fraction:1];
    CHECK(source(dst,3,H-1-4,1,1)&&source(dst,4,H-1-4,2,1));
    CHECK(pixel(dst,2,H-1-4,0,0,0,0)&&pixel(dst,5,H-1-4,0,0,0,0)&&pixel(dst,3,H-1-5,0,0,0,0));
    [image compositeToPoint:NSMakePoint(8,4) fromRect:crop operation:NSCompositingOperationSourceOver];
    CHECK(source(dst,8,H-1-4,1,1)&&source(dst,9,H-1-4,2,1)&&pixel(dst,10,H-1-4,0,0,0,0));
    [image drawAtPoint:NSMakePoint(1,1) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    CHECK(source(dst,1,H-1-1,0,0)&&source(dst,4,H-1-3,3,2));
    [image drawInRect:NSMakeRect(7,7,4,2) fromRect:crop operation:NSCompositingOperationSourceOver fraction:1];
    CHECK(source(dst,7,H-1-7,1,1)&&source(dst,8,H-1-8,1,1)&&source(dst,9,H-1-7,2,1)&&source(dst,10,H-1-8,2,1));
    /* Portion outside the image is not sampled or stretched to fill. */
    [image drawAtPoint:NSMakePoint(12,5) fromRect:NSMakeRect(-1,0,3,1) operation:NSCompositingOperationCopy fraction:1];
    CHECK(pixel(dst,12,H-1-5,0,0,0,0)&&source(dst,13,H-1-5,0,0)&&source(dst,14,H-1-5,1,0));
    [image drawAtPoint:NSMakePoint(13,8) fromRect:NSMakeRect(3,2,2,0) operation:NSCompositingOperationSourceOver fraction:1];
    CHECK(pixel(dst,13,H-1-8,0,0,0,0));
    CHECK([rep drawInRect:NSMakeRect(12,1,2,1) fromRect:crop operation:NSCompositingOperationSourceOver
       fraction:1 respectFlipped:YES hints:nil]);
    CHECK(source(dst,12,H-1-1,1,1)&&source(dst,13,H-1-1,2,1));
    [image drawAtPoint:NSMakePoint(14,3) fromRect:NSMakeRect(0,0,1,1) operation:NSCompositingOperationSourceOver fraction:.5];
    CHECK(pixel(dst,14,H-1-3,15,10,45,128));
    /* A flipped destination is still upright when explicitly respected. */
    memset(dst,0,sizeof dst);CGContextSaveGState(cg);CGContextTranslateCTM(cg,0,H);CGContextScaleCTM(cg,1,-1);
    NSGraphicsContext *flipped=[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES];
    [NSGraphicsContext setCurrentContext:flipped];
    [image drawInRect:NSMakeRect(2,1,2,2) fromRect:NSMakeRect(1,0,2,2)
       operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    CHECK(source(dst,2,1,1,1)&&source(dst,3,2,2,0));
    [image drawAtPoint:NSMakePoint(8,2) fromRect:NSMakeRect(2,1,1,2) operation:NSCompositingOperationSourceOver fraction:1];
    CHECK(source(dst,8,2,2,2)&&source(dst,8,3,2,1)&&pixel(dst,9,2,0,0,0,0));
    [image compositeToPoint:NSMakePoint(13,6) fromRect:NSMakeRect(1,0,1,2) operation:NSCompositingOperationSourceOver];
    CHECK(source(dst,13,4,1,1)&&source(dst,13,5,1,0)&&pixel(dst,13,6,0,0,0,0));
    CGContextRestoreGState(cg);[NSGraphicsContext restoreGraphicsState];CGContextRelease(cg);
    puts("PASS appkit-image-source-crop: logical crop dimensions, scaling, clipping, rep, alpha, flipped point drawing");return 0;
}}
