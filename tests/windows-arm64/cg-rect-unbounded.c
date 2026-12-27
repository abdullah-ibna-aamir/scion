/* Pure rectangle model: the public infinite sentinel is not a finite box. */
#include <CoreGraphics/CoreGraphics.h>
#include <float.h>
#include <math.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"cg-rect-unbounded:%d: %s\n",__LINE__,#x); return 1; } } while (0)

int main(void) {
    CHECK(CGRectIsInfinite(CGRectInfinite));
    CHECK(!CGRectIsInfinite(CGRectNull)&&!CGRectIsInfinite(CGRectZero));
    CHECK(!CGRectIsInfinite(CGRectMake(0,0,DBL_MAX,DBL_MAX)));
    CGRect reversed=CGRectMake(DBL_MAX/2,DBL_MAX/2,-DBL_MAX,-DBL_MAX);
    CHECK(CGRectIsInfinite(reversed)&&CGRectEqualToRect(reversed,CGRectInfinite));
    CHECK(!CGRectIsNull(CGRectInfinite)&&!CGRectIsEmpty(CGRectInfinite));

    /* Finite coordinates outside the sentinel's numerical rectangle must
     * still be inside its unbounded region. Chosen sizes remain representable. */
    CGRect f=CGRectMake(DBL_MAX*.75,-DBL_MAX*.75,DBL_MAX/16,DBL_MAX/16);
    CGPoint p=CGPointMake(f.origin.x+f.size.width/2,f.origin.y+f.size.height/2);
    CHECK(CGRectContainsPoint(f,p)&&CGRectContainsPoint(CGRectInfinite,p));
    CHECK(CGRectContainsPoint(reversed,p));
    CHECK(!CGRectContainsPoint(CGRectInfinite,CGPointMake(NAN,1)));
    CHECK(!CGRectContainsPoint(CGRectInfinite,CGPointMake(INFINITY,1)));
    CHECK(CGRectContainsRect(CGRectInfinite,f)&&!CGRectContainsRect(f,CGRectInfinite));
    CHECK(CGRectIsInfinite(CGRectUnion(f,CGRectInfinite)));
    CHECK(CGRectIsInfinite(CGRectUnion(reversed,f)));
    CHECK(CGRectEqualToRect(CGRectIntersection(f,CGRectInfinite),f));
    CHECK(CGRectEqualToRect(CGRectIntersection(reversed,f),f));
    CHECK(CGRectIntersectsRect(CGRectInfinite,f)&&CGRectIntersectsRect(f,reversed));
    CHECK(CGRectIntersectsRect(CGRectInfinite,CGRectZero));
    CHECK(CGRectEqualToRect(CGRectIntersection(CGRectInfinite,CGRectZero),CGRectZero));
    CHECK(!CGRectIntersectsRect(CGRectInfinite,CGRectNull));
    CHECK(CGRectIsInfinite(CGRectUnion(CGRectInfinite,CGRectNull)));
    CHECK(CGRectIsInfinite(CGRectUnion(CGRectNull,reversed)));
    CHECK(CGRectIsNull(CGRectIntersection(CGRectInfinite,CGRectNull)));
    CHECK(CGRectIsNull(CGRectIntersection(CGRectNull,reversed)));
    CHECK(CGRectIsInfinite(CGRectIntersection(reversed,CGRectInfinite)));

    /* Ordinary finite geometry and normalization remain unchanged. */
    CGRect a=CGRectMake(10,10,-10,-10), b=CGRectMake(5,5,10,10);
    CHECK(CGRectEqualToRect(CGRectIntersection(a,b),CGRectMake(5,5,5,5)));
    CHECK(CGRectEqualToRect(CGRectUnion(a,b),CGRectMake(0,0,15,15)));
    /* A shared edge or corner produces a zero-area but non-null
     * intersection. The Boolean result must agree with that contract. */
    CGRect edge=CGRectMake(10,4,5,2), corner=CGRectMake(10,10,2,2);
    CHECK(CGRectIsEmpty(CGRectIntersection(a,edge))&&!CGRectIsNull(CGRectIntersection(a,edge)));
    CHECK(CGRectIntersectsRect(a,edge)&&CGRectIntersectsRect(edge,a));
    CHECK(CGRectIsEmpty(CGRectIntersection(a,corner))&&!CGRectIsNull(CGRectIntersection(a,corner)));
    CHECK(CGRectIntersectsRect(a,corner)&&CGRectIntersectsRect(corner,a));
    CHECK(!CGRectIntersectsRect(a,CGRectMake(11,4,2,2)));
    CHECK(CGRectEqualToRect(CGRectIntersection(reversed,a),CGRectMake(0,0,10,10)));
    CHECK(CGRectContainsPoint(CGRectInfinite,CGPointMake(-1e100,1e100)));
    CHECK(!CGRectContainsPoint(a,CGPointMake(-1,5)));
    puts("PASS cg-rect-unbounded: sentinel identity, outer finite coordinates, union/intersection and null precedence");
    return 0;
}
