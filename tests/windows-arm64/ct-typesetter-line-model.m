/* Host runs the exact production range and repeating-tab helpers. Guest adds
 * detached CoreText API assertions over public line construction/measurement. */
#include <limits.h>
#include <math.h>
#include <stdio.h>
#include "../../src/appkit/coretext_typesetter_model.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#endif
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x); return 1; } } while (0)
static int near(double a,double b) { return fabs(a-b)<0.001; }

static int geometry(void) {
    int cases=0;
    for(long count=0;count<=9;count++)
    for(long start=-2;start<=11;start++)
    for(long requested=-2;requested<=11;requested++) {
        long got=-777;
        int expected=start>=0 && requested>=0 && start+requested<=count;
        int ok=mw_ct_typesetter_slice(count,start,requested,&got);
        CHECK(ok==expected);
        CHECK(got==(ok?(requested?requested:count-start):-777));
        cases++;
    }
    long l=-5;
    CHECK(!mw_ct_typesetter_slice(6,LONG_MAX,1,&l)&&l==-5);
    CHECK(!mw_ct_typesetter_slice(6,2,LONG_MAX,&l)&&l==-5);
    CHECK(!mw_ct_typesetter_slice(6,LONG_MIN,0,&l)&&l==-5);
    CHECK(!mw_ct_typesetter_slice(6,2,LONG_MIN,&l)&&l==-5);
    CHECK(mw_ct_typesetter_slice(LONG_MAX,LONG_MAX-3,0,&l)&&l==3);
    CHECK(mw_ct_typesetter_slice(LONG_MAX,LONG_MAX-3,3,&l)&&l==3);
    CHECK(!mw_ct_typesetter_slice(LONG_MAX,LONG_MAX-3,4,&l)&&l==3);
    cases+=7;
    const double intervals[]={10,28,40,62.5};
    const double fractions[]={0,.125,.25,.5,.75,.875};
    for(unsigned i=0;i<sizeof intervals/sizeof intervals[0];i++)
    for(int band=-4;band<=4;band++)
    for(unsigned f=0;f<sizeof fractions/sizeof fractions[0];f++) {
        double interval=intervals[i], p=(band+fractions[f])*interval;
        double got=mw_ct_repeating_tab_advance(p,interval);
        CHECK(near(got,(1-fractions[f])*interval));
        CHECK(near(p+got,(band+1)*interval));
        cases++;
    }
    printf("PASS %d exact typesetter helper cases\n",cases);
    return 0;
}
#ifdef __OBJC__
static CGFloat width(CTLineRef line) { return CTLineGetTypographicBounds(line,NULL,NULL,NULL); }
static int publicModel(void) {
    NSMutableParagraphStyle *style=[[NSMutableParagraphStyle alloc] init];
    style.defaultTabInterval=40;
    style.tabStops=@[];
    CTFontRef f=CTFontCreateWithName((CFStringRef)@"Menlo",14,NULL);
    CHECK(f!=NULL);
    NSDictionary *attrs=@{(id)kCTFontAttributeName:(id)f,NSParagraphStyleAttributeName:style};
    NSMutableAttributedString *source=[[NSMutableAttributedString alloc] initWithString:@"ABCD" attributes:attrs];
    CTTypesetterRef ts=CTTypesetterCreateWithAttributedString((CFAttributedStringRef)source);
    CHECK(ts!=NULL);
    [source replaceCharactersInRange:NSMakeRange(0,4) withString:@"z"];
    [source release];
    /* Zero-length ranges consume the remainder. Reject rather than silently
     * clamp negative or out-of-bounds inputs, including signed-limit values. */
    for(CFIndex start=0;start<=4;start++)
    for(CFIndex n=0;n<=4-start;n++) {
        CFIndex actual=n?n:4-start;
        CTLineRef a=CTTypesetterCreateLine(ts,CFRangeMake(start,n));
        CTLineRef b=CTTypesetterCreateLineWithOffset(ts,CFRangeMake(start,n),17);
        CHECK(a&&b);
        CFRange ra=CTLineGetStringRange(a),rb=CTLineGetStringRange(b);
        CHECK(ra.location==start&&ra.length==actual&&rb.location==start&&rb.length==actual);
        CHECK(CTLineGetGlyphCount(a)==actual&&CTLineGetGlyphCount(b)==actual&&near(width(a),width(b)));
        CFRelease(a);CFRelease(b);
    }
    const CFRange invalid[]={{-1,0},{0,-1},{5,0},{3,2},{4,1},{0,5},{LONG_MIN,0},{1,LONG_MAX},{LONG_MAX,1}};
    for(unsigned i=0;i<sizeof invalid/sizeof invalid[0];i++) {
        CHECK(CTTypesetterCreateLine(ts,invalid[i])==NULL);
        CHECK(CTTypesetterCreateLineWithOffset(ts,invalid[i],17)==NULL);
    }
    CFRelease(ts);
    NSAttributedString *tabs=[[[NSAttributedString alloc] initWithString:@"\tA\tB" attributes:attrs] autorelease];
    ts=CTTypesetterCreateWithAttributedString((CFAttributedStringRef)tabs);
    CHECK(ts!=NULL);
    const double offsets[]={0,7,20,39,40,65};
    const double first[]={40,33,20,1,40,15};
    for(unsigned i=0;i<sizeof offsets/sizeof offsets[0];i++) {
        CTLineRef line=CTTypesetterCreateLineWithOffset(ts,CFRangeMake(0,0),offsets[i]);
        CHECK(line!=NULL && CTLineGetStringRange(line).length==4 && CTLineGetGlyphCount(line)==4);
        CHECK(near(CTLineGetOffsetForStringIndex(line,0,NULL),0));
        CHECK(near(CTLineGetOffsetForStringIndex(line,1,NULL),first[i]));
        CHECK(near(CTLineGetOffsetForStringIndex(line,3,NULL),first[i]+40));
        CHECK(width(line)>first[i]+40 && width(line)<first[i]+80);
        CFRelease(line);
    }
    CFRelease(ts);
    NSAttributedString *single=[[[NSAttributedString alloc] initWithString:@"\tA" attributes:attrs] autorelease];
    ts=CTTypesetterCreateWithAttributedString((CFAttributedStringRef)single);
    CHECK(ts!=NULL);
    CTLineRef line=CTTypesetterCreateLine(ts,CFRangeMake(0,0));
    CHECK(line!=NULL);
    CGFloat w=width(line);
    CHECK(w>40&&w<80);
    CFRelease(line);
    CHECK(CTTypesetterSuggestLineBreak(ts,0,w+.1)==2);
    CHECK(CTTypesetterSuggestLineBreakWithOffset(ts,0,w+.1,15)==2);
    CHECK(CTTypesetterSuggestClusterBreakWithOffset(ts,0,w+.1,15)==2);
    CHECK(CTTypesetterSuggestLineBreakWithOffset(ts,0,w-.1,15)==1);
    CHECK(CTTypesetterSuggestClusterBreakWithOffset(ts,0,w-.1,15)==1);
    CFRelease(ts);CFRelease(f);[style release];
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(geometry()||publicModel())return 1; puts("CT TYPESETTER LINE MODEL OK"); }
#else
    if(geometry())return 1;
    puts("CT TYPESETTER LINE MODEL HOST OK");
#endif
    return 0;
}
