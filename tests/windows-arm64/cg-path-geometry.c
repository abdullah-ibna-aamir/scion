/* Pure public CoreGraphics calls. Local paths and an eight-by-eight bitmap;
 * no display, events, bundle, network or file access. */
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "cg-path-geometry:%d: %s\n", __LINE__, #x); return 1; } } while (0)
static bool near(CGFloat a, CGFloat b) { return fabs(a-b) < 1e-9; }
static bool box(CGRect r, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    return near(r.origin.x,x) && near(r.origin.y,y) && near(r.size.width,w) && near(r.size.height,h);
}
static bool sameSize(CGSize s, CGFloat x, CGFloat y) { return near(s.width,x) && near(s.height,y); }
static int bounds(void) {
    CGMutablePathRef p = CGPathCreateMutable(), q = CGPathCreateMutable(), s = CGPathCreateMutable();
    CHECK(p && q && s && CGRectIsNull(CGPathGetPathBoundingBox(p)));
    CGPathMoveToPoint(p,0,0,0);
    CGPathAddQuadCurveToPoint(p,0,5,10,10,0);
    CHECK(box(CGPathGetPathBoundingBox(p),0,0,10,5));
    CHECK(box(CGPathGetBoundingBox(p),0,0,10,10)); /* controls, a different API */
    CGPathCloseSubpath(p);
    CGPathMoveToPoint(p,0,-4,2); CGPathAddLineToPoint(p,0,-2,-3);
    CHECK(box(CGPathGetPathBoundingBox(p),-4,-3,14,8));
    CGPathMoveToPoint(q,0,0,0);
    CGPathAddCurveToPoint(q,0,0,12,12,12,12,0);
    CHECK(box(CGPathGetPathBoundingBox(q),0,0,12,9));
    CHECK(box(CGPathGetBoundingBox(q),0,0,12,12));
    /* y(t)=6t(1-t)(1-2t): two interior extrema at ±1/sqrt(3). */
    CGPathMoveToPoint(s,0,0,0); CGPathAddCurveToPoint(s,0,1,2,2,-2,3,0);
    CHECK(box(CGPathGetPathBoundingBox(s),0,-1/sqrt(3.0),3,2/sqrt(3.0)));
    CGPathRelease(s); CGPathRelease(q); CGPathRelease(p);
    return 0;
}
static int pathCopies(void) {
    CGMutablePathRef p = CGPathCreateMutable(), expected = CGPathCreateMutable();
    CGAffineTransform t = CGAffineTransformMake(2,1,-1,3,5,-4);
    CHECK(p && expected);
    CGPathMoveToPoint(p,0,-0.0,1);
    CGPathAddLineToPoint(p,0,2,3);
    CGPathAddQuadCurveToPoint(p,0,4,6,7,1);
    CGPathAddCurveToPoint(p,0,2,1,-1,4,1,3); CGPathCloseSubpath(p);
    /* Hand-transformed literals verify controls and the close element, not
     * merely that the operations preserve an axis-aligned bounding box. */
    CGPathMoveToPoint(expected,0,4,-1);
    CGPathAddLineToPoint(expected,0,6,7);
    CGPathAddQuadCurveToPoint(expected,0,7,18,18,6);
    CGPathAddCurveToPoint(expected,0,8,1,-1,7,4,6); CGPathCloseSubpath(expected);
    CGPathRef copy = CGPathCreateCopyByTransformingPath(p,&t);
    CGMutablePathRef mutable = CGPathCreateMutableCopyByTransformingPath(p,0);
    CGPathRef noTransform = CGPathCreateCopyByTransformingPath(p,0);
    CHECK(copy && mutable && noTransform);
    CHECK(CGPathEqualToPath(copy,expected) && CGPathEqualToPath(expected,copy));
    CHECK(CGPathEqualToPath(mutable,p) && CGPathEqualToPath(noTransform,p));
    CHECK(!CGPathEqualToPath(p,copy));
    CGPoint current = CGPathGetCurrentPoint(copy);
    CHECK(near(current.x,4) && near(current.y,-1));
    CGPathAddLineToPoint(mutable,0,42,99);
    CHECK(!CGPathEqualToPath(p,mutable) && CGPathEqualToPath(p,noTransform));
    CGPathRelease(p); CGPathRelease(expected);
    CHECK(!CGRectIsNull(CGPathGetPathBoundingBox(copy)));
    CGPathRelease(copy); CGPathRelease(noTransform); CGPathRelease(mutable);
    /* Same path bounding box, different element types; signed zero equal. */
    CGMutablePathRef a = CGPathCreateMutable(), b = CGPathCreateMutable(), c = CGPathCreateMutable();
    CGPathMoveToPoint(a,0,0,0); CGPathAddLineToPoint(a,0,4,0);
    CGPathMoveToPoint(b,0,-0.0,0); CGPathAddQuadCurveToPoint(b,0,2,0,4,0);
    CGPathMoveToPoint(c,0,-0.0,0); CGPathAddLineToPoint(c,0,4,0);
    CHECK(!CGPathEqualToPath(a,b) && CGPathEqualToPath(a,c));
    CGPathRelease(a); CGPathRelease(b); CGPathRelease(c);
    return 0;
}
static int sizes(void) {
    unsigned char pixels[8*8*4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB(); CHECK(space);
    CGContextRef c = CGBitmapContextCreate(pixels,8,8,8,32,space,kCGImageAlphaPremultipliedLast);
    CHECK(c); CGColorSpaceRelease(space);
    CGContextTranslateCTM(c,17,-9);
    CHECK(sameSize(CGContextConvertSizeToDeviceSpace(c,CGSizeMake(4,2)),4,2));
    CGContextSaveGState(c);
    CGContextConcatCTM(c,CGAffineTransformMake(2,1,-1,3,13,-8));
    CGSize transformed = CGContextConvertSizeToDeviceSpace(c,CGSizeMake(4,2));
    CHECK(sameSize(transformed,6,10));
    CHECK(sameSize(CGContextConvertSizeToUserSpace(c,transformed),4,2));
    CGContextRestoreGState(c);
    CHECK(sameSize(CGContextConvertSizeToUserSpace(c,CGSizeMake(-4,2)),-4,2));
    CGContextRelease(c);
    return 0;
}
int main(void) {
    if (bounds() || pathCopies() || sizes()) return 1;
    puts("PASS cg-path-geometry: bounds, transformed copies, equality and CTM sizes");
    return 0;
}
