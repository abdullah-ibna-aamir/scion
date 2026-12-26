/* Ordinary NSBezierPath geometry model via public CGPathApply.
 * No graphics context, drawing, window, input, host data or target app. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>
// Existing guest Foundation implements these public methods but its
// current SDK does not yet declare the NSAffineTransform class.
@interface NSAffineTransform : NSObject
+ (instancetype)transform;
- (void)translateXBy:(CGFloat)x yBy:(CGFloat)y;
- (void)scaleXBy:(CGFloat)x yBy:(CGFloat)y;
@end
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"BEZIER MODEL FAIL %d: %s\n",__LINE__,#__VA_ARGS__); return 1; } } while(0)
typedef struct { NSUInteger count; BOOL overflow; CGPathElementType type[12]; CGPoint pt[12][3]; } PathTrace;
static void capture(void *ctx,const CGPathElement *e) {
    PathTrace *v=ctx;
    if (v->count>=12) { v->overflow=YES; return; }
    NSUInteger i=v->count++; v->type[i]=e->type;
    NSUInteger n=e->type==kCGPathElementAddCurveToPoint?3:e->type==kCGPathElementAddQuadCurveToPoint?2:e->type==kCGPathElementCloseSubpath?0:1;
    for (NSUInteger j=0;j<n;++j) v->pt[i][j]=e->points[j];
}
static PathTrace trace(NSBezierPath *p) { PathTrace v={0}; CGPathApply(p.CGPath,&v,capture); return v; }
static BOOL at(CGPoint p,CGFloat x,CGFloat y) { return fabs(p.x-x)<1e-8 && fabs(p.y-y)<1e-8; }
int main(void) { @autoreleasepool {
    NSBezierPath *p=[NSBezierPath bezierPath];
    NSPoint a[]={NSMakePoint(2,3),NSMakePoint(5,7)}, b[]={NSMakePoint(8,9),NSMakePoint(11,13)};
    [p appendBezierPathWithPoints:a count:2]; PathTrace v=trace(p);
    CHECK(!v.overflow && v.count==2 && v.type[0]==kCGPathElementMoveToPoint && v.type[1]==kCGPathElementAddLineToPoint && at(v.pt[0][0],2,3) && at(v.pt[1][0],5,7));
    [p appendBezierPathWithPoints:b count:2]; v=trace(p);
    CHECK(!v.overflow && v.count==4 && v.type[2]==kCGPathElementAddLineToPoint && v.type[3]==kCGPathElementAddLineToPoint && at(v.pt[2][0],8,9) && at(p.currentPoint,11,13));
    [p closePath]; v=trace(p); CHECK(v.count==5 && v.type[4]==kCGPathElementCloseSubpath);
    // Consistent Scion model: a closed path has no open subpath to connect to.
    [p appendBezierPathWithPoints:a count:2]; v=trace(p);
    CHECK(!v.overflow && v.count==7 && v.type[5]==kCGPathElementMoveToPoint && v.type[6]==kCGPathElementAddLineToPoint && at(p.currentPoint,5,7));
    [p appendBezierPathWithPoints:a count:0]; CHECK(p.elementCount==7);
    puts("BEZIER APPEND OK: empty/open/closed subpath line sequence, zero-count no-op");
    NSBezierPath *q=[NSBezierPath bezierPath];
    [q moveToPoint:NSMakePoint(1,2)]; [q lineToPoint:NSMakePoint(3,4)];
    [q curveToPoint:NSMakePoint(9,10) controlPoint1:NSMakePoint(5,6) controlPoint2:NSMakePoint(7,8)];
    [q closePath]; q.lineWidth=2.5; q.windingRule=NSWindingRuleEvenOdd;
    NSBezierPath *copy=[[q copy] autorelease];
    NSAffineTransform *translation=[NSAffineTransform transform]; [translation translateXBy:10 yBy:-4];
    [q transformUsingAffineTransform:translation]; v=trace(q);
    CHECK(!v.overflow && v.count==4 && v.type[0]==kCGPathElementMoveToPoint && v.type[1]==kCGPathElementAddLineToPoint && v.type[2]==kCGPathElementAddCurveToPoint && v.type[3]==kCGPathElementCloseSubpath);
    CHECK(at(v.pt[0][0],11,-2) && at(v.pt[1][0],13,0) && at(v.pt[2][0],15,2) && at(v.pt[2][1],17,4) && at(v.pt[2][2],19,6));
    CHECK(q.lineWidth==2.5 && q.windingRule==NSWindingRuleEvenOdd && q.elementCount==4);
    PathTrace old=trace(copy); CHECK(!old.overflow && old.count==4 && at(old.pt[0][0],1,2) && at(old.pt[2][2],9,10));
    NSAffineTransform *scaling=[NSAffineTransform transform]; [scaling scaleXBy:2 yBy:3];
    [q transformUsingAffineTransform:scaling]; v=trace(q);
    CHECK(!v.overflow && v.count==4 && at(v.pt[0][0],22,-6) && at(v.pt[2][0],30,6) && at(v.pt[2][1],34,12) && at(v.pt[2][2],38,18));
    puts("BEZIER TRANSFORM OK: all move/line/cubic control points, close commands, independent copy and path attributes");
    puts("BEZIER PATH MODEL OK");
} return 0; }
