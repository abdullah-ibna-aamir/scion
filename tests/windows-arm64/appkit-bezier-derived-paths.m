/* Ordinary derived paths for vector drawing: flatness-controlled
 * polylines and reversed directed subpaths. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#define W 22
#define H 16
#define CHECK(x) do{if(!(x)){fprintf(stderr,"appkit-bezier-derived-paths:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static BOOL nearPoint(NSPoint p,double x,double y){return fabs(p.x-x)<1e-8&&fabs(p.y-y)<1e-8;}
static BOOL filled(const uint8_t*p,int x,int y){return p[4*((H-1-y)*W+x)+3]>200;}
static BOOL blank(const uint8_t*p,int x,int y){return p[4*((H-1-y)*W+x)+3]<20;}
int main(void){@autoreleasepool{
 NSBezierPath *p=[NSBezierPath bezierPath];p.flatness=.1;p.lineWidth=3;p.windingRule=NSWindingRuleEvenOdd;
 [p moveToPoint:NSMakePoint(2,3)];[p curveToPoint:NSMakePoint(10,3) controlPoint1:NSMakePoint(2,9) controlPoint2:NSMakePoint(10,9)];
 [p lineToPoint:NSMakePoint(12,3)];
 NSBezierPath *fine=p.bezierPathByFlatteningPath;CHECK(fine&&fine.elementCount>3&&p.elementCount==3);
 CHECK(fine.lineWidth==3&&fabs(fine.flatness-.1)<.001&&fine.windingRule==NSWindingRuleEvenOdd);
 NSPoint points[3];
 CHECK([fine elementAtIndex:0 associatedPoints:points]==NSMoveToBezierPathElement&&nearPoint(points[0],2,3));
 for(NSInteger i=1;i<fine.elementCount;i++)CHECK([fine elementAtIndex:i]==NSLineToBezierPathElement);
 CHECK(nearPoint(fine.currentPoint,12,3));
 p.flatness=2;NSBezierPath *coarse=p.bezierPathByFlatteningPath;
 CHECK(coarse.elementCount>=3&&coarse.elementCount<=fine.elementCount);
 NSBezierPath *rev=p.bezierPathByReversingPath;
 CHECK(rev.elementCount==3&&[rev elementAtIndex:0 associatedPoints:points]==NSMoveToBezierPathElement&&nearPoint(points[0],12,3));
 CHECK([rev elementAtIndex:1 associatedPoints:points]==NSLineToBezierPathElement&&nearPoint(points[0],10,3));
 CHECK([rev elementAtIndex:2 associatedPoints:points]==NSCurveToBezierPathElement&&nearPoint(points[0],10,9)&&nearPoint(points[1],2,9)&&nearPoint(points[2],2,3));
 CHECK(CGPathEqualToPath(rev.bezierPathByReversingPath.CGPath,p.CGPath));
 uint8_t data[W*H*4]={0};CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CGColorSpaceRelease(rgb);CHECK(c);CGContextSetShouldAntialias(c,false);
 NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
 [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];[[NSColor whiteColor] setFill];
 /* Reverse the inner outline to form a nonzero-winding hole. Reversing
  * the entire compound path leaves the hole and footprint unchanged. */
 NSBezierPath *outer=[NSBezierPath bezierPathWithRect:NSMakeRect(2,2,12,12)];
 NSBezierPath *inner=[NSBezierPath bezierPathWithRect:NSMakeRect(6,6,4,4)];
 [outer appendBezierPath:inner.bezierPathByReversingPath];outer.windingRule=NSWindingRuleNonZero;
 [outer fill];CHECK(filled(data,3,3)&&blank(data,7,7)&&blank(data,15,3));
 memset(data,0,sizeof data);[outer.bezierPathByReversingPath fill];
 CHECK(filled(data,3,3)&&blank(data,7,7)&&blank(data,15,3));
 NSBezierPath *oval=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(14,3,7,8)];
 oval.flatness=.1;NSBezierPath *flatOval=oval.bezierPathByFlatteningPath;
 CHECK(flatOval.elementCount>5&&[flatOval elementAtIndex:flatOval.elementCount-1]==NSClosePathBezierPathElement);
 memset(data,0,sizeof data);[flatOval fill];
 CHECK(filled(data,17,7)&&blank(data,14,3)&&blank(data,13,7));
 [NSGraphicsContext restoreGraphicsState];CGContextRelease(c);
 puts("PASS appkit-bezier-derived-paths: flatness, endpoints, reverse controls/subpaths, winding-hole pixels");return 0;
}}
