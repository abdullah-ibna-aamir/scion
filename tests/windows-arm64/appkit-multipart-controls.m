/* Ordinary detached three/nine-part bitmap controls, including tile repeat
 * and clipping, cap orientation and independent flipped context. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define W 24
#define H 18
#define CHECK(test) do{if(!(test)){fprintf(stderr,"appkit-multipart-controls:%d: %s\n",__LINE__,#test);return 1;}}while(0)
enum { RED,GREEN,BLUE,YELLOW,MAGENTA,CYAN,WHITE,BLACK };
static const uint8_t rgba[][4]={{255,0,0,255},{0,255,0,255},{0,0,255,255},{255,255,0,255},
 {255,0,255,255},{0,255,255,255},{255,255,255,255},{0,0,0,255}};
static NSImage *swatch(int w,int h,const int *colors){
    NSBitmapImageRep *r=[[[NSBitmapImageRep alloc]initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8
          samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:4*w bitsPerPixel:32]autorelease];
    if(!r||!r.bitmapData)return nil;
    for(int i=0;i<w*h;i++)memcpy(r.bitmapData+4*i,rgba[colors[i]],4);
    NSImage *image=[[[NSImage alloc]initWithSize:NSMakeSize(w,h)]autorelease];[image addRepresentation:r];return image;
}
static int pixel(const uint8_t *p,int x,int row,int color,int alpha){
    p+=4*(row*W+x);
    if(!alpha)return p[0]<=2&&p[1]<=2&&p[2]<=2&&p[3]<=2;
    return abs(p[0]-rgba[color][0]*alpha/255)<=2&&abs(p[1]-rgba[color][1]*alpha/255)<=2&&
        abs(p[2]-rgba[color][2]*alpha/255)<=2&&abs(p[3]-alpha)<=2;
}
#define YPIX(x,y,color) pixel(dst,(x),H-1-(y),(color),255)
int main(void){@autoreleasepool{
    NSImage *green=swatch(1,1,(int[]){GREEN}),*yellow=swatch(1,1,(int[]){YELLOW});
    NSImage *hStripe=swatch(2,1,(int[]){RED,BLUE}),*vStripe=swatch(1,2,(int[]){RED,BLUE});
    NSImage *magenta=swatch(1,1,(int[]){MAGENTA}),*cyan2=swatch(2,2,(int[]){CYAN,CYAN,CYAN,CYAN});
    NSImage *checker=swatch(2,2,(int[]){WHITE,BLACK,BLACK,WHITE});
    CHECK(green&&yellow&&hStripe&&vStripe&&magenta&&cyan2&&checker);
    uint8_t dst[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(dst,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(rgb);CHECK(c);
    NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];ctx.shouldAntialias=NO;ctx.imageInterpolation=NSImageInterpolationNone;
    NSDrawThreePartImage(NSMakeRect(2,1,9,2),green,hStripe,yellow,NO,NSCompositingOperationSourceOver,1,NO);
    CHECK(YPIX(2,1,GREEN)&&YPIX(3,1,RED)&&YPIX(4,2,BLUE)&&YPIX(5,1,RED)&&YPIX(9,2,RED)&&YPIX(10,1,YELLOW));
    CHECK(pixel(dst,11,H-1-1,BLACK,0)&&pixel(dst,3,H-1-3,BLACK,0));
    NSDrawThreePartImage(NSMakeRect(15,1,2,9),green,vStripe,yellow,YES,NSCompositingOperationSourceOver,1,NO);
    CHECK(YPIX(15,1,YELLOW)&&YPIX(15,2,BLUE)&&YPIX(16,3,RED)&&YPIX(15,4,BLUE)&&YPIX(16,8,BLUE)&&YPIX(15,9,GREEN));
    /* Nine parts: opposing corner sizes establish edge dimensions. */
    NSDrawNinePartImage(NSMakeRect(2,6,10,8),magenta,hStripe,yellow,vStripe,checker,vStripe,green,hStripe,cyan2,
         NSCompositingOperationSourceOver,1,NO);
    CHECK(YPIX(2,13,MAGENTA)&&YPIX(3,13,RED)&&YPIX(4,13,BLUE)&&YPIX(5,13,RED));
    CHECK(YPIX(10,13,YELLOW)&&YPIX(11,13,YELLOW)&&YPIX(2,6,GREEN)&&YPIX(2,7,GREEN)&&YPIX(10,6,CYAN)&&YPIX(11,7,CYAN));
    CHECK(YPIX(2,8,BLUE)&&YPIX(2,9,RED)&&YPIX(3,8,BLACK)&&YPIX(4,8,WHITE)&&YPIX(3,9,WHITE)&&YPIX(5,8,BLACK));
    CHECK(pixel(dst,12,H-1-13,BLACK,0)&&pixel(dst,2,H-1-14,BLACK,0));
    NSDrawThreePartImage(NSMakeRect(20,2,3,1),green,nil,yellow,NO,NSCompositingOperationSourceOver,.5,NO);
    CHECK(pixel(dst,20,H-1-2,GREEN,128)&&pixel(dst,21,H-1-2,BLACK,0)&&pixel(dst,22,H-1-2,YELLOW,128));
    /* Too-small frame shrinks opposing caps without overflow. */
    NSDrawThreePartImage(NSMakeRect(20,5,1,1),green,hStripe,yellow,NO,NSCompositingOperationSourceOver,1,NO);
    CHECK(pixel(dst,19,H-1-5,BLACK,0)&&pixel(dst,21,H-1-5,BLACK,0));
    memset(dst,0,sizeof dst);CGContextSaveGState(c);CGContextTranslateCTM(c,0,H);CGContextScaleCTM(c,1,-1);
    NSGraphicsContext *flipped=[NSGraphicsContext graphicsContextWithCGContext:c flipped:YES];[NSGraphicsContext setCurrentContext:flipped];
    NSDrawNinePartImage(NSMakeRect(2,2,10,8),magenta,hStripe,yellow,vStripe,checker,vStripe,green,hStripe,cyan2,
         NSCompositingOperationSourceOver,1,YES);
    CHECK(pixel(dst,2,2,MAGENTA,255)&&pixel(dst,10,2,YELLOW,255)&&pixel(dst,2,9,GREEN,255)&&pixel(dst,11,9,CYAN,255));
    CHECK(pixel(dst,3,3,WHITE,255)&&pixel(dst,4,3,BLACK,255)&&pixel(dst,3,4,BLACK,255));
    NSDrawThreePartImage(NSMakeRect(15,1,2,9),green,vStripe,yellow,YES,NSCompositingOperationSourceOver,1,YES);
    CHECK(pixel(dst,15,1,YELLOW,255)&&pixel(dst,15,2,RED,255)&&pixel(dst,15,3,BLUE,255)&&pixel(dst,15,9,GREEN,255));
    CGContextRestoreGState(c);[NSGraphicsContext restoreGraphicsState];CGContextRelease(c);
    puts("PASS appkit-multipart-controls: native tile repeats, caps, nine-region edges, bounds, alpha, flipped orientation");return 0;
}}
