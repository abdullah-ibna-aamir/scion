/* Detached public AppKit stack spacing state and actual layout regression. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
@interface SpacingChild:NSView @end
@implementation SpacingChild
- (NSSize)intrinsicContentSize { return NSMakeSize(10,12); }
@end
static SpacingChild *child(void) { return [[[SpacingChild alloc] initWithFrame:NSMakeRect(0,0,10,12)] autorelease]; }
static BOOL rejects(NSStackView *stack,NSView *view) {
    @try { [stack setCustomSpacing:3 afterView:view]; }
    @catch (NSException *e) { return [e.name isEqualToString:NSInvalidArgumentException]; }
    return NO;
}
static BOOL near(double a,double b) { return fabs(a-b)<1e-9; }
static BOOL gaps(NSView *a,NSView *b,NSView *c,double afterA,double afterB) {
    return near(NSMinX(b.frame)-NSMaxX(a.frame),afterA) && near(NSMinX(c.frame)-NSMaxX(b.frame),afterB);
}
static int run(void) {
    NSStackView *s=[[NSStackView alloc] initWithFrame:NSMakeRect(0,0,100,32)];
    SpacingChild *a=child(),*b=child(),*c=child(),*outside=child();
    s.distribution=NSStackViewDistributionFill;
    [s addArrangedSubview:a]; [s addArrangedSubview:b]; [s addArrangedSubview:c];
    [s layoutSubtreeIfNeeded];
    CHECK("default gaps and total preferred width", near(s.spacing,8)&&gaps(a,b,c,8,8)&&near(s.fittingSize.width,46));
    [s setCustomSpacing:5 afterView:a]; [s setCustomSpacing:14 afterView:b];
    [s layoutSubtreeIfNeeded];
    CHECK("distinct per-child gaps affect layout and fitting size",
          near([s customSpacingAfterView:a],5)&&near([s customSpacingAfterView:b],14)&&gaps(a,b,c,5,14)&&near(s.fittingSize.width,49));
    s.spacing=19; [s layoutSubtreeIfNeeded];
    CHECK("changing default retains both explicit gaps",gaps(a,b,c,5,14)&&near(s.fittingSize.width,49));
    [s setCustomSpacing:0 afterView:a]; [s layoutSubtreeIfNeeded];
    CHECK("zero is explicit spacing rather than default",gaps(a,b,c,0,14)&&near(s.fittingSize.width,44));
    [s setCustomSpacing:NSStackViewSpacingUseDefault afterView:a]; [s layoutSubtreeIfNeeded];
    CHECK("reset sentinel restores effective default",gaps(a,b,c,19,14)&&near(s.fittingSize.width,63));
    s.spacing=4; [s layoutSubtreeIfNeeded];
    CHECK("reset follows subsequent default changes",gaps(a,b,c,4,14)&&near(s.fittingSize.width,48));
    [s setCustomSpacing:7 afterView:c];
    CHECK("last child's explicit gap does not add trailing padding",near(s.fittingSize.width,48));
    [s insertArrangedSubview:c atIndex:0]; [s layoutSubtreeIfNeeded];
    CHECK("reordering existing child preserves its custom trailing gap",gaps(c,a,b,7,4)&&near(s.fittingSize.width,41));
    [s removeArrangedSubview:c];
    CHECK("removing arranged child leaves ordinary subview attached",c.superview==s&&s.arrangedSubviews.count==2);
    [s insertArrangedSubview:c atIndex:0]; [s layoutSubtreeIfNeeded];
    CHECK("re-adding removed arranged child uses current default",gaps(c,a,b,4,4)&&near(s.fittingSize.width,38));
    [s setCustomSpacing:11 afterView:a]; [a removeFromSuperview];
    CHECK("removal from hierarchy also removes arranged membership",a.superview==nil&&s.arrangedSubviews.count==2);
    [s insertArrangedSubview:a atIndex:1]; [s layoutSubtreeIfNeeded];
    CHECK("re-adding detached view loses its old custom gap",gaps(c,a,b,4,4)&&near(s.fittingSize.width,38));
    CHECK("setting custom gap on outsider raises invalid argument",rejects(s,outside));
    [s addSubview:outside];
    CHECK("nonarranged subview cannot receive arranged custom gap",rejects(s,outside));
    [s setCustomSpacing:12 afterView:c];
    [s setCustomSpacing:NSStackViewSpacingUseDefault afterView:c]; [s layoutSubtreeIfNeeded];
    CHECK("multiple reset cycles leave layout consistent",gaps(c,a,b,4,4)&&near(s.fittingSize.width,38));
    [s release];
    return 0;
}
int main(void) { @autoreleasepool { if (run()) return 1; puts("STACK CUSTOM SPACING OK"); } return 0; }
