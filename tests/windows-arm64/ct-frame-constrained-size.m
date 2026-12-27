#include <stdio.h>
#include <float.h>
#include "../../src/appkit/coretext_frame_measure.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double x,double y){return fabs(x-y)<.0001;}
static int frameGeometry(void){
    unsigned cases=0;
    for(int indent=0;indent<=12;indent+=3)for(int tail=-8;tail<=8;tail+=4)
    for(int width=0;width<=23;width++)for(int h=1;h<=12;h+=3){
        MWCTFrameMeasure m={0};double v=width*.25,H=h*.5;
        double expected=indent+v+(tail<0?-tail:0);
        mw_ct_frame_measure_add(&m,indent,tail,v,H);
        mw_ct_frame_measure_add(&m,0,0,v*.5,H+3.25);
        CHECK(near(m.width,expected)&&near(m.height,H+3.25));
        double cap=6.5;
        CHECK(near(mw_ct_measured_dimension(m.width,cap),fmin(cap,ceil(expected))));
        CHECK(near(mw_ct_measured_dimension(m.height,DBL_MAX),ceil(H+3.25)));cases++;
    }
    CHECK(mw_ct_has_frame_space(DBL_MAX,DBL_MAX)&&mw_ct_has_frame_space(INFINITY,18));
    CHECK(!mw_ct_has_frame_space(0,15)&&!mw_ct_has_frame_space(15,0));
    CHECK(!mw_ct_has_frame_space(-1,2)&&!mw_ct_has_frame_space(NAN,2));
    printf("PASS %u measured line/extent/constraint cases plus 6 dimension edges\n",cases);return 0;
}
#ifdef __OBJC__
static CTFramesetterRef setter(NSString *str,CTFontRef font,NSTextAlignment alignment,CGFloat indent,CGFloat tail){
    NSMutableParagraphStyle *p=[[[NSMutableParagraphStyle alloc]init]autorelease];
    p.alignment=alignment;p.firstLineHeadIndent=indent;p.headIndent=indent;p.tailIndent=tail;
    NSAttributedString *s=[[[NSAttributedString alloc]initWithString:str attributes:@{
        (id)kCTFontAttributeName:(id)font,(id)kCTParagraphStyleAttributeName:p}]autorelease];
    return CTFramesetterCreateWithAttributedString((CFAttributedStringRef)s);
}
static BOOL sameSize(CGSize a,CGSize b){return near(a.width,b.width)&&near(a.height,b.height);}
static BOOL samePoint(CGPoint a,CGPoint b){return near(a.x,b.x)&&near(a.y,b.y);}
static int frameModel(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef font=CTFontCreateWithName(CFSTR("Menlo"),16,NULL);CHECK(font);
    const CGSize unlimited=CGSizeMake(CGFLOAT_MAX,CGFLOAT_MAX);
    CTFramesetterRef left=setter(@"AA BB",font,NSTextAlignmentLeft,0,0),center=setter(@"AA BB",font,NSTextAlignmentCenter,0,0),
        right=setter(@"AA BB",font,NSTextAlignmentRight,0,0),indented=setter(@"AA BB",font,NSTextAlignmentCenter,5,-7);
    CFRange fit;
    CGSize natural=CTFramesetterSuggestFrameSizeWithConstraints(left,CFRangeMake(0,0),NULL,unlimited,&fit);
    CHECK(fit.location==0&&fit.length==5&&natural.width>0&&natural.width<100&&natural.height>0);
    CHECK(sameSize(natural,CTFramesetterSuggestFrameSizeWithConstraints(center,CFRangeMake(0,0),NULL,unlimited,NULL)));
    CHECK(sameSize(natural,CTFramesetterSuggestFrameSizeWithConstraints(right,CFRangeMake(0,0),NULL,unlimited,NULL)));
    CGSize indent=CTFramesetterSuggestFrameSizeWithConstraints(indented,CFRangeMake(0,0),NULL,unlimited,NULL);
    CHECK(near(indent.width-natural.width,12)&&near(indent.height,natural.height));
    CHECK(sameSize(natural,CTFramesetterSuggestFrameSizeWithConstraints(center,CFRangeMake(0,0),NULL,CGSizeMake(500,500),NULL)));
    CGSize none=CTFramesetterSuggestFrameSizeWithConstraints(left,CFRangeMake(2,0),NULL,CGSizeMake(0,100),&fit);
    CHECK(sameSize(none,CGSizeZero)&&fit.location==2&&fit.length==0);
    none=CTFramesetterSuggestFrameSizeWithConstraints(left,CFRangeMake(0,0),NULL,CGSizeMake(100,0),&fit);
    CHECK(sameSize(none,CGSizeZero)&&fit.length==0);
    none=CTFramesetterSuggestFrameSizeWithConstraints(left,CFRangeMake(5,0),NULL,unlimited,&fit);
    CHECK(sameSize(none,CGSizeZero)&&fit.location==5&&fit.length==0);
    none=CTFramesetterSuggestFrameSizeWithConstraints(left,CFRangeMake(-1,1),NULL,unlimited,&fit);
    CHECK(sameSize(none,CGSizeZero)&&fit.length==0);
    none=CTFramesetterSuggestFrameSizeWithConstraints(left,CFRangeMake(0,0),NULL,CGSizeMake(.25,100),&fit);
    CHECK(sameSize(none,CGSizeZero)&&fit.length==0);
    CGPathRef tinyPath=CGPathCreateWithRect(CGRectMake(9,13,.25,100),NULL);
    CTFrameRef tinyFrame=CTFramesetterCreateFrame(left,CFRangeMake(0,0),tinyPath,NULL);
    CHECK(CFArrayGetCount(CTFrameGetLines(tinyFrame))==0&&CTFrameGetVisibleStringRange(tinyFrame).length==fit.length);
    CFRelease(tinyFrame);CGPathRelease(tinyPath);
    CTLineRef heightLine=CTTypesetterCreateLine(CTFramesetterGetTypesetter(left),CFRangeMake(0,0));
    CGFloat asc=0,desc=0,lead=0;CTLineGetTypographicBounds(heightLine,&asc,&desc,&lead);CFRelease(heightLine);
    CGFloat justBelow=asc+desc+lead-.25;CHECK(justBelow>0);
    none=CTFramesetterSuggestFrameSizeWithConstraints(left,CFRangeMake(0,0),NULL,CGSizeMake(100,justBelow),&fit);
    CHECK(sameSize(none,CGSizeZero)&&fit.length==0);
    tinyPath=CGPathCreateWithRect(CGRectMake(9,13,100,justBelow),NULL);
    tinyFrame=CTFramesetterCreateFrame(left,CFRangeMake(0,0),tinyPath,NULL);
    CHECK(CFArrayGetCount(CTFrameGetLines(tinyFrame))==0&&CTFrameGetVisibleStringRange(tinyFrame).length==fit.length);
    CFRelease(tinyFrame);CGPathRelease(tinyPath);
    NSString *str=@"AA BB CC DD EE FF GG HH II JJ";
    CTFramesetterRef longText=setter(str,font,NSTextAlignmentLeft,0,0);
    CGSize wrapped=CTFramesetterSuggestFrameSizeWithConstraints(longText,CFRangeMake(0,0),NULL,CGSizeMake(48,CGFLOAT_MAX),&fit);
    CHECK(fit.location==0&&fit.length==(CFIndex)str.length&&wrapped.width<=48&&wrapped.height>natural.height*2);
    CGFloat shortHeight=natural.height*1.45;
    CGSize limited=CTFramesetterSuggestFrameSizeWithConstraints(longText,CFRangeMake(0,0),NULL,CGSizeMake(48,shortHeight),&fit);
    CHECK(fit.length>0&&fit.length<(CFIndex)str.length&&limited.width<=48&&limited.height<=shortHeight);
    CGPathRef path=CGPathCreateWithRect(CGRectMake(17,29,48,shortHeight),NULL);
    CTFrameRef frame=CTFramesetterCreateFrame(longText,CFRangeMake(0,0),path,NULL);
    CFRange visible=CTFrameGetVisibleStringRange(frame);CHECK(visible.location==fit.location&&visible.length==fit.length);
    CHECK(CFArrayGetCount(CTFrameGetLines(frame))==1);CFRelease(frame);CGPathRelease(path);
    path=CGPathCreateWithRect(CGRectMake(17,29,48,1000),NULL);
    frame=CTFramesetterCreateFrame(longText,CFRangeMake(0,0),path,NULL);
    CFIndex count=CFArrayGetCount(CTFrameGetLines(frame));CHECK(count>=3&&count<50);
    CGPoint all[50],part[50],guard=CGPointMake(4321,1234);
    CTFrameGetLineOrigins(frame,CFRangeMake(0,0),all);
    for(int i=0;i<50;i++)part[i]=guard;
    CTFrameGetLineOrigins(frame,CFRangeMake(1,2),part);CHECK(samePoint(part[0],all[1])&&samePoint(part[1],all[2])&&samePoint(part[2],guard));
    CTFrameGetLineOrigins(frame,CFRangeMake(1,0),part);
    for(CFIndex i=1;i<count;i++)CHECK(samePoint(part[i-1],all[i]));
    CHECK(samePoint(part[count-1],guard));
    part[0]=guard;CTFrameGetLineOrigins(frame,CFRangeMake(count-1,2),part);CHECK(samePoint(part[0],guard));
    CFRelease(frame);CGPathRelease(path);
    path=CGPathCreateWithRect(CGRectMake(0,0,0,500),NULL);
    frame=CTFramesetterCreateFrame(longText,CFRangeMake(0,0),path,NULL);
    CHECK(CFArrayGetCount(CTFrameGetLines(frame))==0&&CTFrameGetVisibleStringRange(frame).length==0);
    CFRelease(frame);CGPathRelease(path);
    CFRelease(longText);CFRelease(left);CFRelease(center);CFRelease(right);CFRelease(indented);CFRelease(font);return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(frameGeometry()||frameModel())return 1;puts("CT FRAME CONSTRAINED SIZE OK");}
#else
    if(frameGeometry())return 1;
    puts("CT FRAME CONSTRAINED SIZE HOST OK");
#endif
    return 0;
}
