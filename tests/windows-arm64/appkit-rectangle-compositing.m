/* Ordinary overlay and outlined-cell rectangle convenience operations. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define W 18
#define H 14
#define CHECK(test) do{if(!(test)){fprintf(stderr,"appkit-rectangle-compositing:%d: %s\n",__LINE__,#test);return 1;}}while(0)
static int pixel(const uint8_t *p,int x,int y,int r,int g,int b,int a){
    p+=4*((H-1-y)*W+x);return abs(p[0]-r)<=2&&abs(p[1]-g)<=2&&abs(p[2]-b)<=2&&abs(p[3]-a)<=2;
}
int main(void){@autoreleasepool{
    uint8_t dst[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(dst,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(rgb);CHECK(c);
    NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];CHECK(ctx);
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];ctx.shouldAntialias=NO;
    CGContextSetRGBFillColor(c,1,0,0,1);CGContextFillRect(c,CGRectMake(0,0,W,H));
    ctx.compositingOperation=NSCompositingOperationSourceAtop;
    [[NSColor greenColor]setFill];NSRectFillUsingOperation(NSMakeRect(1,1,2,2),NSCompositingOperationMultiply);
    CHECK(pixel(dst,1,1,0,0,0,255)&&pixel(dst,0,1,255,0,0,255)&&ctx.compositingOperation==NSCompositingOperationSourceAtop);
    NSRect rects[]={NSMakeRect(4,1,2,2),NSMakeRect(7,1,2,2)};
    NSColor *colors[]={[NSColor whiteColor],[NSColor blueColor]};
    NSRectFillListWithColorsUsingOperation(rects,colors,2,NSCompositingOperationMultiply);
    CHECK(pixel(dst,4,1,255,0,0,255)&&pixel(dst,7,1,0,0,0,255)&&pixel(dst,6,1,255,0,0,255));
    [[NSColor colorWithRed:0 green:1 blue:0 alpha:.5]setFill];
    NSRect other[]={NSMakeRect(10,1,2,2),NSMakeRect(13,1,2,2)};
    NSRectFillListUsingOperation(other,2,NSCompositingOperationSourceIn);
    CHECK(pixel(dst,10,1,0,128,0,128)&&pixel(dst,13,2,0,128,0,128)&&pixel(dst,12,2,255,0,0,255));
    CHECK(ctx.compositingOperation==NSCompositingOperationSourceAtop);
    [[NSColor clearColor]setFill];NSRectFill(NSMakeRect(0,4,1,2));NSRectFillList(other,2);
    CHECK(pixel(dst,0,4,0,0,0,0)&&pixel(dst,10,1,0,0,0,0)&&pixel(dst,13,2,0,0,0,0));
    NSRectFillListUsingOperation(rects,2,NSCompositingOperationClear);
    CHECK(pixel(dst,4,1,0,0,0,0)&&pixel(dst,7,1,0,0,0,0));
    /* Frame helpers use current FILL color, contain their paint and do
     * not consume a caller's current path or alter its blend mode. */
    memset(dst,0,sizeof dst);CGContextMoveToPoint(c,2,2);CGContextAddLineToPoint(c,6,3);
    [[NSColor colorWithRed:1 green:1 blue:0 alpha:.5]setFill];[[NSColor blueColor]setStroke];
    NSFrameRectWithWidthUsingOperation(NSMakeRect(3,5,6,5),1,NSCompositingOperationSourceOver);
    CHECK(pixel(dst,3,5,128,128,0,128)&&pixel(dst,8,9,128,128,0,128)&&pixel(dst,4,5,128,128,0,128));
    CHECK(pixel(dst,5,7,0,0,0,0)&&pixel(dst,2,5,0,0,0,0));
    CHECK(CGContextGetPathCurrentPoint(c).x==6&&!CGContextIsPathEmpty(c)&&ctx.compositingOperation==NSCompositingOperationSourceAtop);
    NSFrameRectWithWidthUsingOperation(NSMakeRect(12,5,3,2),10,NSCompositingOperationSourceOver);
    CHECK(pixel(dst,12,5,128,128,0,128)&&pixel(dst,14,6,128,128,0,128)&&pixel(dst,15,5,0,0,0,0)&&pixel(dst,12,4,0,0,0,0));
    NSFrameRectWithWidth(NSMakeRect(12,9,3,3),0);NSFrameRectWithWidth(NSMakeRect(12,9,3,3),-1);
    CHECK(pixel(dst,12,9,0,0,0,0));
    [[NSColor redColor]setFill];NSRectFill(NSMakeRect(3,5,6,5));NSFrameRectWithWidthUsingOperation(NSMakeRect(3,5,6,5),1,NSCompositingOperationClear);
    CHECK(pixel(dst,3,5,0,0,0,0)&&pixel(dst,5,7,255,0,0,255));
    NSRectFillList(rects,-1);NSRectFillListWithColorsUsingOperation(rects,colors,0,NSCompositingOperationCopy);
    CGContextBeginPath(c);[NSGraphicsContext restoreGraphicsState];CGContextRelease(c);
    puts("PASS appkit-rectangle-compositing: explicit and copy operations, colors, inside frame width, preserved path/state");return 0;
}}
