/* Public CGContext path bounds in current user coordinates. No drawing,
 * no window, no system or user input. */
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"cg-context-path-user-bounds:%d: %s\n",__LINE__,#c);return 1;}}while(0)
static bool near(double a,double b){return fabs(a-b)<1e-8;}
static bool rectIs(CGRect r,double x,double y,double w,double h){
    return near(r.origin.x,x)&&near(r.origin.y,y)&&near(r.size.width,w)&&near(r.size.height,h);
}
int main(void) {
    unsigned char pixels[8*8*4]={0};
    CGColorSpaceRef color=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(pixels,8,8,8,32,color,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(color);CHECK(c);
    CHECK(CGRectIsNull(CGContextGetPathBoundingBox(c)));
    CGContextSaveGState(c);
    CGContextConcatCTM(c,CGAffineTransformMake(2,1,-1,2,10,-4));
    CGContextMoveToPoint(c,0,1);CGContextAddLineToPoint(c,4,-3);
    CGContextAddQuadCurveToPoint(c,-2,11,8,2);
    CGContextAddCurveToPoint(c,12,15,5,-2,1,4);CGContextClosePath(c);
    /* Coordinates are now recovered using the inverse affine matrix.
     * In particular, both quadratic and cubic controls contribute. */
    CGPathRef before=CGContextCopyPath(c);CHECK(before);
    CHECK(rectIs(CGContextGetPathBoundingBox(c),-2,-3,14,18));
    CHECK(rectIs(CGPathGetBoundingBox(before),-2,-3,14,18));
    CGPathRef after=CGContextCopyPath(c);CHECK(after&&CGPathEqualToPath(before,after));
    CGPathRelease(before);CGPathRelease(after);
    CGContextRestoreGState(c);
    /* A saved graphics state does not include the path. The points built
     * under the prior transform have these independently computed bounds
     * in the now-identity user coordinate system. */
    CHECK(rectIs(CGContextGetPathBoundingBox(c),-5,-6,29,44));
    CGContextBeginPath(c);CHECK(CGRectIsNull(CGContextGetPathBoundingBox(c)));
    CGContextMoveToPoint(c,0,0);CGContextAddLineToPoint(c,2,0);CGContextAddLineToPoint(c,2,2);
    CGContextSaveGState(c);
    CGContextConcatCTM(c,CGAffineTransformMake(1,0,1,1,0,0));
    /* Inverse shear maps the actual vertices to (0,0), (2,0), (0,2).
     * Inverse-transforming the old device rectangle would invent x=-2. */
    CHECK(rectIs(CGContextGetPathBoundingBox(c),0,0,2,2));
    CGPathRef triangle=CGContextCopyPath(c);CHECK(triangle);
    CHECK(rectIs(CGPathGetBoundingBox(triangle),0,0,2,2));CGPathRelease(triangle);
    CGContextRestoreGState(c);CHECK(rectIs(CGContextGetPathBoundingBox(c),0,0,2,2));
    CGContextBeginPath(c);CGContextMoveToPoint(c,1,3);
    CGContextSaveGState(c);CGContextTranslateCTM(c,2,1);
    CHECK(rectIs(CGContextGetPathBoundingBox(c),-1,2,0,0));CGContextRestoreGState(c);
    CHECK(rectIs(CGContextGetPathBoundingBox(c),1,3,0,0)&&!CGContextIsPathEmpty(c));
    CGContextRelease(c);
    puts("PASS cg-context-path-user-bounds: actual transformed control points and current CTM");
    return 0;
}
