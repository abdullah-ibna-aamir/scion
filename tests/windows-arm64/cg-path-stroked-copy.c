#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define W 48
#define H 48
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-path-stroked-copy:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static bool near(CGFloat a,CGFloat b){return a>b-1e-8&&a<b+1e-8;}
static bool bounds(CGPathRef p,CGFloat x,CGFloat y,CGFloat w,CGFloat h){
    CGRect r=CGPathGetPathBoundingBox(p);return near(r.origin.x,x)&&near(r.origin.y,y)&&near(r.size.width,w)&&near(r.size.height,h);
}
static bool hit(CGPathRef p,CGFloat x,CGFloat y){return CGPathContainsPoint(p,NULL,CGPointMake(x,y),false);}
static CGContextRef context(uint8_t*p){
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(rgb);
    if(c){CGContextSetShouldAntialias(c,false);CGContextSetRGBFillColor(c,1,1,1,1);CGContextSetRGBStrokeColor(c,1,1,1,1);CGContextSetLineWidth(c,4);}return c;
}
int main(void){
    CGMutablePathRef line=CGPathCreateMutable();CHECK(line);
    CGPathMoveToPoint(line,NULL,6,10);CGPathAddLineToPoint(line,NULL,24,10);
    CGPathRef original=CGPathCreateCopy(line);
    CGPathRef butt=CGPathCreateCopyByStrokingPath(line,NULL,4,kCGLineCapButt,kCGLineJoinMiter,10);
    CGPathRef square=CGPathCreateCopyByStrokingPath(line,NULL,4,kCGLineCapSquare,kCGLineJoinMiter,10);
    CGPathRef round=CGPathCreateCopyByStrokingPath(line,NULL,4,kCGLineCapRound,kCGLineJoinMiter,10);
    CHECK(butt&&square&&round&&CGPathEqualToPath(original,line));
    CHECK(bounds(butt,6,8,18,4)&&bounds(square,4,8,22,4)&&bounds(round,4,8,22,4));
    CHECK(hit(butt,10,10)&&!hit(butt,5,10)&&!hit(butt,10,7));
    CHECK(hit(square,4.5,8.5)&&!hit(round,4.5,8.5)&&hit(round,5,10));
    CGAffineTransform translate=CGAffineTransformMakeTranslation(8,4);
    CGPathRef moved=CGPathCreateCopyByStrokingPath(line,&translate,4,kCGLineCapButt,kCGLineJoinMiter,10);
    CHECK(moved&&bounds(moved,14,12,18,4)&&hit(moved,16,14)&&!hit(moved,10,10));
    CGPathRelease(moved);CGPathRelease(round);CGPathRelease(square);CGPathRelease(butt);CGPathRelease(original);
    CGPathAddLineToPoint(line,NULL,24,24);
    CGPathRef miter=CGPathCreateCopyByStrokingPath(line,NULL,4,kCGLineCapButt,kCGLineJoinMiter,10);
    CGPathRef bevel=CGPathCreateCopyByStrokingPath(line,NULL,4,kCGLineCapButt,kCGLineJoinBevel,10);
    CHECK(miter&&bevel&&hit(miter,25.5,8.5)&&!hit(bevel,25.5,8.5));
    uint8_t a[W*H*4]={0},b[W*H*4]={0};
    CGContextRef stroke=context(a),fill=context(b);CHECK(stroke&&fill);
    CGContextSetLineJoin(stroke,kCGLineJoinMiter);CGContextSetLineCap(stroke,kCGLineCapButt);
    CGContextAddPath(stroke,line);CGContextStrokePath(stroke);CGPathRelease(line);
    CGContextAddPath(fill,miter);CGContextFillPath(fill);CHECK(!memcmp(a,b,sizeof a));
    CGPathRelease(miter);CGPathRelease(bevel);
    CGPathRef rect=CGPathCreateWithRect(CGRectMake(12,12,16,16),NULL);
    CGPathRef ring=CGPathCreateCopyByStrokingPath(rect,NULL,4,kCGLineCapButt,kCGLineJoinMiter,10);
    CHECK(ring&&bounds(ring,10,10,20,20));
    CHECK(hit(ring,11,20)&&hit(ring,20,13)&&!hit(ring,20,20)&&!hit(ring,8,20));
    memset(a,0,sizeof a);memset(b,0,sizeof b);CGContextAddPath(stroke,rect);CGContextStrokePath(stroke);
    CGContextAddPath(fill,ring);CGContextFillPath(fill);CHECK(!memcmp(a,b,sizeof a));
    CGPathRelease(rect);CGPathRelease(ring);CGContextRelease(stroke);CGContextRelease(fill);
    puts("PASS cg-path-stroked-copy: cap bounds, joins, transformed contour, nonzero ring and fill/stroke parity");return 0;
}
