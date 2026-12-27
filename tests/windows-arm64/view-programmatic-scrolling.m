/* Public programmatic NSView/NSClipView geometry. No window, app bundle or input. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface ScrollFixtureFlippedView : NSView @end
@implementation ScrollFixtureFlippedView
- (BOOL)isFlipped { return YES; }
@end

/* A clip-view subclass can decline a programmatic scroll. The boolean
 * result from the caller must describe the view's actual position. */
@interface ScrollFixtureFixedClip : NSClipView @end
@implementation ScrollFixtureFixedClip
- (void)scrollToPoint:(NSPoint)p { (void)p; }
@end

static BOOL eq(CGFloat a, CGFloat b) { return fabs(a-b) < 1e-8; }
static BOOL point(NSPoint p, CGFloat x, CGFloat y) { return eq(p.x,x) && eq(p.y,y); }
static BOOL at(NSClipView *c, CGFloat x, CGFloat y) { return point(c.bounds.origin,x,y); }
static BOOL box(NSRect r, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    return point(r.origin,x,y) && eq(r.size.width,w) && eq(r.size.height,h);
}
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while (0)

int main(void) { @autoreleasepool {
    NSScrollView *outer = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,100,100)];
    NSClipView *clip = outer.contentView;
    NSView *doc = [[ScrollFixtureFlippedView alloc] initWithFrame:NSMakeRect(20,30,500,500)];
    doc.bounds = NSMakeRect(10,15,250,250);
    outer.documentView = doc;
    [clip scrollToPoint:NSMakePoint(20,30)];
    CHECK("clip baseline uses document frame coordinates", at(clip,20,30));
    [doc scrollPoint:NSMakePoint(120,140)];
    CHECK("scaled and translated document point reaches clip origin", at(clip,240,280));
    CHECK("document visible rectangle corresponding to point", box(outer.documentVisibleRect,120,140,50,50));

    NSView *child = [[NSView alloc] initWithFrame:NSMakeRect(60,80,20,40)];
    child.bounds = NSMakeRect(0,0,10,20);
    [doc addSubview:child];
    [child scrollPoint:NSMakePoint(5,5)];
    CHECK("opposite child flip and nested scales", at(clip,140,220));

    [clip scrollToPoint:NSMakePoint(20,30)];
    CHECK("reveal applies minimal two-axis movement", [doc scrollRectToVisible:NSMakeRect(100,100,10,10)] && at(clip,120,120));
    CHECK("visible region in document units after scrolling", box(outer.documentVisibleRect,60,60,50,50));
    CHECK("repeat reveal is false when already visible", ![doc scrollRectToVisible:NSMakeRect(100,100,10,10)] && at(clip,120,120));
    CHECK("contained rectangle never moves clip", ![doc scrollRectToVisible:NSMakeRect(65,65,5,5)] && at(clip,120,120));
    CHECK("preceding rectangle moves to nearest start", [doc scrollRectToVisible:NSMakeRect(40,35,10,5)] && at(clip,80,70));
    CHECK("horizontal-only reveal leaves vertical origin alone", [doc scrollRectToVisible:NSMakeRect(120,40,10,5)] && at(clip,160,70));

    [clip scrollToPoint:NSMakePoint(20,30)];
    CHECK("nested flipped child rectangle converted before reveal", [child scrollRectToVisible:NSMakeRect(2,4,4,6)] && at(clip,44,124));
    CHECK("nested child repeat remains stationary", ![child scrollRectToVisible:NSMakeRect(2,4,4,6)] && at(clip,44,124));
    CHECK("oversized visible interval does not jump", ![doc scrollRectToVisible:NSMakeRect(10,15,250,250)] && at(clip,44,124));
    [clip scrollToPoint:NSMakePoint(20,30)];
    CHECK("oversized interval moves to nearest maximal-visible origin", [doc scrollRectToVisible:NSMakeRect(100,30,100,10)] && at(clip,200,30));
    CHECK("oversized reveal does not oscillate", ![doc scrollRectToVisible:NSMakeRect(100,30,100,10)] && at(clip,200,30));

    CHECK("distant requested rectangle clamps to document end", [doc scrollRectToVisible:NSMakeRect(300,300,10,10)] && at(clip,420,430));
    CHECK("repeat clamped reveal means no actual movement", ![doc scrollRectToVisible:NSMakeRect(300,300,10,10)] && at(clip,420,430));
    [doc scrollPoint:NSMakePoint(-50,-40)];
    CHECK("point beyond beginning clamps to document start", at(clip,20,30));

    NSScrollView *nested = [[NSScrollView alloc] initWithFrame:NSMakeRect(150,150,100,80)];
    NSView *innerDoc = [[ScrollFixtureFlippedView alloc] initWithFrame:NSMakeRect(0,0,400,300)];
    nested.documentView = innerDoc; [doc addSubview:nested];
    [innerDoc scrollPoint:NSMakePoint(50,60)];
    CHECK("closest clip is used in nested scrolling", at(nested.contentView,50,60) && at(clip,20,30));
    CHECK("inner reveal leaves outer viewport stationary", [innerDoc scrollRectToVisible:NSMakeRect(140,130,20,20)] &&
          at(nested.contentView,60,70) && at(clip,20,30));

    NSView *unflipped = [[NSView alloc] initWithFrame:NSMakeRect(30,40,300,400)];
    unflipped.bounds = NSMakeRect(5,10,100,200);
    outer.documentView = unflipped;
    [clip scrollToPoint:NSMakePoint(30,40)];
    [unflipped scrollPoint:NSMakePoint(25,70)];
    CHECK("unflipped document and nonuniform scale", at(clip,90,320));
    CHECK("unflipped document visible rect has normalized extrema", box(outer.documentVisibleRect,25,20,100.0/3.0,50));
    [clip scrollToPoint:NSMakePoint(30,40)];
    CHECK("flipped conversion chooses correct rectangle extrema", [unflipped scrollRectToVisible:NSMakeRect(25,70,10,5)] && at(clip,30,220));
    CHECK("same unflipped reveal returns false", ![unflipped scrollRectToVisible:NSMakeRect(25,70,10,5)] && at(clip,30,220));

    NSView *small = [[ScrollFixtureFlippedView alloc] initWithFrame:NSMakeRect(8,9,20,30)];
    outer.documentView = small; [clip scrollToPoint:NSMakePoint(8,9)];
    CHECK("document smaller than viewport cannot move", ![small scrollRectToVisible:NSMakeRect(100,100,5,5)] && at(clip,8,9));
    ScrollFixtureFixedClip *fixed = [[ScrollFixtureFixedClip alloc] initWithFrame:NSMakeRect(0,0,100,100)];
    NSView *fixedDoc = [[ScrollFixtureFlippedView alloc] initWithFrame:NSMakeRect(0,0,400,400)];
    fixed.documentView = fixedDoc;
    CHECK("custom clip refusing requested position returns false", ![fixedDoc scrollRectToVisible:NSMakeRect(250,250,10,10)] && at(fixed,0,0));
    outer.documentView = nil;
    CHECK("unattached scroll request is false", ![small scrollRectToVisible:NSMakeRect(1,1,10,10)]);
    [small scrollPoint:NSMakePoint(10,10)];
    CHECK("unattached point scroll does not change local bounds", point(small.bounds.origin,0,0));

    [fixedDoc release]; [fixed release]; [small release]; [unflipped release];
    [innerDoc release]; [nested release]; [child release]; [doc release]; [outer release];
    puts("PROGRAMMATIC SCROLL GEOMETRY OK"); return 0;
} }
