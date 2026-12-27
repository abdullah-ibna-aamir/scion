/* Shared progress geometry runs as host C; detached AppKit model on guest. */
#include <stdio.h>
#include <float.h>
#include <math.h>
#include "../../src/appkit/progress_indicator_geometry.h"
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
static int closeEnough(double a,double b) { return fabs(a-b)<=1e-9*fmax(1,fabs(b)); }
static int scalarGeometry(void) {
    unsigned checked=0;
    for (int base=-18;base<=18;base+=3)
        for (int span=1;span<=20;span++)
            for (int step=-1;step<=11;step++)
                for (int pixels=1;pixels<=15;pixels++) {
                    double width=pixels*.25;
                    /* Construct range values from an independent known tenths fraction. */
                    double value=base+span*(step/10.0);
                    double expected=step<0?0:step>10?width:width*step/10.0;
                    if (!closeEnough(mw_progress_fill_width(width,value,base,base+span),expected)) {
                        fprintf(stderr,"FAIL progress fraction base=%d span=%d step=%d width=%g\n",base,span,step,width); return 1;
                    }
                    checked++;
                }
    CHECK("full finite double range midpoint",mw_progress_fill_width(20,0,-DBL_MAX,DBL_MAX)==10);
    CHECK("full finite range quarter",closeEnough(mw_progress_fill_width(20,-DBL_MAX/2,-DBL_MAX,DBL_MAX),5));
    CHECK("full finite range three quarters",closeEnough(mw_progress_fill_width(20,DBL_MAX/2,-DBL_MAX,DBL_MAX),15));
    CHECK("infinite progress values saturate",mw_progress_fill_width(20,INFINITY,0,100)==20 && mw_progress_fill_width(20,-INFINITY,0,100)==0);
    CHECK("zero or reversed range yields no fill",mw_progress_fill_width(20,4,4,4)==0&&mw_progress_fill_width(20,2,3,1)==0);
    CHECK("undefined geometry yields no fill",mw_progress_fill_width(20,NAN,0,100)==0&&mw_progress_fill_width(NAN,5,0,100)==0&&mw_progress_fill_width(-5,100,0,100)==0&&mw_progress_fill_width(5,50,-INFINITY,100)==0);
    printf("PASS %u independent determinate width cases\n",checked);
    return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
static int guestModel(void) {
    NSProgressIndicator *p=[[NSProgressIndicator alloc] initWithFrame:NSMakeRect(17,23,113,41)];
    CHECK("default progress interval and visibility",p.minValue==0&&p.maxValue==100&&p.doubleValue==0&&p.isIndeterminate&&p.isDisplayedWhenStopped);
    CHECK("bar has only intrinsic thickness",p.style==NSProgressIndicatorStyleBar&&p.intrinsicContentSize.width<0&&p.intrinsicContentSize.height>0);
    [p sizeToFit];
    CHECK("fitting regular bar keeps its width",p.frame.size.width==113&&p.frame.size.height==p.intrinsicContentSize.height);
    CHECK("fitting does not move indicator",NSEqualPoints(p.frame.origin,NSMakePoint(17,23)));
    p.controlSize=NSControlSizeSmall;
    [p sizeToFit];
    CHECK("small bar also keeps its width",p.frame.size.width==113&&p.frame.size.height==p.intrinsicContentSize.height);
    p.style=NSProgressIndicatorStyleSpinning;
    [p sizeToFit];
    CHECK("fitting spinner adopts both dimensions",NSEqualSizes(p.frame.size,p.intrinsicContentSize)&&p.frame.size.width>0&&p.frame.size.width==p.frame.size.height);
    p.controlSize=NSControlSizeRegular;
    [p sizeToFit];
    CHECK("changing spinner control size updates fit",NSEqualSizes(p.frame.size,p.intrinsicContentSize));
    p.style=NSProgressIndicatorStyleBar;
    [p setFrameSize:NSMakeSize(55,7)]; [p sizeToFit];
    CHECK("switching back to bar preserves assigned width",p.frame.size.width==55&&p.frame.size.height==p.intrinsicContentSize.height);
    p.displayedWhenStopped=NO; CHECK("stopped visibility can be disabled",!p.isDisplayedWhenStopped);
    p.displayedWhenStopped=YES; CHECK("stopped visibility can be reenabled",p.isDisplayedWhenStopped);
    p.indeterminate=NO; p.minValue=10; p.maxValue=30; p.doubleValue=20;
    [p incrementBy:5.25]; CHECK("determinate fractional increment retains assigned range",!p.isIndeterminate&&p.minValue==10&&p.maxValue==30&&p.doubleValue==25.25);
    [p release];
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if (scalarGeometry()||guestModel()) return 1; puts("PROGRESS INDICATOR SIZING OK"); }
#else
    if (scalarGeometry()) return 1;
    puts("PROGRESS GEOMETRY HOST OK");
#endif
    return 0;
}
