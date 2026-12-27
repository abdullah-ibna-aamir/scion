/* Detached synthetic ordinary bitmap strokes. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define W 48
#define H 48
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-context-dashed-strokes:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static bool ink(const uint8_t*p,int x,int y){return p[4*((H-1-y)*W+x)+3]>200;}
static bool clear(const uint8_t*p,int x,int y){return p[4*((H-1-y)*W+x)+3]<20;}
static void line(CGContextRef c,CGFloat x1,CGFloat y1,CGFloat x2,CGFloat y2){
    CGContextMoveToPoint(c,x1,y1);CGContextAddLineToPoint(c,x2,y2);CGContextStrokePath(c);
}
int main(void){
    uint8_t px[W*H*4]={0};
    CGColorSpaceRef s=CGColorSpaceCreateDeviceRGB();CHECK(s);
    CGContextRef c=CGBitmapContextCreate(px,W,H,8,W*4,s,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(s);CHECK(c);
    CGContextSetRGBStrokeColor(c,1,1,1,1);
    CGContextSetShouldAntialias(c,false);CGContextSetLineWidth(c,2);
    CGContextSetLineCap(c,kCGLineCapButt);CGContextSetLineJoin(c,kCGLineJoinMiter);
    CGFloat pattern[]={4,4};CGContextSetLineDash(c,0,pattern,2);
    pattern[0]=20; /* setter copies the caller's array */
    line(c,2,8,34,8);
    CHECK(ink(px,3,8)&&clear(px,7,8)&&ink(px,11,8)&&clear(px,15,8));
    CHECK(ink(px,27,8)&&clear(px,31,8));
    memset(px,0,sizeof px);
    CGContextSaveGState(c);pattern[0]=4;
    CGContextSetLineDash(c,2,pattern,2);line(c,2,8,34,8);
    CHECK(ink(px,2,8)&&clear(px,5,8)&&ink(px,9,8)&&clear(px,13,8));
    CGContextRestoreGState(c);memset(px,0,sizeof px);line(c,2,8,34,8);
    CHECK(ink(px,3,8)&&clear(px,7,8)&&ink(px,11,8));
    memset(px,0,sizeof px);CGContextSaveGState(c);
    CGContextSetLineDash(c,0,NULL,0);line(c,2,8,34,8);
    CHECK(ink(px,3,8)&&ink(px,7,8)&&ink(px,31,8));
    CGContextRestoreGState(c);
    /* User units under nonuniform scale, not geometric-mean scale. */
    memset(px,0,sizeof px);CGContextSaveGState(c);
    CGContextScaleCTM(c,2,1);line(c,2,8,20,8);
    CHECK(ink(px,5,8)&&ink(px,10,8)&&clear(px,14,8)&&ink(px,22,8));
    CGContextRestoreGState(c);
    /* Painted run crosses a vertex; independent subpath resets phase. */
    memset(px,0,sizeof px);CGFloat turn[]={6,4};
    CGContextSetLineDash(c,0,turn,2);
    CGContextMoveToPoint(c,2,16);CGContextAddLineToPoint(c,5,16);
    CGContextAddLineToPoint(c,5,28);
    CGContextMoveToPoint(c,16,16);CGContextAddLineToPoint(c,32,16);
    CGContextStrokePath(c);
    CHECK(ink(px,4,16)&&ink(px,5,18)&&clear(px,5,21)&&ink(px,5,25));
    CHECK(ink(px,17,16)&&clear(px,23,16)&&ink(px,27,16));
    memset(px,0,sizeof px);CGFloat odd[]={3};
    CGContextSetLineDash(c,0,odd,1);line(c,2,8,34,8);
    CHECK(ink(px,3,8)&&clear(px,6,8)&&ink(px,9,8)&&clear(px,12,8));
    /* The closing seam must be joined (miter), not capped separately. */
    memset(px,0,sizeof px);CGFloat seam[]={10,4};
    CGContextSetLineDash(c,0,seam,2);CGContextSetLineWidth(c,4);
    CGContextMoveToPoint(c,8,8);CGContextAddLineToPoint(c,20,8);
    CGContextAddLineToPoint(c,20,20);CGContextAddLineToPoint(c,8,20);
    CGContextClosePath(c);CGContextStrokePath(c);
    CHECK(ink(px,6,6)&&ink(px,9,8)&&clear(px,16,16));
    CGContextRelease(c);
    puts("PASS cg-context-dashed-strokes: phase, copy/save/restore, user-space scale, joins and repeated runs");
    return 0;
}
