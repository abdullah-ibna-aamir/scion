/* Exact stack-axis arithmetic on host; public layout on detached guest views. */
#include <stdio.h>
#include <math.h>
#include "../../src/appkit/stack_axis_layout.h"
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
static int near(double a,double b) { return fabs(a-b)<1e-8; }
static int scalarSizes(void) {
    struct Example { double available, natural[3], equal[3], proportional[3]; };
    const struct Example e[]={
        {120,{10,20,30},{40,40,40},{20,40,60}},
        {6,{1,2,3},{2,2,2},{1,2,3}},
        {3,{0,1,2},{1,1,1},{0,1,2}},
        {9,{0,0,0},{3,3,3},{3,3,3}},
        {0,{10,20,30},{0,0,0},{0,0,0}},
        {-2,{10,20,30},{0,0,0},{0,0,0}},
        {1.5,{0.25,0.25,1},{0.5,0.5,0.5},{0.25,0.25,1}},
    };
    unsigned checks=0;
    for(size_t n=0;n<sizeof e/sizeof e[0];n++) {
        const struct Example *q=e+n;
        double total=q->natural[0]+q->natural[1]+q->natural[2];
        for (int i=0;i<3;i++) for (int prop=0;prop<2;prop++) {
            double expected=prop?q->proportional[i]:q->equal[i];
            if (!near(mw_stack_axis_size(q->available,3,q->natural[i],total,prop),expected)) {
                fprintf(stderr,"FAIL axis table example %zu index %d mode %d\n",n,i,prop); return 1;
            }
            ++checks;
        }
    }
    CHECK("empty stack has no allocated axis",mw_stack_axis_size(120,0,0,0,0)==0);
    CHECK("single preferred view consumes all available space",mw_stack_axis_size(10.75,1,8,8,1)==10.75);
    printf("PASS %u tabulated stack distribution cases\n",checks);
    return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface SizedStackChild:NSView
@property NSSize preferred;
@end
@implementation SizedStackChild
- (NSSize)intrinsicContentSize { return _preferred; }
@end
static SizedStackChild *child(CGFloat w,CGFloat h) {
    SizedStackChild *v=[[[SizedStackChild alloc] initWithFrame:NSMakeRect(0,0,w,h)] autorelease];
    v.preferred=NSMakeSize(w,h); return v;
}
static BOOL rect(NSView *v, CGFloat x,CGFloat y,CGFloat w,CGFloat h) {
    NSRect r=v.frame;
    return near(r.origin.x,x)&&near(r.origin.y,y)&&near(r.size.width,w)&&near(r.size.height,h);
}
static int guestLayout(void) {
    NSStackView *s=[[NSStackView alloc] initWithFrame:NSMakeRect(0,0,160,100)];
    SizedStackChild *a=child(10,15),*b=child(20,30),*c=child(30,45);
    s.spacing=6; s.edgeInsets=NSEdgeInsetsMake(4,10,8,10);
    s.alignment=NSLayoutAttributeCenterY;
    [s addArrangedSubview:a]; [s addArrangedSubview:b]; [s addArrangedSubview:c];
    [s setCustomSpacing:14 afterView:a];
    s.distribution=NSStackViewDistributionFillEqually;
    [s layoutSubtreeIfNeeded];
    CHECK("equal distribution gives unequal-natural children identical widths",
          rect(a,10,40.5,40,15)&&rect(b,64,33,40,30)&&rect(c,110,25.5,40,45));
    CHECK("equal distribution fitting size accommodates largest child's preference",
          NSEqualSizes(s.fittingSize,NSMakeSize(130,57)));
    CHECK("relayout is idempotent and arranged order unchanged",
          ([s layoutSubtreeIfNeeded],rect(a,10,40.5,40,15)&&rect(c,110,25.5,40,45)) &&
          [[s.arrangedSubviews objectAtIndex:1] isEqual:b]);
    s.distribution=NSStackViewDistributionFillProportionally;
    [s layoutSubtreeIfNeeded];
    CHECK("changing distribution relayouts existing children proportionally",
          rect(a,10,40.5,20,15)&&rect(b,44,33,40,30)&&rect(c,90,25.5,60,45));
    CHECK("proportional fitting size preserves total preferred span",
          NSEqualSizes(s.fittingSize,NSMakeSize(100,57)));
    s.spacing=10;
    [s layoutSubtreeIfNeeded];
    CHECK("changing ordinary spacing relayouts without losing custom gap",
          near(a.frame.size.width,116.0/6)&&near(b.frame.origin.x,24+116.0/6) &&
          near(c.frame.size.width,58)&&near(NSMaxX(c.frame),150));
    s.spacing=6; s.edgeInsets=NSEdgeInsetsMake(4,12,8,8);
    [s layoutSubtreeIfNeeded];
    CHECK("changing insets moves content and preserves proportional widths",
          rect(a,12,40.5,20,15)&&near(NSMaxX(c.frame),152));
    s.edgeInsets=NSEdgeInsetsMake(4,10,8,10);
    s.alignment=NSLayoutAttributeTop;
    [s layoutSubtreeIfNeeded];
    CHECK("alignment changes relayout cross-axis",near(a.frame.origin.y,4)&&near(b.frame.origin.y,4)&&near(c.frame.origin.y,4));
    s.orientation=NSUserInterfaceLayoutOrientationVertical;
    s.alignment=NSLayoutAttributeCenterX;
    s.distribution=NSStackViewDistributionFillEqually;
    [s layoutSubtreeIfNeeded];
    CHECK("vertical stack distributes heights, not widths",
          near(a.frame.size.height,68.0/3)&&near(b.frame.size.height,68.0/3)&&near(c.frame.size.height,68.0/3)&&
          near(a.frame.origin.x,75)&&near(b.frame.origin.x,70)&&near(c.frame.origin.x,65)&&near(NSMaxY(c.frame),92));
    s.distribution=NSStackViewDistributionFillProportionally;
    [s layoutSubtreeIfNeeded];
    CHECK("vertical proportional sizing follows preferred heights",
          near(a.frame.size.height,68.0/6)&&near(b.frame.size.height,68.0/3)&&near(c.frame.size.height,34)&&near(NSMaxY(c.frame),92));
    b.hidden=YES;
    [s layoutSubtreeIfNeeded];
    CHECK("hidden arranged child omitted from axis distribution",
          near(a.frame.size.height,74.0/4)&&near(c.frame.size.height,74.0*3/4)&&near(NSMaxY(c.frame),92));
    s.detachesHiddenViews=NO;
    [s layoutSubtreeIfNeeded];
    CHECK("including hidden arranged child restores its layout contribution",
          near(a.frame.size.height,68.0/6)&&near(b.frame.size.height,68.0/3)&&near(c.frame.size.height,34));
    b.hidden=NO; s.detachesHiddenViews=YES;
    s.distribution=NSStackViewDistributionFillEqually;
    [s setFrameSize:NSMakeSize(160,36)];
    [s layoutSubtreeIfNeeded];
    CHECK("tight remaining extent is shared equally down to small sizes",
          near(a.frame.size.height,4.0/3)&&near(b.frame.size.height,4.0/3)&&near(c.frame.size.height,4.0/3)&&near(NSMaxY(c.frame),28));
    [s setFrameSize:NSMakeSize(160,20)];
    [s layoutSubtreeIfNeeded];
    CHECK("overconstrained gap budget does not make child dimensions negative",
          a.frame.size.height==0&&b.frame.size.height==0&&c.frame.size.height==0);
    [s release];
    NSStackView *empty=[[NSStackView alloc] initWithFrame:NSMakeRect(0,0,100,50)];
    empty.distribution=NSStackViewDistributionFillEqually;
    empty.edgeInsets=NSEdgeInsetsMake(2,3,4,5);
    [empty layoutSubtreeIfNeeded];
    CHECK("empty detached stack has just edge insets as fitting size",NSEqualSizes(empty.fittingSize,NSMakeSize(8,6)));
    SizedStackChild *only=child(12,20);
    [empty addArrangedSubview:only]; empty.distribution=NSStackViewDistributionFillProportionally;
    [empty layoutSubtreeIfNeeded];
    CHECK("one proportional child fills usable major axis",near(only.frame.origin.x,3)&&near(only.frame.size.width,92));
    [empty release];
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if (scalarSizes() || guestLayout()) return 1; puts("STACK VIEW DISTRIBUTION OK"); }
#else
    if (scalarSizes()) return 1;
    puts("STACK DISTRIBUTION HOST OK");
#endif
    return 0;
}
