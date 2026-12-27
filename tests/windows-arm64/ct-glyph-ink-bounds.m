/* Host: exact production ink extent union. Guest: ordinary bundled
 * outlines measured independently from public paths and run positions. */
#include <stdio.h>
#include <float.h>
#include "../../src/appkit/coretext_ink_extent.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double a,double b){return fabs(a-b)<.0001;}
static int sameExtent(MWCTInkExtent e,double x,double y,double right,double top){
    return e.hasInk&&near(e.minX,x)&&near(e.minY,y)&&near(e.maxX,right)&&near(e.maxY,top);
}
static int geometry(void){
    MWCTInkExtent e={0};
    mw_ct_ink_add(&e,12,5,0,8); mw_ct_ink_add(&e,2,5,5,0); mw_ct_ink_add(&e,2,3,-1,5);
    mw_ct_ink_add(&e,INFINITY,0,3,4); mw_ct_ink_add(&e,NAN,0,1,1); mw_ct_ink_add(&e,DBL_MAX,0,DBL_MAX,1);
    CHECK(!e.hasInk);
    mw_ct_ink_add(&e,-4.5,3,7.5,2);CHECK(sameExtent(e,-4.5,3,3,5));
    mw_ct_ink_add(&e,1,-7,9.25,11);CHECK(sameExtent(e,-4.5,-7,10.25,5));
    mw_ct_ink_add(&e,-9,2,1,10);CHECK(sameExtent(e,-9,-7,10.25,12));
    mw_ct_ink_add(&e,1,1,1,1);CHECK(sameExtent(e,-9,-7,10.25,12));
    mw_ct_ink_add(&e,-9,2,1,10);CHECK(sameExtent(e,-9,-7,10.25,12));
    mw_ct_ink_add(&e,99,99,0,1);CHECK(sameExtent(e,-9,-7,10.25,12));
    const double rects[][4]={{2,3,5,7},{-4,-6,3,1},{9,1,2,4},{1,-8,1,11}};
    unsigned orders=0;
    for(unsigned a=0;a<4;a++)for(unsigned b=0;b<4;b++)if(b!=a)
    for(unsigned c=0;c<4;c++)if(c!=a&&c!=b)for(unsigned d=0;d<4;d++)if(d!=a&&d!=b&&d!=c){
        unsigned order[]={a,b,c,d};MWCTInkExtent v={0};
        for(unsigned k=0;k<4;k++){const double *r=rects[order[k]];mw_ct_ink_add(&v,r[0],r[1],r[2],r[3]);}
        CHECK(sameExtent(v,-4,-8,11,10));orders++;
    }
    printf("PASS %u ink union orders and 7 sequential/empty cases\n",orders);
    return 0;
}
#ifdef __OBJC__
static BOOL closeRect(CGRect a,CGRect b){
    if(CGRectIsNull(a)||CGRectIsNull(b))return CGRectIsNull(a)&&CGRectIsNull(b);
    return near(a.origin.x,b.origin.x)&&near(a.origin.y,b.origin.y)&&near(a.size.width,b.size.width)&&near(a.size.height,b.size.height);
}
static CGRect expected(CTFontRef font,CTRunRef run,const CFIndex *slots,unsigned count,CGAffineTransform tm,BOOL omitShift){
    const CGGlyph *glyphs=CTRunGetGlyphsPtr(run);const CGPoint *positions=CTRunGetPositionsPtr(run);
    CGRect result=CGRectNull;
    for(unsigned i=0;i<count;i++){
        CFIndex k=slots[i];
        CGPathRef raw=CTFontCreatePathForGlyph(font,glyphs[k],NULL);
        if(!raw)continue;
        CGPoint p=positions[k];
        CGAffineTransform m=CGAffineTransformTranslate(tm,p.x,omitShift?0:p.y);
        CGPathRef transformed=CGPathCreateCopyByTransformingPath(raw,&m);
        if(transformed&&!CGPathIsEmpty(transformed)){
            CGRect box=CGPathGetPathBoundingBox(transformed);
            if(!CGRectIsNull(box)&&box.size.width>0&&box.size.height>0)result=CGRectUnion(result,box);
        }
        if(transformed)CGPathRelease(transformed);CGPathRelease(raw);
    }
    return result;
}
static int glyphBounds(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef font=CTFontCreateWithName(CFSTR("Menlo"),24,NULL);CHECK(font);
    NSMutableAttributedString *s=[[[NSMutableAttributedString alloc] initWithString:@"A g\tB "
        attributes:@{(id)kCTFontAttributeName:(id)font}] autorelease];
    [s addAttribute:(id)kCTBaselineOffsetAttributeName value:@5 range:NSMakeRange(0,2)];
    [s addAttribute:(id)kCTBaselineOffsetAttributeName value:@(-4) range:NSMakeRange(2,4)];
    [s addAttribute:(id)kCTKernAttributeName value:@2 range:NSMakeRange(2,4)];
    CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)s);CHECK(line);
    CFArrayRef runs=CTLineGetGlyphRuns(line);CHECK(CFArrayGetCount(runs)==2);
    CTRunRef first=(CTRunRef)CFArrayGetValueAtIndex(runs,0),second=(CTRunRef)CFArrayGetValueAtIndex(runs,1);
    CHECK(CTRunGetGlyphCount(first)==2&&CTRunGetGlyphCount(second)==4);
    const CFIndex a[]={0},gb[]={0,2},b[]={2};
    CGAffineTransform identity=CGAffineTransformIdentity;
    CGRect firstExpected=expected(font,first,a,1,identity,NO),secondExpected=expected(font,second,gb,2,identity,NO);
    CHECK(!CGRectIsNull(firstExpected)&&!CGRectIsNull(secondExpected));
    CGRect whole=CGRectUnion(firstExpected,secondExpected);
    CHECK(closeRect(CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds),whole));
    CHECK(closeRect(CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds|kCTLineBoundsExcludeTypographicLeading),whole));
    CGRect noShift=CGRectUnion(expected(font,first,a,1,identity,YES),expected(font,second,gb,2,identity,YES));
    CHECK(closeRect(CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds|kCTLineBoundsExcludeTypographicShifts),noShift));
    CHECK(!closeRect(whole,noShift));
    CHECK(closeRect(CTLineGetImageBounds(line,NULL),whole));
    CHECK(!closeRect(CTLineGetBoundsWithOptions(line,0),whole)); /* actual paths, not typographic extents */
    CHECK(closeRect(CTRunGetImageBounds(second,NULL,CFRangeMake(0,0)),secondExpected));
    CGRect onlyB=expected(font,second,b,1,identity,NO);
    CHECK(closeRect(CTRunGetImageBounds(second,NULL,CFRangeMake(2,1)),onlyB));
    CHECK(closeRect(CTRunGetImageBounds(second,NULL,CFRangeMake(2,0)),onlyB));
    CHECK(CGRectIsNull(CTRunGetImageBounds(second,NULL,CFRangeMake(1,1)))); /* tab */
    CHECK(CGRectIsNull(CTRunGetImageBounds(first,NULL,CFRangeMake(1,1)))); /* space */
    CHECK(CGRectIsNull(CTRunGetImageBounds(second,NULL,CFRangeMake(4,0)))); /* empty suffix */
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    unsigned char pixels[8*8*4]={0};
    CGContextRef ctx=CGBitmapContextCreate(pixels,8,8,8,32,cs,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);CHECK(ctx);
    CGAffineTransform tm=CGAffineTransformMake(1.1,.2,-.15,.8,12.25,19.5);
    CGContextSetTextMatrix(ctx,tm);
    CGRect transformed=CGRectUnion(expected(font,first,a,1,tm,NO),expected(font,second,gb,2,tm,NO));
    CHECK(closeRect(CTLineGetImageBounds(line,ctx),transformed));
    CHECK(closeRect(CTRunGetImageBounds(second,ctx,CFRangeMake(2,1)),expected(font,second,b,1,tm,NO)));
    CGContextRelease(ctx);CFRelease(line);
    NSAttributedString *blank=[[[NSAttributedString alloc] initWithString:@"  \t" attributes:@{(id)kCTFontAttributeName:(id)font}] autorelease];
    line=CTLineCreateWithAttributedString((CFAttributedStringRef)blank);CHECK(line);
    CHECK(CGRectIsNull(CTLineGetImageBounds(line,NULL))&&CGRectIsNull(CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds)));
    CHECK(CTLineGetTypographicBounds(line,NULL,NULL,NULL)>0);
    CFRelease(line);CFRelease(font);
    CGFloat da=5,dd=5,dl=5;
    CHECK(CGRectIsNull(CTLineGetImageBounds(NULL,NULL))&&CTLineGetTypographicBounds(NULL,&da,&dd,&dl)==0&&da==0&&dd==0&&dl==0);
    return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool {if(geometry()||glyphBounds())return 1;puts("CT GLYPH INK BOUNDS OK");}
#else
    if(geometry())return 1;
    puts("CT GLYPH INK BOUNDS HOST OK");
#endif
    return 0;
}
