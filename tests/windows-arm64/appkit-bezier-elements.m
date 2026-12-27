/* A detached editable vector shape uses the native AppKit path element API.
 * First verify model bounds/control points, then fill and inspect pixels. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#define W 16
#define H 16
#define CHECK(x) do{if(!(x)){fprintf(stderr,"appkit-bezier-elements:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static BOOL nearPoint(NSPoint p,double x,double y){return fabs(p.x-x)<1e-8&&fabs(p.y-y)<1e-8;}
static BOOL filled(uint8_t *p,int x,int y){return p[4*((H-1-y)*W+x)+3]>200;}
static BOOL empty(uint8_t *p,int x,int y){return p[4*((H-1-y)*W+x)+3]<20;}
int main(void){@autoreleasepool{
 uint8_t data[W*H*4]={0};CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);
 CGColorSpaceRelease(cs);CHECK(c);CGContextSetShouldAntialias(c,false);
 NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
 [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];[[NSColor redColor] setFill];
 NSBezierPath *p=[NSBezierPath bezierPath];
 [p moveToPoint:NSMakePoint(2,2)];[p lineToPoint:NSMakePoint(10,2)];
 [p curveToPoint:NSMakePoint(2,2) controlPoint1:NSMakePoint(10,10) controlPoint2:NSMakePoint(2,10)];
 [p closePath];CHECK(p.elementCount==4);
 NSPoint points[3]={0};
 CHECK([p elementAtIndex:0 associatedPoints:points]==NSMoveToBezierPathElement&&nearPoint(points[0],2,2));
 CHECK([p elementAtIndex:1]==NSLineToBezierPathElement);
 CHECK([p elementAtIndex:2 associatedPoints:points]==NSCurveToBezierPathElement&&nearPoint(points[0],10,10)&&nearPoint(points[1],2,10)&&nearPoint(points[2],2,2));
 CHECK([p elementAtIndex:3 associatedPoints:points]==NSClosePathBezierPathElement&&nearPoint(points[0],2,2));
 CHECK(fabs(p.bounds.size.height-6)<1e-8&&fabs(p.controlPointBounds.size.height-8)<1e-8);
 NSBezierPath *old=[p copy];[p fill];CHECK(filled(data,6,6)&&empty(data,6,9));
 NSPoint moved[]={NSMakePoint(10,14),NSMakePoint(2,14),NSMakePoint(2,2)};
 [p setAssociatedPoints:moved atIndex:2];CHECK(p.elementCount==4);
 CHECK(fabs(p.bounds.size.height-9)<1e-8&&fabs(p.controlPointBounds.size.height-12)<1e-8);
 CHECK([p elementAtIndex:2 associatedPoints:points]==NSCurveToBezierPathElement&&nearPoint(points[0],10,14)&&nearPoint(points[1],2,14));
 CHECK(fabs(old.bounds.size.height-6)<1e-8);
 memset(data,0,sizeof data);[p fill];CHECK(filled(data,6,6)&&filled(data,6,9)&&empty(data,6,12));
 memset(data,0,sizeof data);[old fill];CHECK(filled(data,6,6)&&empty(data,6,9));
 /* Editing an initial move updates the closed subpath's current point;
  * editing a later open subpath updates its endpoint, not its predecessor. */
 NSPoint start=NSMakePoint(3,2);[p setAssociatedPoints:&start atIndex:0];
 CHECK(nearPoint(p.currentPoint,3,2)&&[p elementAtIndex:3 associatedPoints:points]==NSClosePathBezierPathElement&&nearPoint(points[0],3,2));
 [p moveToPoint:NSMakePoint(1,13)];[p lineToPoint:NSMakePoint(7,13)];
 NSPoint end=NSMakePoint(8,15);[p setAssociatedPoints:&end atIndex:5];
 CHECK(nearPoint(p.currentPoint,8,15)&&nearPoint(CGPathGetCurrentPoint(p.CGPath),8,15));
 [p removeAllPoints];CHECK(p.elementCount==0&&p.isEmpty);
 [old release];[NSGraphicsContext restoreGraphicsState];CGContextRelease(c);
 puts("PASS appkit-bezier-elements: command introspection, editable controls, tight/control bounds, independent path pixel fill and closure");return 0;
}}
