/* Public path queries; no display/window or external input. */
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"cg-path-point-transform:%d: %s\n",__LINE__,#x); return 1; } } while (0)

int main(void) {
    CGPathRef box=CGPathCreateWithRect(CGRectMake(10,10,10,10),NULL);
    CGPathRef before=CGPathCreateCopy(box);
    CHECK(box && before);
    CHECK(CGPathContainsPoint(box,NULL,CGPointMake(15,15),false));
    CHECK(!CGPathContainsPoint(box,NULL,CGPointMake(5,5),true));

    CGAffineTransform translation=CGAffineTransformMakeTranslation(10,10);
    CHECK(CGPathContainsPoint(box,&translation,CGPointMake(5,5),false));
    CHECK(CGPathContainsPoint(box,&translation,CGPointMake(5,5),true));
    CHECK(!CGPathContainsPoint(box,&translation,CGPointMake(25,25),false));
    CGAffineTransform scale=CGAffineTransformMakeScale(2,3);
    CHECK(CGPathContainsPoint(box,&scale,CGPointMake(7,5),false));
    CHECK(!CGPathContainsPoint(box,&scale,CGPointMake(15,15),false));

    /* Hand-computed query coordinates: (8,4) -> (17,16);
       (16,8) -> (29,36). Neither case requires inverse transforms. */
    CGAffineTransform shear=CGAffineTransformMake(2,1,-1,3,5,-4);
    CHECK(CGPathContainsPoint(box,&shear,CGPointMake(8,4),false));
    CHECK(!CGPathContainsPoint(box,&shear,CGPointMake(16,8),true));
    CGAffineTransform reflected=CGAffineTransformMake(-2,0,0,1,40,0);
    CHECK(CGPathContainsPoint(box,&reflected,CGPointMake(13,15),true));
    CHECK(!CGPathContainsPoint(box,&reflected,CGPointMake(3,15),false));
    CGAffineTransform collapsed=CGAffineTransformMake(0,0,0,0,15,15);
    CHECK(CGPathContainsPoint(box,&collapsed,CGPointMake(-100,200),false));
    collapsed.ty=5;
    CHECK(!CGPathContainsPoint(box,&collapsed,CGPointMake(-100,200),true));
    CHECK(!CGPathContainsPoint(box,NULL,CGPointMake(NAN,15),false));
    CHECK(!CGPathContainsPoint(box,NULL,CGPointMake(-INFINITY,15),false));
    CHECK(CGPathEqualToPath(box,before));
    CGPathRelease(before); CGPathRelease(box);

    /* Same orientation nested paths: nonzero fills both, even-odd has a
     * hole. The transform moves just the sampled point. */
    CGMutablePathRef nested=CGPathCreateMutable();
    CHECK(nested);
    CGPathAddRect(nested,NULL,CGRectMake(0,0,30,30));
    CGPathAddRect(nested,NULL,CGRectMake(10,10,10,10));
    CHECK(CGPathContainsPoint(nested,&translation,CGPointMake(5,5),false));
    CHECK(!CGPathContainsPoint(nested,&translation,CGPointMake(5,5),true));
    CHECK(CGPathContainsPoint(nested,&translation,CGPointMake(-5,-5),false));
    CHECK(CGPathContainsPoint(nested,&translation,CGPointMake(-5,-5),true));
    CHECK(!CGPathContainsPoint(nested,&translation,CGPointMake(25,25),false));
    CGPathRelease(nested);

    CGPathRef ellipse=CGPathCreateWithEllipseInRect(CGRectMake(10,10,20,10),NULL);
    CHECK(ellipse);
    CHECK(CGPathContainsPoint(ellipse,&translation,CGPointMake(10,5),false));
    CHECK(!CGPathContainsPoint(ellipse,&translation,CGPointMake(25,5),false));
    CGPathRelease(ellipse);
    puts("PASS cg-path-point-transform: transformed query, winding rules, singular affine and unchanged path");
    return 0;
}
