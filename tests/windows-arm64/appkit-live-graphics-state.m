/* Ordinary public AppKit context property model plus drawing output. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define W 8
#define H 8
#define CHECK(test) do{if(!(test)){fprintf(stderr,"appkit-live-graphics-state:%d: %s\n",__LINE__,#test);return 1;}}while(0)
static int pixel(const uint8_t *p,int x,int y,int r,int g,int b,int a){
    p+=4*((H-1-y)*W+x);return abs(p[0]-r)<=2&&abs(p[1]-g)<=2&&abs(p[2]-b)<=2&&abs(p[3]-a)<=2;
}
static int fractions(const uint8_t *p){for(int i=0;i<W*H;i++)if(p[4*i+3]&&p[4*i+3]<255)return 1;return 0;}
int main(void){@autoreleasepool{
    uint8_t dst[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef cg=CGBitmapContextCreate(dst,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(rgb);CHECK(cg);
    NSGraphicsContext *g=[NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];
    NSGraphicsContext *other=[NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];CHECK(g&&other);
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:g];
    CHECK(g.shouldAntialias&&g.compositingOperation==NSCompositingOperationSourceOver);
    g.shouldAntialias=NO;g.compositingOperation=NSCompositingOperationCopy;
    CHECK(!g.shouldAntialias&&!other.shouldAntialias&&other.compositingOperation==NSCompositingOperationCopy);
    [g saveGraphicsState];g.shouldAntialias=YES;g.compositingOperation=NSCompositingOperationMultiply;
    CHECK(g.shouldAntialias&&other.shouldAntialias&&g.compositingOperation==NSCompositingOperationMultiply);
    CGContextSetRGBFillColor(cg,1,1,1,1);CGContextFillRect(cg,CGRectMake(.25,1,1.5,1));
    CHECK(fractions(dst));memset(dst,0,sizeof dst);
    [g restoreGraphicsState];
    CHECK(!g.shouldAntialias&&g.compositingOperation==NSCompositingOperationCopy);
    CGContextSetRGBFillColor(cg,1,1,1,1);CGContextFillRect(cg,CGRectMake(.25,1,1.5,1));
    CHECK(!fractions(dst));memset(dst,0,sizeof dst);
    CGContextSetRGBFillColor(cg,1,0,0,1);CGContextFillRect(cg,CGRectMake(2,2,4,4));
    [NSGraphicsContext saveGraphicsState];g.compositingOperation=NSCompositingOperationMultiply;
    CGContextSetRGBFillColor(cg,0,1,0,1);CGContextFillRect(cg,CGRectMake(2,2,1,1));
    CHECK(pixel(dst,2,2,0,0,0,255));[NSGraphicsContext restoreGraphicsState];
    CHECK(g.compositingOperation==NSCompositingOperationCopy);
    CGContextSetRGBFillColor(cg,0,1,0,1);CGContextFillRect(cg,CGRectMake(3,2,1,1));
    CHECK(pixel(dst,3,2,0,255,0,255)&&pixel(dst,4,2,255,0,0,255));
    /* Quartz and AppKit share the same live state, including all represented blend modes. */
    for(NSUInteger i=0;i<=NSCompositingOperationLuminosity;i++){
        if(i==NSCompositingOperationHighlight)continue;
        g.compositingOperation=(NSCompositingOperation)i;CHECK(other.compositingOperation==(NSCompositingOperation)i);
    }
    CGContextSetBlendMode(cg,kCGBlendModeSourceIn);CGContextSetShouldAntialias(cg,true);
    CHECK(g.compositingOperation==NSCompositingOperationSourceIn&&g.shouldAntialias);
    [g saveGraphicsState];CGContextSetBlendMode(cg,kCGBlendModeDestinationOut);CGContextSetShouldAntialias(cg,false);
    CHECK(g.compositingOperation==NSCompositingOperationDestinationOut&&!g.shouldAntialias);
    [g restoreGraphicsState];CHECK(g.compositingOperation==NSCompositingOperationSourceIn&&g.shouldAntialias);
    [NSGraphicsContext restoreGraphicsState];CGContextRelease(cg);
    puts("PASS appkit-live-graphics-state: real alias/blend settings, nested restoration, Quartz/AppKit coherence and pixels");return 0;
}}
