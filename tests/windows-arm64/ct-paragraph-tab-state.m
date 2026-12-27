/* Host exact tab model geometry, guest detached public tab/style/line API. */
#include <math.h>
#include <stdio.h>
#include "../../src/appkit/coretext_tab_model.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double a,double b){return fabs(a-b)<.001;}
static int geometry(void) {
    unsigned cases=0;
    const double stops[]={95,30,70,70,NAN,-5,INFINITY};
    for(int pen=-10;pen<=130;pen+=5) {
        double best=INFINITY;
        for(unsigned i=0;i<sizeof stops/sizeof stops[0];i++) best=mw_ct_tab_candidate(pen,best,stops[i]);
        double wanted=pen<-5?-5:pen<30?30:pen<70?70:pen<95?95:INFINITY;
        CHECK(best==wanted);
        for(int left=0;left<=1;left++) {
            double expected=left&&isfinite(wanted)?wanted-pen:(floor(pen/20.0)+1)*20-pen;
            CHECK(near(mw_ct_tab_advance_for_stop(pen,best,left,20),expected));
            ++cases;
        }
    }
    CHECK(near(mw_ct_tab_advance_for_stop(10,8,true,20),10));
    CHECK(near(mw_ct_tab_advance_for_stop(40,40,true,20),20));
    printf("PASS %u tab geometry cases and 2 fallback cases\n",cases);
    return 0;
}
#ifdef __OBJC__
static int model(void) {
    NSMutableDictionary *options=[NSMutableDictionary dictionaryWithObject:@"sample" forKey:@"test"];
    CTTextTabRef right=CTTextTabCreate(kCTTextAlignmentRight,88.5,(CFDictionaryRef)options);
    CHECK(right!=NULL && CTTextTabGetAlignment(right)==kCTTextAlignmentRight && near(CTTextTabGetLocation(right),88.5));
    [options setObject:@"changed" forKey:@"test"];
    CHECK([[(NSDictionary *)CTTextTabGetOptions(right) objectForKey:@"test"] isEqual:@"sample"]);
    CFRelease(right);
    CTTextTabRef omitted=CTTextTabCreate(kCTTextAlignmentLeft,30,NULL);
    CTTextTabRef empty=CTTextTabCreate(kCTTextAlignmentLeft,30,(CFDictionaryRef)@{});
    CHECK(omitted && empty && CTTextTabGetOptions(omitted)==NULL);
    CFDictionaryRef explicitEmpty=CTTextTabGetOptions(empty);
    CHECK(explicitEmpty && CFDictionaryGetCount(explicitEmpty)==0);
    CHECK([[(NSTextTab *)omitted options] count]==0); /* AppKit convenience unchanged */
    CFRelease(omitted);CFRelease(empty);

    CTParagraphStyleRef defaults=CTParagraphStyleCreate(NULL,0);
    CHECK(defaults!=NULL);
    CFArrayRef tabs=NULL; CTTextAlignment alignment=kCTTextAlignmentLeft;
    CHECK(CTParagraphStyleGetValueForSpecifier(defaults,kCTParagraphStyleSpecifierTabStops,sizeof tabs,&tabs));
    CHECK(CFArrayGetCount(tabs)==12);
    for(CFIndex i=0;i<12;i++) {
        CTTextTabRef t=(CTTextTabRef)CFArrayGetValueAtIndex(tabs,i);
        CHECK(CTTextTabGetAlignment(t)==kCTTextAlignmentLeft && near(CTTextTabGetLocation(t),(i+1)*28));
    }
    CHECK(CTParagraphStyleGetValueForSpecifier(defaults,kCTParagraphStyleSpecifierAlignment,sizeof alignment,&alignment));
    CHECK(alignment==kCTTextAlignmentNatural);
    CFRelease(defaults);

    CTTextTabRef a=CTTextTabCreate(kCTTextAlignmentLeft,95,NULL), b=CTTextTabCreate(kCTTextAlignmentLeft,30,NULL),
                 c=CTTextTabCreate(kCTTextAlignmentLeft,70,NULL);
    NSMutableArray *input=[NSMutableArray arrayWithArray:@[(id)a,(id)b,(id)c]];
    CFRelease(a);CFRelease(b);CFRelease(c);
    CFArrayRef provided=(CFArrayRef)input;
    CGFloat interval=20, indent=11.5;
    unsigned char malformed=5;
    alignment=kCTTextAlignmentCenter;
    CTParagraphStyleSetting settings[]={
      {kCTParagraphStyleSpecifierTabStops,sizeof provided,&provided},
      {kCTParagraphStyleSpecifierDefaultTabInterval,sizeof interval,&interval},
      {kCTParagraphStyleSpecifierAlignment,sizeof alignment,&alignment},
      {kCTParagraphStyleSpecifierHeadIndent,sizeof indent,&indent},
      {kCTParagraphStyleSpecifierHeadIndent,sizeof malformed,&malformed},
      {(CTParagraphStyleSpecifier)777,sizeof malformed,&malformed}};
    CTParagraphStyleRef style=CTParagraphStyleCreate(settings,sizeof settings/sizeof settings[0]);
    CHECK(style!=NULL && ![(id)style isKindOfClass:[NSMutableParagraphStyle class]]);
    [input removeAllObjects];
    CTParagraphStyleRef copied=CTParagraphStyleCreateCopy(style);
    CFRelease(style);
    CHECK(copied!=NULL && ![(id)copied isKindOfClass:[NSMutableParagraphStyle class]]);
    CHECK(CTParagraphStyleGetValueForSpecifier(copied,kCTParagraphStyleSpecifierTabStops,sizeof tabs,&tabs));
    CHECK(CFArrayGetCount(tabs)==3);
    const double wanted[]={30,70,95};
    for(CFIndex i=0;i<3;i++) CHECK(near(CTTextTabGetLocation((CTTextTabRef)CFArrayGetValueAtIndex(tabs,i)),wanted[i]));
    CGFloat got=0;
    CHECK(CTParagraphStyleGetValueForSpecifier(copied,kCTParagraphStyleSpecifierHeadIndent,sizeof got,&got)&&near(got,11.5));
    CHECK(CTParagraphStyleGetValueForSpecifier(copied,kCTParagraphStyleSpecifierDefaultTabInterval,sizeof got,&got)&&near(got,20));
    CHECK(CTParagraphStyleGetValueForSpecifier(copied,kCTParagraphStyleSpecifierAlignment,sizeof alignment,&alignment)&&alignment==kCTTextAlignmentCenter);
    unsigned char invalid[8]={1,2,3,4,5,6,7,8};
    CHECK(!CTParagraphStyleGetValueForSpecifier(copied,(CTParagraphStyleSpecifier)777,sizeof invalid,invalid));
    for(unsigned i=0;i<sizeof invalid;i++) CHECK(invalid[i]==0);
    invalid[0]=42;
    CHECK(!CTParagraphStyleGetValueForSpecifier(copied,kCTParagraphStyleSpecifierHeadIndent,1,invalid)&&invalid[0]==42);

    CTFontRef font=CTFontCreateWithName((CFStringRef)@"Menlo",14,NULL);
    CHECK(font!=NULL);
    NSAttributedString *s=[[[NSAttributedString alloc] initWithString:@"\tA\tB\tC\tD"
        attributes:@{(id)kCTFontAttributeName:(id)font,(id)kCTParagraphStyleAttributeName:(id)copied}] autorelease];
    CTTypesetterRef ts=CTTypesetterCreateWithAttributedString((CFAttributedStringRef)s);
    CHECK(ts!=NULL);
    const double offsets[]={0,7,30};
    const double expect[][4]={{30,70,95,120},{23,63,88,113}};
    for(unsigned j=0;j<2;j++) { /* offsets before the first ruler stop */
        CTLineRef line=CTTypesetterCreateLineWithOffset(ts,CFRangeMake(0,0),offsets[j]);
        CHECK(line!=NULL && CTLineGetGlyphCount(line)==8);
        for(CFIndex i=0;i<4;i++) CHECK(near(CTLineGetOffsetForStringIndex(line,2*i+1,NULL),expect[j][i]));
        CFRelease(line);
    }
    /* Exactly on the first ruler stop: advance to the next explicit stop. */
    CTLineRef line=CTTypesetterCreateLineWithOffset(ts,CFRangeMake(0,0),offsets[2]);
    CHECK(line!=NULL && near(CTLineGetOffsetForStringIndex(line,1,NULL),40));
    CFRelease(line);CFRelease(ts);CFRelease(font);CFRelease(copied);
    return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool { if(geometry()||model())return 1;puts("CT PARAGRAPH TAB STATE OK"); }
#else
    if(geometry())return 1;
    puts("CT PARAGRAPH TAB STATE HOST OK");
#endif
    return 0;
}
