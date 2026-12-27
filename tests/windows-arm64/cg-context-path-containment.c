/* Detached public context query: no painting or real window. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"cg-context-path-containment:%d: %s\n",__LINE__,#x); return 1; } } while (0)
static bool hit(CGContextRef c,float x,float y,CGPathDrawingMode m) {
    return CGContextPathContainsPoint(c,CGPointMake(x,y),m);
}
int main(void) {
    uint8_t pixels[64*64*4]={0};
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();CHECK(rgb);
    CGContextRef c=CGBitmapContextCreate(pixels,64,64,8,64*4,rgb,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb); CHECK(c);
    CHECK(!hit(c,20,15,kCGPathFill) && !hit(c,20,15,kCGPathStroke));

    /* Query is geometric rather than clipped/current paint alpha. */
    CGContextClipToRect(c,CGRectMake(0,0,2,2));
    CGContextSetAlpha(c,0);
    CGContextSetRGBFillColor(c,1,0,0,0); CGContextSetRGBStrokeColor(c,0,0,1,0);
    CGContextSetLineWidth(c,4);
    CGContextAddRect(c,CGRectMake(10,10,20,10));
    CGPathRef original=CGContextCopyPath(c);CHECK(original);
    CHECK(hit(c,20,15,kCGPathFill)&&!hit(c,20,15,kCGPathStroke));
    CHECK(hit(c,20,15,kCGPathFillStroke));
    CHECK(!hit(c,9,15,kCGPathFill)&&hit(c,9,15,kCGPathStroke));
    CHECK(hit(c,9,15,kCGPathEOFillStroke));
    CHECK(!hit(c,7,15,kCGPathFillStroke));
    CHECK(hit(c,11,15,kCGPathStroke)); /* both sides of the outline */
    CHECK(!hit(c,13,15,kCGPathStroke));
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,5,2);
    CHECK(hit(c,15,13,kCGPathFill));
    CHECK(hit(c,4,13,kCGPathStroke));
    CHECK(!hit(c,2,13,kCGPathFillStroke));
    CGContextRestoreGState(c);
    CGPathRef after=CGContextCopyPath(c);CHECK(after&&CGPathEqualToPath(original,after));
    CGPathRelease(after);CGPathRelease(original);

    /* Same-orientation nested rectangles: winding fills the hole whereas
     * even-odd does not. For combined modes a hit on either area is enough. */
    CGContextBeginPath(c);
    CGContextAddRect(c,CGRectMake(5,5,40,40));
    CGContextAddRect(c,CGRectMake(15,15,20,20));
    CHECK(hit(c,25,25,kCGPathFill));
    CHECK(!hit(c,25,25,kCGPathEOFill)&&!hit(c,25,25,kCGPathEOFillStroke));
    CHECK(!hit(c,16,25,kCGPathEOFill)&&hit(c,16,25,kCGPathEOFillStroke));
    CHECK(hit(c,10,10,kCGPathEOFill));

    /* An unclosed triangle must not contribute hits, even when a separate
     * closed subpath does. Closing that triangle makes its interior valid. */
    CGContextBeginPath(c);
    CGContextAddRect(c,CGRectMake(30,30,10,10));
    CGContextMoveToPoint(c,5,5);CGContextAddLineToPoint(c,15,5);
    CGContextAddLineToPoint(c,10,15);
    CHECK(!hit(c,10,8,kCGPathFill)&&!hit(c,10,5.5,kCGPathStroke));
    CHECK(hit(c,35,35,kCGPathFill));
    CGContextClosePath(c);
    CHECK(hit(c,10,8,kCGPathFill)&&hit(c,10,5.5,kCGPathStroke));

    CGContextBeginPath(c);
    CGContextSaveGState(c);CGContextScaleCTM(c,2,2);
    CGContextAddRect(c,CGRectMake(8,8,8,10));
    CHECK(hit(c,12,13,kCGPathFill)&&!hit(c,12,13,kCGPathStroke));
    CHECK(hit(c,7,13,kCGPathStroke)&&!hit(c,5,13,kCGPathStroke));
    CGContextRestoreGState(c);
    CHECK(hit(c,24,26,kCGPathFill));
    for(size_t i=0;i<sizeof pixels;i++)CHECK(pixels[i]==0);
    CGContextRelease(c);
    puts("PASS cg-context-path-containment: closed fill/stroke modes, winding, CTM and unchanged pixels");
    return 0;
}
