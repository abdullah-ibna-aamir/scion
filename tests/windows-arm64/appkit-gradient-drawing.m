/* Ordinary AppKit gradients in a detached RGBA bitmap: real pixel colors. */
#import <Cocoa/Cocoa.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#define W 12
#define H 12
#define CHECK(x) do{if(!(x)){fprintf(stderr,"appkit-gradient-drawing line %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int gray(const uint8_t *p,int x,int y){return p[4*((H-1-y)*W+x)];}
static int sample(const uint8_t *p,int x,int y,int v){
 p+=4*((H-1-y)*W+x);return abs(p[0]-v)<=2 && p[0]==p[1] && p[1]==p[2] && p[3]==255;
}
static void reset(uint8_t *p){for(int i=0;i<W*H;i++){p[4*i]=p[4*i+1]=p[4*i+2]=37;p[4*i+3]=255;}}
int main(void){@autoreleasepool {
 uint8_t data[W*H*4];reset(data);
 CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(data,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
 CGColorSpaceRelease(rgb);CHECK(c);CGContextSetShouldAntialias(c,false);
 NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
 CHECK(ctx);[NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];
 NSGradient *g=[[NSGradient alloc] initWithColors:@[[NSColor blackColor],[NSColor whiteColor]] atLocations:NULL colorSpace:[NSColorSpace sRGBColorSpace]];
 CHECK(g && g.numberOfColorStops==2 && g.colorSpace);
 NSGradient *copy=[g copy];CHECK(copy && copy.numberOfColorStops==2);[copy release];
 NSColor *s=nil;CGFloat l=-1;[g getColor:&s location:&l atIndex:1];
 CHECK(s && fabs(s.redComponent-1)<.01 && l==1);
 CHECK(fabs([g interpolatedColorAtLocation:.25].redComponent-.25)<.01);
 [g drawInRect:NSMakeRect(2,2,8,8) angle:45];
 CHECK(sample(data,3,4,64)&&sample(data,6,7,159)&&sample(data,1,4,37)&&sample(data,10,6,37));
 /* Actual geometric endpoints and one-sided extension. */
 reset(data);[g drawFromPoint:NSMakePoint(3,3) toPoint:NSMakePoint(7,3) options:NSGradientDrawsAfterEndingLocation];
 CHECK(sample(data,1,5,37)&&sample(data,3,5,32)&&sample(data,5,5,159)&&sample(data,9,5,255));
 reset(data);
 NSBezierPath *triangle=[NSBezierPath bezierPath];[triangle moveToPoint:NSMakePoint(1,1)];[triangle lineToPoint:NSMakePoint(10,1)];[triangle lineToPoint:NSMakePoint(1,10)];[triangle closePath];
 [g drawInBezierPath:triangle angle:0];
 CHECK(sample(data,2,2,43)&&sample(data,7,7,37));
 /* The Bezier clipping region must not survive the call. */
 CGContextSetRGBFillColor(c,1,1,1,1);CGContextFillRect(c,CGRectMake(10,10,1,1));CHECK(sample(data,10,10,255));
 reset(data);[g drawFromCenter:NSMakePoint(5.5,5.5) radius:1 toCenter:NSMakePoint(5.5,5.5) radius:4 options:NSGradientDrawsBeforeStartingLocation];
 CHECK(sample(data,5,5,0)&&sample(data,7,5,85)&&sample(data,10,5,37));
 reset(data);[g drawInRect:NSMakeRect(1,1,9,9) relativeCenterPosition:NSZeroPoint];
 CHECK(gray(data,5,5)<gray(data,8,5)&&gray(data,8,5)==gray(data,5,8)&&gray(data,8,8)>gray(data,8,5)&&sample(data,0,5,37));
 [NSGraphicsContext restoreGraphicsState];[g release];CGContextRelease(c);
 puts("PASS appkit-gradient-drawing: stops, diagonal/path clip, explicit axial and radial shading");return 0;
}}
