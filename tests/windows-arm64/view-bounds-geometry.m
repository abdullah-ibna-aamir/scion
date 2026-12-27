/* Synthetic view tree sharing an unordered window; no application bundle or host input. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface GeometryFlippedView : NSView @end
@implementation GeometryFlippedView
- (BOOL)isFlipped { return YES; }
@end

static int near_value(CGFloat a, CGFloat b) { return fabs(a-b) < 1e-9; }
static int point_is(NSPoint p, CGFloat x, CGFloat y) { return near_value(p.x,x) && near_value(p.y,y); }
static int size_is(NSSize s, CGFloat w, CGFloat h) { return near_value(s.width,w) && near_value(s.height,h); }
static int rect_is(NSRect r, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    return point_is(r.origin,x,y) && size_is(r.size,w,h);
}
#define CHECK(name, expr) do { if (!(expr)) { fprintf(stderr, "FAIL: %s\n",name); return 1; } \
    puts("PASS: " name); } while (0)

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,800,600)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    [window setReleasedWhenClosed:NO];
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0,0,800,600)];
    NSView *flip = [[GeometryFlippedView alloc] initWithFrame:NSMakeRect(10,20,120,80)];
    NSView *leaf = [[NSView alloc] initWithFrame:NSMakeRect(13,27,20,40)];
    NSView *sibling = [[NSView alloc] initWithFrame:NSMakeRect(100,0,40,40)];
    [window.contentView addSubview:root];
    [root addSubview:flip]; [flip addSubview:leaf]; [root addSubview:sibling];
    [flip setBounds:NSMakeRect(3,7,60,160)];
    [sibling setBounds:NSMakeRect(0,0,80,80)];
    NSPoint local = NSMakePoint(2,5);
    NSPoint rootPoint = [leaf convertPoint:local toView:root];
    CHECK("flipped and independently scaled axes", point_is([flip convertPoint:NSMakePoint(13,27) toView:root],30,90));
    CHECK("nested opposing flips to parent space", point_is(rootPoint,34,72.5));
    CHECK("nested inverse point", point_is([leaf convertPoint:rootPoint fromView:root],2,5));
    CHECK("cross-sibling point", point_is([leaf convertPoint:local toView:sibling],-132,145));
    CHECK("inverse selector equivalence", point_is([sibling convertPoint:local fromView:leaf],-132,145));
    CHECK("nil base-space round trip", point_is([leaf convertPoint:[leaf convertPoint:local toView:nil] fromView:nil],2,5));
    CHECK("absolute scaled size", size_is([flip convertSize:NSMakeSize(-4,6) toView:root],8,3));
    CHECK("inverse scaled size", size_is([flip convertSize:NSMakeSize(8,3) fromView:root],4,6));
    CHECK("cross-sibling size", size_is([flip convertSize:NSMakeSize(4,6) toView:sibling],16,6));
    CHECK("same-view size has no direction", size_is([flip convertSize:NSMakeSize(-4,-6) toView:flip],4,6));
    CHECK("flipped rect normalised", rect_is([flip convertRect:NSMakeRect(13,27,4,6) toView:root],30,87,8,3));
    CHECK("nested rect mapped by extrema", rect_is([leaf convertRect:NSMakeRect(2,5,4,6) toView:root],34,72.5,8,3));
    CHECK("rect inverse", rect_is([leaf convertRect:NSMakeRect(34,72.5,8,3) fromView:root],2,5,4,6));
    CHECK("visually scaled child hit", [root hitTest:NSMakePoint(34,72.5)] == leaf);
    [leaf setHidden:YES];
    CHECK("hidden child is not hit", [root hitTest:NSMakePoint(34,72.5)] == flip);
    [leaf setHidden:NO];
    CHECK("point outside parent", [root hitTest:NSMakePoint(810,610)] == nil);
    [root setFrameOrigin:NSMakePoint(1e18,1e18)];
    CHECK("sibling conversion unaffected by distant root origin", point_is([leaf convertPoint:local toView:sibling],-132,145));
    CHECK("same-view point unaffected by distant root origin", point_is([leaf convertPoint:local fromView:leaf],2,5));
    CHECK("size does not involve translated coordinates", size_is([leaf convertSize:NSMakeSize(.25,.5) toView:nil],.5,.25));
    [sibling release]; [leaf release]; [flip release]; [root release];
    [window close]; [window release];
    puts("VIEW BOUNDS GEOMETRY OK"); return 0;
} }
