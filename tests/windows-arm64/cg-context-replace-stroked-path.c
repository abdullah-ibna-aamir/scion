/* Current graphics-state outline, no drawing side effect, fill/clip parity. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define W 64
#define H 40
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-context-replace-stroked-path:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static CGContextRef context(uint8_t*p){
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if(c){CGContextSetShouldAntialias(c,false);CGContextSetLineWidth(c,4);CGContextSetRGBStrokeColor(c,1,1,1,1);
        CGContextSetRGBFillColor(c,1,1,1,1);CGContextSetLineJoin(c,kCGLineJoinMiter);CGContextSetLineCap(c,kCGLineCapButt);}
    return c;
}
static bool alpha(const uint8_t*p,int x,int y){return p[4*((H-1-y)*W+x)+3]>200;}
static bool zero(const uint8_t*p,size_t n){for(size_t i=0;i<n;i++)if(p[i])return false;return true;}
static void path(CGContextRef c){
    CGContextMoveToPoint(c,4,8);CGContextAddLineToPoint(c,28,8);CGContextAddLineToPoint(c,28,18);
}
int main(void){
    uint8_t a[W*H*4]={0},b[W*H*4]={0};
    CGContextRef direct=context(a),converted=context(b);CHECK(direct&&converted);
    CGFloat dash[]={6,4};
    CGContextSetLineDash(direct,1,dash,2);CGContextSetLineDash(converted,1,dash,2);
    CGContextTranslateCTM(direct,3,2);CGContextTranslateCTM(converted,3,2);
    CGContextScaleCTM(direct,1.5,1);CGContextScaleCTM(converted,1.5,1);
    path(direct);path(converted);
    CGPathRef old=CGContextCopyPath(converted);CHECK(old);
    CGContextReplacePathWithStrokedPath(converted);
    CHECK(zero(b,sizeof b));CGPathRef outlined=CGContextCopyPath(converted);
    CHECK(outlined&&!CGPathIsEmpty(outlined)&&!CGPathEqualToPath(outlined,old));
    CHECK(CGContextPathContainsPoint(converted,CGPointMake(5,8),kCGPathFill));
    CHECK(!CGContextPathContainsPoint(converted,CGPointMake(11,8),kCGPathFill));
    /* Replacement is current path, not saved graphics state. */
    CGContextSaveGState(converted);CGContextSetLineWidth(converted,1);
    CGContextSetLineDash(converted,0,NULL,0);CGContextRestoreGState(converted);
    CGPathRef after=CGContextCopyPath(converted);CHECK(after&&CGPathEqualToPath(after,outlined));CGPathRelease(after);
    CGContextStrokePath(direct);CGContextFillPath(converted);
    CHECK(!memcmp(a,b,sizeof a)&&alpha(b,10,10)&&!alpha(b,20,10));
    CHECK(CGContextIsPathEmpty(converted));CGPathRelease(old);CGPathRelease(outlined);
    /* Replace then clip must use the outline, not its interior or original
     * centreline. A closed ring remains hollow; no pixels are written until fill. */
    CGContextRelease(direct);CGContextRelease(converted);memset(a,0,sizeof a);memset(b,0,sizeof b);
    direct=context(a);converted=context(b);CHECK(direct&&converted);
    CGContextAddRect(direct,CGRectMake(16,10,20,18));CGContextAddRect(converted,CGRectMake(16,10,20,18));
    CGContextStrokePath(direct);CGContextReplacePathWithStrokedPath(converted);CHECK(zero(b,sizeof b));
    CGContextClip(converted);CHECK(CGContextIsPathEmpty(converted));CGContextFillRect(converted,CGRectMake(0,0,W,H));
    CHECK(!memcmp(a,b,sizeof a)&&alpha(b,15,18)&&!alpha(b,25,18));
    CGContextBeginPath(converted);CGContextReplacePathWithStrokedPath(converted);CHECK(CGContextIsPathEmpty(converted));
    CGContextRelease(direct);CGContextRelease(converted);
    puts("PASS cg-context-replace-stroked-path: current stroke style, no paint, state, CTM and fill/clip parity");
    return 0;
}
