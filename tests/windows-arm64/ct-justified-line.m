#include <stdio.h>
#include "../../src/appkit/coretext_justification.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double x,double y){return fabs(x-y)<.0001;}
static int hostGeometry(void){
    unsigned cases=0;MWCTJustification j;
    for(unsigned n=1;n<=9;n++)for(int gap=1;gap<=13;gap+=2)for(int f=-1;f<=5;f++)for(int change=-3;change<=3;change++){
        double widths[9],total=0;for(unsigned k=0;k<n;k++){widths[k]=gap+k;total+=widths[k];}
        double base=100+total,factor=f*.25,delta=total*change/4.0*fmax(0,fmin(1,factor));
        CHECK(mw_ct_justification(base,factor,base+total*change/4.0,n,total,&j));
        double sum=0;for(unsigned k=0;k<n;k++){
            double result=mw_ct_justified_gap(j,widths[k]);CHECK(result>=0);
            CHECK(near(result,delta<0?widths[k]*(1+delta/total):widths[k]+delta/n));sum+=result;
        }CHECK(near(sum,total+delta)&&near(j.delta,delta));cases++;
    }
    CHECK(!mw_ct_justification(50,1,20,1,10,&j));CHECK(!mw_ct_justification(50,1,60,0,0,&j));
    CHECK(mw_ct_justification(50,0,60,0,0,&j)&&j.delta==0);
    CHECK(mw_ct_justification(50,1,50,0,0,&j)&&j.delta==0);
    CHECK(!mw_ct_justification(50,1,NAN,1,10,&j));CHECK(!mw_ct_justification(50,1,-1,1,10,&j));
    printf("PASS %u gap distributions and 6 no-op/invalid cases\n",cases);return 0;
}
#ifdef __OBJC__
static CTLineRef make(NSString *s,CTFontRef font){
    NSAttributedString *a=[[[NSAttributedString alloc]initWithString:s attributes:@{(id)kCTFontAttributeName:(id)font}]autorelease];
    return CTLineCreateWithAttributedString((CFAttributedStringRef)a);
}
static int lineModel(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef font=CTFontCreateWithName(CFSTR("Menlo"),20,NULL);CHECK(font);
    NSMutableAttributedString *s=[[[NSMutableAttributedString alloc]initWithString:@"A B C " attributes:@{(id)kCTFontAttributeName:(id)font}]autorelease];
    [s addAttribute:(id)kCTBaselineOffsetAttributeName value:@3 range:NSMakeRange(2,4)];
    CTLineRef original=CTLineCreateWithAttributedString((CFAttributedStringRef)s);CHECK(original);
    CFArrayRef runs=CTLineGetGlyphRuns(original);CHECK(CFArrayGetCount(runs)==2);
    CTRunRef a=(CTRunRef)CFArrayGetValueAtIndex(runs,0),b=(CTRunRef)CFArrayGetValueAtIndex(runs,1);
    CHECK(CTRunGetGlyphCount(a)==2&&CTRunGetGlyphCount(b)==4);
    double trailing=CTLineGetTrailingWhitespaceWidth(original),w=CTLineGetTypographicBounds(original,NULL,NULL,NULL);
    CHECK(trailing>0&&w>trailing);
    double gap1=CTRunGetAdvancesPtr(a)[1].width,gap2=CTRunGetAdvancesPtr(b)[1].width;
    double oldB=CTLineGetOffsetForStringIndex(original,2,NULL),oldC=CTLineGetOffsetForStringIndex(original,4,NULL);
    CGRect ink0=CTLineGetBoundsWithOptions(original,kCTLineBoundsUseGlyphPathBounds);CHECK(!CGRectIsNull(ink0));
    const double factors[]={0,.25,1,2};
    for(unsigned k=0;k<4;k++){
        double delta=32*fmin(1,factors[k]);CTLineRef copy=CTLineCreateJustifiedLine(original,factors[k],w-trailing+32);CHECK(copy);
        CHECK(near(CTLineGetTypographicBounds(copy,NULL,NULL,NULL),w+delta));
        CHECK(near(CTLineGetTrailingWhitespaceWidth(copy),trailing));
        CHECK(CTLineGetGlyphCount(copy)==CTLineGetGlyphCount(original));
        CFRange r=CTLineGetStringRange(copy);CHECK(r.location==0&&r.length==6);
        CHECK(near(CTLineGetOffsetForStringIndex(copy,2,NULL),oldB+delta/2));
        CHECK(near(CTLineGetOffsetForStringIndex(copy,4,NULL),oldC+delta));
        CFArrayRef rr=CTLineGetGlyphRuns(copy);CHECK(CFArrayGetCount(rr)==2);
        CTRunRef aa=(CTRunRef)CFArrayGetValueAtIndex(rr,0),bb=(CTRunRef)CFArrayGetValueAtIndex(rr,1);
        CHECK(near(CTRunGetAdvancesPtr(aa)[1].width,gap1+delta/2));
        CHECK(near(CTRunGetAdvancesPtr(bb)[1].width,gap2+delta/2));
        CHECK(near(CTRunGetAdvancesPtr(bb)[3].width,trailing));
        CHECK(near(CTRunGetPositionsPtr(bb)[0].y,CTRunGetPositionsPtr(b)[0].y));
        CHECK(CFEqual(CTRunGetAttributes(bb),CTRunGetAttributes(b)));
        CHECK(CTRunGetStringIndicesPtr(bb)[2]==4&&CTRunGetGlyphsPtr(bb)[2]==CTRunGetGlyphsPtr(b)[2]);
        CHECK(CTLineGetStringIndexForPosition(copy,CGPointMake(oldC+delta,0))==4);
        CGRect ink=CTLineGetBoundsWithOptions(copy,kCTLineBoundsUseGlyphPathBounds);
        CHECK(near(CGRectGetMaxX(ink),CGRectGetMaxX(ink0)+delta));CFRelease(copy);
    }
    CTLineRef squeezed=CTLineCreateJustifiedLine(original,1,w-trailing-(gap1+gap2)*.4);CHECK(squeezed);
    CHECK(near(CTLineGetOffsetForStringIndex(squeezed,2,NULL),oldB-gap1*.4));
    CHECK(near(CTLineGetOffsetForStringIndex(squeezed,4,NULL),oldC-(gap1+gap2)*.4));
    CHECK(near(CTLineGetTypographicBounds(squeezed,NULL,NULL,NULL),w-(gap1+gap2)*.4));CFRelease(squeezed);
    CHECK(near(CTLineGetOffsetForStringIndex(original,4,NULL),oldC)&&near(CTLineGetTypographicBounds(original,NULL,NULL,NULL),w));
    CHECK(!CTLineCreateJustifiedLine(original,1,0));CFRelease(original);
    CTLineRef word=make(@"single",font);CHECK(!CTLineCreateJustifiedLine(word,1,200));CFRelease(word);
    CTLineRef tab=make(@"A\tB C",font);CHECK(!CTLineCreateJustifiedLine(tab,1,500));CFRelease(tab);
    CFRelease(font);return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(hostGeometry()||lineModel())return 1;puts("CT JUSTIFIED LINE OK");}
#else
    if(hostGeometry())return 1;
    puts("CT JUSTIFIED LINE HOST OK");
#endif
    return 0;
}
