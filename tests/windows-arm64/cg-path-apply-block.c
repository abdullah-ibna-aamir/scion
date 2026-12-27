/* Public CGPath block enumeration; synthetic paths, no windows or host. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <math.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"cg-path-apply-block:%d: %s\n",__LINE__,#c);return 1;}}while(0)
typedef struct { CGPathElementType type; CGPoint p[3]; } Recorded;
typedef struct { Recorded el[10]; size_t n; bool invalid; } Capture;
static size_t points(CGPathElementType type) {
    switch(type) {
        case kCGPathElementMoveToPoint: case kCGPathElementAddLineToPoint:return 1;
        case kCGPathElementAddQuadCurveToPoint:return 2;
        case kCGPathElementAddCurveToPoint:return 3;
        case kCGPathElementCloseSubpath:return 0;
    }
    return 99;
}
static void record(void *ptr,const CGPathElement *element) {
    Capture *c=ptr; size_t np=points(element->type);
    if(c->n>=10||np>3){c->invalid=true;return;}
    Recorded *r=&c->el[c->n++];r->type=element->type;
    for(size_t j=0;j<np;j++)r->p[j]=element->points[j];
}
static bool eq(CGPoint a,CGPoint b) { return fabs(a.x-b.x)<1e-9&&fabs(a.y-b.y)<1e-9; }
static bool matches(const Capture *a,const Recorded *expected,size_t n) {
    if(a->invalid||a->n!=n)return false;
    for(size_t j=0;j<n;j++) {
        if(a->el[j].type!=expected[j].type)return false;
        for(size_t k=0;k<points(expected[j].type);k++)
            if(!eq(a->el[j].p[k],expected[j].p[k]))return false;
    }
    return true;
}
int main(void) {
    CGMutablePathRef p=CGPathCreateMutable();CHECK(p);
    CGPathMoveToPoint(p,NULL,1,2);CGPathAddLineToPoint(p,NULL,3,4);
    CGPathAddQuadCurveToPoint(p,NULL,5,6,7,8);
    CGPathAddCurveToPoint(p,NULL,9,10,11,12,13,14);CGPathCloseSubpath(p);
    CGPathMoveToPoint(p,NULL,-1,-2);CGPathAddLineToPoint(p,NULL,8,-4);
    CGPathRef before=CGPathCreateCopy(p);CHECK(before);
    const Recorded expected[]={
        {kCGPathElementMoveToPoint,{{1,2}}},
        {kCGPathElementAddLineToPoint,{{3,4}}},
        {kCGPathElementAddQuadCurveToPoint,{{5,6},{7,8}}},
        {kCGPathElementAddCurveToPoint,{{9,10},{11,12},{13,14}}},
        {kCGPathElementCloseSubpath,{{0,0}}},
        {kCGPathElementMoveToPoint,{{-1,-2}}},
        {kCGPathElementAddLineToPoint,{{8,-4}}}
    };
    Capture block={0},function={0};Capture *dest=&block;
    __block unsigned calls=0;
    CGPathApplyWithBlock(p,^(const CGPathElement *e){++calls;record(dest,e);});
    CHECK(calls==7&&matches(&block,expected,7));
    CGPathApply(p,&function,record);
    CHECK(matches(&function,expected,7)&&CGPathEqualToPath(p,before)&&eq(CGPathGetCurrentPoint(p),CGPointMake(8,-4)));
    CGAffineTransform t=CGAffineTransformMake(2,0,0,-1,10,4);
    CGPathRef transformed=CGPathCreateCopyByTransformingPath(p,&t);CHECK(transformed);
    const Recorded scaled[]={
        {kCGPathElementMoveToPoint,{{12,2}}},
        {kCGPathElementAddLineToPoint,{{16,0}}},
        {kCGPathElementAddQuadCurveToPoint,{{20,-2},{24,-4}}},
        {kCGPathElementAddCurveToPoint,{{28,-6},{32,-8},{36,-10}}},
        {kCGPathElementCloseSubpath,{{0,0}}},
        {kCGPathElementMoveToPoint,{{8,6}}},
        {kCGPathElementAddLineToPoint,{{26,8}}}
    };
    block=(Capture){0};calls=0;
    CGPathApplyWithBlock(transformed,^(const CGPathElement *e){++calls;record(dest,e);});
    CHECK(calls==7&&matches(&block,scaled,7));
    CHECK(CGPathEqualToPath(p,before));
    CGMutablePathRef empty=CGPathCreateMutable();CHECK(empty);calls=0;
    CGPathApplyWithBlock(empty,^(const CGPathElement *e){(void)e;++calls;});
    CHECK(calls==0);
    CGPathRelease(empty);CGPathRelease(transformed);CGPathRelease(before);CGPathRelease(p);
    puts("PASS cg-path-apply-block: ordered elements, captured state, transforms and empty traversal");
    return 0;
}
