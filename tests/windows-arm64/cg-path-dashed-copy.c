#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define W 48
#define H 48
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-path-dashed-copy:%d: %s\n",__LINE__,#x);return 1;}}while(0)
static CGContextRef context(uint8_t*p){
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if(c){CGContextSetShouldAntialias(c,false);CGContextSetLineWidth(c,2);CGContextSetLineCap(c,kCGLineCapButt);CGContextSetRGBStrokeColor(c,1,1,1,1);}
    return c;
}
static bool pixel(const uint8_t*p,int x,int y){return p[4*((H-1-y)*W+x)+3]>200;}
static bool near(CGFloat a,CGFloat b){return a>b-1e-8&&a<b+1e-8;}
typedef struct{size_t moves,lines,other;CGPoint first,last;}Summary;
static void inspect(void*ctx,const CGPathElement*e){
    Summary*s=ctx;
    if(e->type==kCGPathElementMoveToPoint){if(!s->moves)s->first=e->points[0];s->moves++;s->last=e->points[0];}
    else if(e->type==kCGPathElementAddLineToPoint){s->lines++;s->last=e->points[0];}else s->other++;
}
int main(void){
    const CGFloat dash[]={4,4};uint8_t a[W*H*4]={0},b[W*H*4]={0};
    CGContextRef actual=context(a),copyDraw=context(b);CHECK(actual&&copyDraw);
    CGMutablePathRef line=CGPathCreateMutable();CHECK(line);
    CGPathMoveToPoint(line,NULL,2,8);CGPathAddLineToPoint(line,NULL,26,8);
    CGPathRef baseline=CGPathCreateCopy(line);
    CGPathRef dashed=CGPathCreateCopyByDashingPath(line,NULL,2,dash,2);CHECK(dashed);
    CHECK(CGPathEqualToPath(baseline,line));
    Summary s={0};CGPathApply(dashed,&s,inspect);
    CHECK(s.moves==4&&s.lines==4&&!s.other&&near(s.first.x,2)&&near(s.last.x,26)&&near(s.last.y,8));
    CGContextSetLineDash(actual,2,dash,2);CGContextAddPath(actual,line);CGContextStrokePath(actual);
    CGContextAddPath(copyDraw,dashed);CGContextStrokePath(copyDraw);
    CHECK(!memcmp(a,b,sizeof a)&&pixel(b,2,8)&&!pixel(b,5,8)&&pixel(b,9,8));
    CGAffineTransform translation=CGAffineTransformMakeTranslation(3,5);
    CGPathRef moved=CGPathCreateCopyByDashingPath(line,&translation,2,dash,2);CHECK(moved);
    CGRect before=CGPathGetPathBoundingBox(dashed),after=CGPathGetPathBoundingBox(moved);
    CHECK(near(after.origin.x,before.origin.x+3)&&near(after.origin.y,before.origin.y+5)&&near(after.size.width,before.size.width));
    CGPathRef solid=CGPathCreateCopyByDashingPath(line,&translation,0,NULL,0);
    CGPathRef movedOriginal=CGPathCreateCopyByTransformingPath(line,&translation);
    CHECK(solid&&movedOriginal&&CGPathEqualToPath(solid,movedOriginal));
    CGPathAddLineToPoint(line,NULL,35,16);CGPathRelease(line);CGPathRelease(baseline);
    memset(b,0,sizeof b);CGContextAddPath(copyDraw,dashed);CGContextStrokePath(copyDraw);
    CHECK(!memcmp(a,b,sizeof a));
    CGPathRelease(movedOriginal);CGPathRelease(solid);CGPathRelease(moved);CGPathRelease(dashed);
    memset(a,0,sizeof a);memset(b,0,sizeof b);
    CGMutablePathRef complex=CGPathCreateMutable();CHECK(complex);
    CGPathMoveToPoint(complex,NULL,4,16);CGPathAddLineToPoint(complex,NULL,7,16);CGPathAddLineToPoint(complex,NULL,7,28);
    CGPathMoveToPoint(complex,NULL,16,16);CGPathAddLineToPoint(complex,NULL,32,16);
    CGPathMoveToPoint(complex,NULL,20,25);CGPathAddLineToPoint(complex,NULL,34,25);
    CGPathAddLineToPoint(complex,NULL,34,38);CGPathAddLineToPoint(complex,NULL,20,38);CGPathCloseSubpath(complex);
    CGFloat odd[]={5,3,2};CGPathRef multi=CGPathCreateCopyByDashingPath(complex,NULL,1,odd,3);CHECK(multi);
    CGContextSetLineDash(actual,1,odd,3);CGContextAddPath(actual,complex);CGContextStrokePath(actual);
    CGContextAddPath(copyDraw,multi);CGContextStrokePath(copyDraw);CHECK(!memcmp(a,b,sizeof a));
    CGPathRelease(complex);CGPathRelease(multi);CGContextRelease(actual);CGContextRelease(copyDraw);
    puts("PASS cg-path-dashed-copy: independent dashed geometry, phase, translation, solid-copy and drawing parity");return 0;
}
