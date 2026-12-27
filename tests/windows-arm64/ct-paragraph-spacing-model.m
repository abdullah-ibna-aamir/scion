#include <stdio.h>
#include <float.h>
#include "../../src/appkit/coretext_paragraph_spacing.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double x,double y){return fabs(x-y)<.0001;}
static int gapModel(void){
    unsigned cases=0;
    for(int lead=0;lead<=3;lead++)for(int legacy=0;legacy<=4;legacy++)
    for(int adjust=-8;adjust<=12;adjust+=2)for(int minimum=0;minimum<=6;minimum+=2)
    for(int maximum=minimum;maximum<=12;maximum+=3){
        double expect=lead+legacy+adjust;if(expect<minimum)expect=minimum;if(expect>maximum)expect=maximum;
        CHECK(near(mw_ct_paragraph_gap(lead,legacy,adjust,minimum,maximum,0,21),expect));
        CHECK(near(mw_ct_paragraph_gap(lead,legacy,adjust,minimum,maximum,1,21),lead+21));cases++;
    }
    CHECK(near(mw_ct_paragraph_gap(2,3,7,0,DBL_MAX,0,9),12));
    CHECK(near(mw_ct_paragraph_gap(2,3,-8,0,DBL_MAX,0,9),0));
    printf("PASS %u within/across paragraph gap pairs and 2 unbounded cases\n",cases);return 0;
}
#ifdef __OBJC__
static CTParagraphStyleRef style(CGFloat old,CGFloat low,CGFloat high,CGFloat adjust,CGFloat after,CGFloat before){
    CTParagraphStyleSetting settings[]={
        {kCTParagraphStyleSpecifierLineSpacing,sizeof old,&old},
        {kCTParagraphStyleSpecifierMinimumLineSpacing,sizeof low,&low},
        {kCTParagraphStyleSpecifierMaximumLineSpacing,sizeof high,&high},
        {kCTParagraphStyleSpecifierLineSpacingAdjustment,sizeof adjust,&adjust},
        {kCTParagraphStyleSpecifierParagraphSpacing,sizeof after,&after},
        {kCTParagraphStyleSpecifierParagraphSpacingBefore,sizeof before,&before}
    };return CTParagraphStyleCreate(settings,sizeof settings/sizeof settings[0]);
}
static BOOL value(CTParagraphStyleRef style,CTParagraphStyleSpecifier spec,CGFloat want){
    CGFloat v=-500;return CTParagraphStyleGetValueForSpecifier(style,spec,sizeof v,&v)&&near(v,want);
}
static double baselineGap(CTParagraphStyleRef style,CTFontRef font,NSString *s,CGFloat width,CFIndex *lines){
    NSAttributedString *at=[[[NSAttributedString alloc]initWithString:s attributes:@{(id)kCTFontAttributeName:(id)font,(id)kCTParagraphStyleAttributeName:(id)style}]autorelease];
    CTFramesetterRef setter=CTFramesetterCreateWithAttributedString((CFAttributedStringRef)at);
    CGPathRef path=CGPathCreateWithRect(CGRectMake(0,0,width,1000),NULL);
    CTFrameRef frame=CTFramesetterCreateFrame(setter,CFRangeMake(0,0),path,NULL);
    *lines=CFArrayGetCount(CTFrameGetLines(frame));
    CGPoint origins[2]={{0,0},{0,0}};if(*lines>=2)CTFrameGetLineOrigins(frame,CFRangeMake(0,2),origins);
    CFRelease(frame);CFRelease(setter);CGPathRelease(path);return *lines>=2?origins[0].y-origins[1].y:-1;
}
static int paragraphModel(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTParagraphStyleRef p=style(2,4,9,11,13,5);CHECK(p);
    CHECK(value(p,kCTParagraphStyleSpecifierLineSpacing,2));CHECK(value(p,kCTParagraphStyleSpecifierMinimumLineSpacing,4));
    CHECK(value(p,kCTParagraphStyleSpecifierMaximumLineSpacing,9));CHECK(value(p,kCTParagraphStyleSpecifierLineSpacingAdjustment,11));
    CTParagraphStyleRef copy=CTParagraphStyleCreateCopy(p);CHECK(copy);
    CHECK(value(copy,kCTParagraphStyleSpecifierMinimumLineSpacing,4)&&value(copy,kCTParagraphStyleSpecifierMaximumLineSpacing,9));
    CHECK(value(copy,kCTParagraphStyleSpecifierLineSpacingAdjustment,11));CFRelease(copy);
    NSMutableParagraphStyle *mut=[(NSParagraphStyle *)p mutableCopy];[mut setParagraphStyle:mut];mut.lineSpacing=7;
    CHECK(value((CTParagraphStyleRef)mut,kCTParagraphStyleSpecifierLineSpacing,7));
    CHECK(value((CTParagraphStyleRef)mut,kCTParagraphStyleSpecifierLineSpacingAdjustment,11));
    CHECK(value(p,kCTParagraphStyleSpecifierLineSpacing,2));[mut release];
    unsigned char tiny=0xA5;
    CHECK(!CTParagraphStyleGetValueForSpecifier(p,kCTParagraphStyleSpecifierMaximumLineSpacing,sizeof tiny,&tiny)&&tiny==0xA5);
    CTParagraphStyleRef base=style(0,0,100,0,0,0),lower=style(0,6,100,-4,0,0),adjusted=style(2,0,100,5,0,0),
        cap=style(2,0,0,11,0,0),bounded=style(2,4,9,11,0,0);
    CTFontRef font=CTFontCreateWithName(CFSTR("Menlo"),16,NULL);CHECK(font);
    NSString *text=@"aa aa aa aa aa aa aa aa aa aa";CFIndex n0,n1,n2,n3,n4;
    double g0=baselineGap(base,font,text,38,&n0),g1=baselineGap(lower,font,text,38,&n1),
        g2=baselineGap(adjusted,font,text,38,&n2),g3=baselineGap(cap,font,text,38,&n3),g4=baselineGap(bounded,font,text,38,&n4);
    CHECK(n0>=3&&n0==n1&&n1==n2&&n2==n3&&n3==n4);
    CHECK(g0>0&&near(g1-g0,6)&&near(g2-g0,7)&&near(g3,g0)&&near(g4-g0,9));
    double b0=baselineGap(base,font,@"aa\nbb",200,&n0),b1=baselineGap(p,font,@"aa\nbb",200,&n1);
    CHECK(n0==2&&n1==2&&near(b1-b0,18));
    CTParagraphStyleRef defaults=CTParagraphStyleCreate(NULL,0);CHECK(value(defaults,kCTParagraphStyleSpecifierLineSpacingAdjustment,0));
    CFRelease(defaults);CFRelease(font);CFRelease(base);CFRelease(lower);CFRelease(adjusted);CFRelease(cap);CFRelease(bounded);CFRelease(p);return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(gapModel()||paragraphModel())return 1;puts("CT PARAGRAPH SPACING MODEL OK");}
#else
    if(gapModel())return 1;
    puts("CT PARAGRAPH SPACING MODEL HOST OK");
#endif
    return 0;
}
