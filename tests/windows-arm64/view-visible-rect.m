/* Pure NSView model fixture: no NSWindow, rendering or external app. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>

@interface VisibleFlippedView : NSView @end
@implementation VisibleFlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface VisibleOpaqueView : NSView @end
@implementation VisibleOpaqueView
- (BOOL)isOpaque { return YES; }
@end

static BOOL sameRect(NSRect a, NSRect b) {
    return fabs(a.origin.x-b.origin.x) < 1e-8 && fabs(a.origin.y-b.origin.y) < 1e-8 &&
           fabs(a.size.width-b.size.width) < 1e-8 && fabs(a.size.height-b.size.height) < 1e-8;
}
#define RECT(label,view,rx,ry,rw,rh) do { \
    NSRect got = (view).visibleRect, expected = NSMakeRect(rx,ry,rw,rh); \
    if (!sameRect(got, expected)) { \
        fprintf(stderr,"FAIL: %s got %g,%g %gx%g expected %g,%g %gx%g\n",label, \
           got.origin.x,got.origin.y,got.size.width,got.size.height, \
           expected.origin.x,expected.origin.y,expected.size.width,expected.size.height); return 1; \
    } puts("PASS: " label); \
} while (0)

static NSView *makeView(NSRect r) { return [[[NSView alloc] initWithFrame:r] autorelease]; }

int main(void) { @autoreleasepool {
    /* Detached views are geometrically visible; window membership does not
     * participate. A view's exposed rectangle is in its own coordinate space. */
    NSView *root = makeView(NSMakeRect(20,30,100,100));
    root.bounds = NSMakeRect(10,20,100,100);
    RECT("detached root uses own nonzero bounds origin",root,10,20,100,100);
    root.bounds = NSMakeRect(0,0,100,100);

    NSView *middle = makeView(NSMakeRect(70,60,60,50));
    [root addSubview:middle];
    RECT("partly outside parent clips in child coordinates",middle,0,0,30,40);
    NSView *child = makeView(NSMakeRect(10,20,30,40));
    [middle addSubview:child];
    RECT("nested child intersects both ancestor clips",child,0,0,20,20);

    NSView *cover = [[[VisibleOpaqueView alloc] initWithFrame:NSMakeRect(0,0,100,100)] autorelease];
    [root addSubview:cover];
    RECT("opaque sibling overlap does not subtract visibility",child,0,0,20,20);

    [root setBoundsOrigin:NSMakePoint(20,10)];
    RECT("changed ancestor origin updates middle clip",middle,0,0,50,50);
    RECT("changed ancestor origin updates nested clip",child,0,0,30,30);
    [root setBoundsOrigin:NSMakePoint(0,0)];
    RECT("restoring ancestor origin restores initial clip",child,0,0,20,20);

    middle.hidden = YES;
    RECT("hidden immediate ancestor means zero rect",child,0,0,0,0);
    middle.hidden = NO;
    root.hidden = YES;
    RECT("hidden grandparent means zero rect",child,0,0,0,0);
    root.hidden = NO;
    child.hidden = YES;
    RECT("hidden view means zero rect",child,0,0,0,0);
    child.hidden = NO;
    RECT("revealing ancestor and view recomputes visible rect",child,0,0,20,20);

    NSView *outside = makeView(NSMakeRect(140,10,20,20));
    [root addSubview:outside];
    RECT("fully outside parent means zero rect",outside,0,0,0,0);
    [outside setFrameOrigin:NSMakePoint(100,10)];
    RECT("touching clip edge without area means zero",outside,0,0,0,0);

    NSView *collapsed = makeView(NSMakeRect(0,0,0,20));
    collapsed.bounds = NSMakeRect(5,6,20,20);
    [root addSubview:collapsed];
    RECT("collapsed frame with nonempty bounds means zero",collapsed,0,0,0,0);
    NSView *collapsedChild = makeView(NSMakeRect(5,6,5,5));
    [collapsed addSubview:collapsedChild];
    RECT("collapsed ancestor means zero rect",collapsedChild,0,0,0,0);

    /* Different scale factors and flipped axes must be mapped using each
     * view's own frame/bounds. The expected rectangles are hand-computed. */
    NSView *scaledRoot = makeView(NSMakeRect(200,300,100,100));
    scaledRoot.bounds = NSMakeRect(10,20,100,80);
    NSView *flipped = [[[VisibleFlippedView alloc] initWithFrame:NSMakeRect(80,70,60,60)] autorelease];
    flipped.bounds = NSMakeRect(5,10,30,20);
    [scaledRoot addSubview:flipped];
    RECT("nonuniform scale and flipped axis with local origin",flipped,5,20,15,10);

    NSView *nested = makeView(NSMakeRect(15,15,12,12));
    nested.bounds = NSMakeRect(2,4,6,6);
    [flipped addSubview:nested];
    RECT("mixed flip nested scales and fractional clipping",nested,2,4,2.5,3.5);

    scaledRoot.bounds = NSMakeRect(10,20,0,80);
    RECT("empty ancestor bounds means zero rect",nested,0,0,0,0);
    [nested removeFromSuperview];
    RECT("detaching restores child's unclipped own bounds",nested,2,4,6,6);

    puts("VIEW VISIBLE RECT OK");
    return 0;
} }
