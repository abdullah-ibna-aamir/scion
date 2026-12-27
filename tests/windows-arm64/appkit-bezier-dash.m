/* Emacs-style dashed text underline via the ordinary AppKit path API. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#define W 40
#define H 20
#define CHECK(x) do{if(!(x)){fprintf(stderr,"appkit-bezier-dash:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static int ink(uint8_t *p,int x,int y){return p[4*((H-1-y)*W+x)+3]>200;}
static int blank(uint8_t *p,int x,int y){return p[4*((H-1-y)*W+x)+3]<20;}
int main(void){@autoreleasepool{
 uint8_t data[W*H*4]={0};
 CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);
 CGColorSpaceRelease(cs);CHECK(c);CGContextSetShouldAntialias(c,false);
 NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
 [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];
 [[NSColor whiteColor] setStroke];
 NSBezierPath *p=[NSBezierPath bezierPath];p.lineWidth=2;p.lineCapStyle=NSLineCapStyleButt;
 p.flatness=.25;[p moveToPoint:NSMakePoint(2,8)];[p lineToPoint:NSMakePoint(34,8)];
 CGFloat pat[]={4,4};[p setLineDash:pat count:2 phase:2];pat[0]=20;
 NSInteger count=-1;CGFloat phase=-1,buf[2]={0};[p getLineDash:NULL count:&count phase:&phase];
 CHECK(count==2&&phase==2);[p getLineDash:buf count:NULL phase:NULL];CHECK(buf[0]==4&&buf[1]==4);
 /* Per-path dash overrides ambient context state, then restores it. */
 CGContextSetLineWidth(c,2);CGFloat ambient[]={2,6};CGContextSetLineDash(c,0,ambient,2);
 [p stroke];CHECK(ink(data,2,8)&&blank(data,5,8)&&ink(data,9,8)&&blank(data,13,8));
 CGContextMoveToPoint(c,2,14);CGContextAddLineToPoint(c,34,14);CGContextStrokePath(c);
 CHECK(ink(data,3,14)&&blank(data,7,14)&&ink(data,11,14));
 NSBezierPath *copy=[p copy];CHECK(fabs(copy.flatness-.25)<.01);
 [p setLineDash:NULL count:0 phase:0];[p getLineDash:NULL count:&count phase:&phase];CHECK(count==0&&phase==0);
 memset(data,0,sizeof data);[p stroke];CHECK(ink(data,3,8)&&ink(data,7,8)&&ink(data,31,8));
 [copy getLineDash:buf count:&count phase:&phase];CHECK(count==2&&phase==2&&buf[0]==4&&buf[1]==4);
 memset(data,0,sizeof data);[copy stroke];CHECK(ink(data,2,8)&&blank(data,5,8)&&ink(data,9,8)&&blank(data,13,8));
 [copy release];[NSGraphicsContext restoreGraphicsState];CGContextRelease(c);
 puts("PASS appkit-bezier-dash: owned pattern, phase, stroke pixels, copy, reset, ambient-state restoration");return 0;
}}
