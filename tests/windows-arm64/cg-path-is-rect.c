/* Public CoreGraphics path queries using synthetic in-memory geometry. */
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

#define CHECK(c) do{if(!(c)){fprintf(stderr,"cg-path-is-rect:%d: %s\n",__LINE__,#c);return 1;}}while(0)
static bool near(CGFloat a,CGFloat b){return fabs(a-b)<1e-9;}
static bool rectIs(CGRect a,CGRect b){
    return near(a.origin.x,b.origin.x)&&near(a.origin.y,b.origin.y)&&
        near(a.size.width,b.size.width)&&near(a.size.height,b.size.height);
}
static bool matches_rectangle(CGPathRef p,CGRect expected) {
    CGRect actual=CGRectZero;
    return CGPathIsRect(p,&actual)&&rectIs(actual,expected)&&CGPathIsRect(p,NULL);
}
static bool not_a_rectangle(CGPathRef p) {
    CGRect before=CGRectMake(123,456,78,99),actual=before;
    return !CGPathIsRect(p,&actual)&&CGRectEqualToRect(actual,before)&&!CGPathIsRect(p,NULL);
}
static CGMutablePathRef polygon(const CGPoint *pts,size_t n,bool close) {
    CGMutablePathRef path=CGPathCreateMutable();
    CGPathAddLines(path,NULL,pts,n);if(close)CGPathCloseSubpath(path);
    return path;
}

int main(void) {
    CGRect box=CGRectMake(2,3,5,7);
    CGPathRef rect=CGPathCreateWithRect(box,NULL);CHECK(rect&&matches_rectangle(rect,box));
    CHECK(CGPathEqualToPath(rect,rect));
    CGPathRef snapshot=CGPathCreateCopy(rect);CHECK(snapshot&&CGPathEqualToPath(snapshot,rect));
    CHECK(matches_rectangle(rect,box)&&CGPathEqualToPath(snapshot,rect));CGPathRelease(snapshot);

    /* Transform using exact affine coefficients; reflection, translation,
     * nonuniform scale and an axis-aligned right angle all remain rectangles. */
    CGAffineTransform affine=CGAffineTransformMake(2,0,0,-3,4,5);
    CGPathRef t=CGPathCreateCopyByTransformingPath(rect,&affine);
    CHECK(t&&matches_rectangle(t,CGRectMake(8,-25,10,21)));CGPathRelease(t);
    affine=CGAffineTransformMake(0,1,-1,0,0,0);
    t=CGPathCreateWithRect(box,&affine);CHECK(t&&matches_rectangle(t,CGRectMake(-10,2,7,5)));CGPathRelease(t);
    affine=CGAffineTransformMake(1,1,-1,1,0,0);
    t=CGPathCreateWithRect(box,&affine);CHECK(t&&not_a_rectangle(t));CGPathRelease(t);
    affine=CGAffineTransformMake(1,0,.25,1,0,0);
    t=CGPathCreateWithRect(box,&affine);CHECK(t&&not_a_rectangle(t));CGPathRelease(t);

    CGPathRef standardized=CGPathCreateWithRect(CGRectMake(7,10,-5,-7),NULL);
    CHECK(standardized&&matches_rectangle(standardized,box));CGPathRelease(standardized);
    const CGPoint reversed[]={{2,3},{2,10},{7,10},{7,3}};
    CGMutablePathRef p=polygon(reversed,4,true);CHECK(matches_rectangle(p,box));CGPathRelease(p);
    const CGPoint split[]={{4,3},{7,3},{7,6},{7,10},{2,10},{2,3},{4,3}};
    p=polygon(split,7,false);CHECK(matches_rectangle(p,box));CGPathRelease(p);
    p=polygon(reversed,4,false);CHECK(not_a_rectangle(p));CGPathRelease(p);
    const CGPoint bowtie[]={{2,3},{7,10},{7,3},{2,10}};
    p=polygon(bowtie,4,true);CHECK(not_a_rectangle(p));CGPathRelease(p);
    const CGPoint backtrack[]={{2,3},{7,3},{4,3},{7,3},{7,10},{2,10}};
    p=polygon(backtrack,6,true);CHECK(not_a_rectangle(p));CGPathRelease(p);

    CGPathRef rounded=CGPathCreateWithRoundedRect(box,1,1,NULL);
    CGPathRef ellipse=CGPathCreateWithEllipseInRect(box,NULL);
    CHECK(rounded&&ellipse&&not_a_rectangle(rounded)&&not_a_rectangle(ellipse));
    CGPathRelease(rounded);CGPathRelease(ellipse);
    p=CGPathCreateMutable();CHECK(not_a_rectangle(p));
    CGPathAddRect(p,NULL,box);CHECK(matches_rectangle(p,box));
    CGPathAddRect(p,NULL,CGRectMake(20,30,4,5));CHECK(not_a_rectangle(p));CGPathRelease(p);
    p=CGPathCreateMutable();CGPathAddRect(p,NULL,box);
    CGPathMoveToPoint(p,NULL,20,30);CHECK(not_a_rectangle(p));CGPathRelease(p);
    t=CGPathCreateWithRect(CGRectMake(2,3,0,7),NULL);CHECK(t&&not_a_rectangle(t));CGPathRelease(t);
    CHECK(matches_rectangle(rect,box));CGPathRelease(rect);
    puts("PASS cg-path-is-rect: rectangles, transforms, closed perimeters and rejection");
    return 0;
}
