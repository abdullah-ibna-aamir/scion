/* Host executes the exact production typographic geometry helper.
 * Guest uses only public line/run measurement on a synthetic attributed string. */
#include <stdio.h>
#include <math.h>
#include "../../src/appkit/coretext_line_extent.h"
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#include <CoreText/CoreText.h>
#endif

#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while(0)
static int near(double a,double b) { return fabs(a-b)<1e-6; }
typedef struct { double a,d,shift; } Run;
typedef struct {
    Run runs[2]; unsigned n;
    double width,leading;
    MWCTVerticalExtent raw, shifted;
} Sample;
static int geometry(void) {
    const Sample samples[]={
        {{{8,2,0}},1,20,3,{8,2},{8,2}},
        {{{8,2,4}},1,20,2,{8,2},{12,0}},
        {{{8,2,-3}},1,25,.5,{8,2},{5,5}},
        {{{8,2,4},{10,3,-3}},2,40,1.5,{10,3},{12,6}},
        {{{8,2,-12},{4,1,6}},2,32,0,{8,2},{10,14}},
        {{{0,0,0}},0,0,1,{9,3},{9,3}},
        {{{7.25,2.5,1.75},{5.5,4,-2.25}},2,12.25,.75,{7.25,4},{9,6.25}},
    };
    unsigned checks=0;
    for(unsigned i=0;i<sizeof samples/sizeof samples[0];i++)
    for(int ignoreShift=0;ignoreShift<2;ignoreShift++)
    for(int ignoreLead=0;ignoreLead<2;ignoreLead++) {
        const Sample *s=&samples[i];
        MWCTVerticalExtent expected=ignoreShift?s->raw:s->shifted;
        MWCTVerticalExtent e={0,0};
        if(!s->n)e=s->raw; /* pre-existing empty-line fallback metrics */
        for(unsigned k=0;k<s->n;k++) {
            Run r=s->runs[k];
            e=mw_ct_extent_add(e,r.a,r.d,ignoreShift?0:r.shift);
        }
        MWCTTypographicRect got=mw_ct_typographic_rect(e,s->width,s->leading,ignoreLead);
        CHECK(near(e.ascent,expected.ascent)&&near(e.descent,expected.descent));
        CHECK(near(got.x,0)&&near(got.y,-expected.descent)&&near(got.w,s->width)&&
              near(got.h,expected.ascent+expected.descent+(ignoreLead?0:s->leading)));
        checks++;
    }
    printf("PASS %u typographic vertical geometry cases\n",checks);
    return 0;
}
#ifdef __OBJC__
static int lineMeasurement(void) {
    CTFontRef font=CTFontCreateWithName((CFStringRef)@"Helvetica",14,NULL);
    CHECK(font!=NULL);
    NSMutableAttributedString *str=[[NSMutableAttributedString alloc] initWithString:@"AB"
        attributes:@{(id)kCTFontAttributeName:(id)font}];
    [str addAttribute:(id)kCTBaselineOffsetAttributeName value:@8 range:NSMakeRange(0,1)];
    [str addAttribute:(id)kCTBaselineOffsetAttributeName value:@(-5) range:NSMakeRange(1,1)];
    CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)str);
    CHECK(line!=NULL);
    NSArray *runs=(NSArray *)CTLineGetGlyphRuns(line);
    CHECK([runs count]==2);
    CGFloat rawA=0,rawD=0;
    for(id obj in runs) {
        CGFloat a=0,d=0;
        CTRunGetTypographicBounds((CTRunRef)obj,CFRangeMake(0,0),&a,&d,NULL);
        rawA=fmax(rawA,a); rawD=fmax(rawD,d);
    }
    CGFloat a=0,d=0,lead=0;
    double width=CTLineGetTypographicBounds(line,&a,&d,&lead);
    CHECK(width>0 && a>rawA && d>rawD);
    CGRect normal=CTLineGetBoundsWithOptions(line,0);
    CGRect raw=CTLineGetBoundsWithOptions(line,kCTLineBoundsExcludeTypographicShifts);
    CGRect noLead=CTLineGetBoundsWithOptions(line,kCTLineBoundsExcludeTypographicLeading);
    CGRect both=CTLineGetBoundsWithOptions(line,kCTLineBoundsExcludeTypographicShifts|kCTLineBoundsExcludeTypographicLeading);
    CHECK(near(normal.origin.x,0)&&near(normal.origin.y,-d)&&near(normal.size.width,width)&&near(normal.size.height,a+d+lead));
    CHECK(near(raw.origin.y,-rawD)&&near(raw.size.width,width)&&near(raw.size.height,rawA+rawD+lead));
    CHECK(near(noLead.origin.y,-d)&&near(noLead.size.width,width)&&near(noLead.size.height,a+d));
    CHECK(near(both.origin.y,-rawD)&&near(both.size.width,width)&&near(both.size.height,rawA+rawD));
    CHECK(raw.size.height<normal.size.height);

    NSAttributedString *empty=[[[NSAttributedString alloc] initWithString:@""] autorelease];
    CTLineRef emptyLine=CTLineCreateWithAttributedString((CFAttributedStringRef)empty);
    CHECK(emptyLine!=NULL);
    CGRect emptyNormal=CTLineGetBoundsWithOptions(emptyLine,0);
    CGRect emptyRaw=CTLineGetBoundsWithOptions(emptyLine,kCTLineBoundsExcludeTypographicShifts);
    CHECK(CGRectEqualToRect(emptyNormal,emptyRaw));
    CHECK(CGRectIsNull(CTLineGetBoundsWithOptions(NULL,0)));
    CFRelease(emptyLine); CFRelease(line); [str release]; CFRelease(font);
    puts("PASS line baseline offsets, combined typographic options, empty line and NULL line");
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(geometry()||lineMeasurement())return 1; puts("CT LINE TYPOGRAPHIC BOUNDS OK"); }
#else
    if(geometry())return 1;
    puts("CT LINE TYPOGRAPHIC BOUNDS HOST OK");
#endif
    return 0;
}
