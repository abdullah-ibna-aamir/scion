/* AppKit lifecycle, geometry, layout, and invalidation regression.
 * Standalone synthetic window. No user documents or persistent settings. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdint.h>

static int failures, checks;
#define CHECK(name, cond) do { ++checks; BOOL ok_ = !!(cond); printf("%s %s\n", ok_ ? "PASS" : "FAIL", name); if (!ok_) ++failures; } while (0)
static BOOL near(CGFloat a, CGFloat b) { return fabs(a-b) < 1.5; }
static BOOL rectNear(NSRect a, NSRect b) {
    return near(a.origin.x,b.origin.x) && near(a.origin.y,b.origin.y) &&
           near(a.size.width,b.size.width) && near(a.size.height,b.size.height);
}
@interface PaintProbe : NSView
@property int layouts;
@property int paints;
@end
@implementation PaintProbe
- (void)layout { self.layouts++; [super layout]; }
- (void)drawRect:(NSRect)dirty {
    self.paints++;
    [[NSColor whiteColor] setFill]; NSRectFill(self.bounds);
    [[NSColor blueColor] setFill]; NSRectFill(NSMakeRect(5,5,35,30));
}
@end
static void spin(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]]; }
int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(110,120,360,240)
             styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
             backing:NSBackingStoreBuffered defer:NO];
        w.releasedWhenClosed = NO;
        w.title = @"Scion Window Geometry Regression";
        CHECK("window-created", w != nil && w.windowNumber > 0);
        NSRect content = [w contentRectForFrameRect:w.frame];
        CHECK("content-initial-size", near(content.size.width,360) && near(content.size.height,240));
        CHECK("frame-content-roundtrip", rectNear([w frameRectForContentRect:content],w.frame));
        CHECK("positive-scale", w.backingScaleFactor > 0);
        NSRect backingSample = NSMakeRect(4,6,120,80);
        CHECK("backing-conversion-roundtrip",rectNear([w convertRectFromBacking:[w convertRectToBacking:backingSample]],backingSample));
        NSRect screenSample = NSMakeRect(12,13,24,25);
        CHECK("screen-conversion-roundtrip",rectNear([w convertRectFromScreen:[w convertRectToScreen:screenSample]],screenSample));
        PaintProbe *root = [[PaintProbe alloc] initWithFrame:NSMakeRect(0,0,360,240)];
        root.autoresizesSubviews = YES;
        w.contentView = root;
        PaintProbe *child = [[PaintProbe alloc] initWithFrame:NSMakeRect(10,20,100,50)];
        child.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [root addSubview:child];
        CHECK("hierarchy-parent", child.superview == root);
        CHECK("hierarchy-window", child.window == w);
        [w makeKeyAndOrderFront:nil]; spin();
        CHECK("visible-after-show",w.isVisible);
        CHECK("window-listed-after-show",[NSApp.windows containsObject:w]);
        NSRect before = [w contentRectForFrameRect:w.frame];
        [w setContentSize:NSMakeSize(440,280)]; spin();
        NSRect after = [w contentRectForFrameRect:w.frame];
        CHECK("resize-content-width",near(after.size.width,440));
        CHECK("resize-content-height",near(after.size.height,280));
        CHECK("resize-keeps-top-edge",near(NSMaxY(before),NSMaxY(after)));
        CHECK("root-follows-content",near(root.frame.size.width,440) && near(root.frame.size.height,280));
        CHECK("child-autoresize-width",near(child.frame.size.width,180));
        CHECK("child-autoresize-height",near(child.frame.size.height,90));
        NSPoint p = NSMakePoint(17,19);
        CHECK("view-coordinate-roundtrip", near([child convertPoint:[child convertPoint:p toView:root] fromView:root].x,p.x) && near([child convertPoint:[child convertPoint:p toView:root] fromView:root].y,p.y));
        root.needsLayout = YES; int beforeLayouts=root.layouts; [root layoutSubtreeIfNeeded];
        CHECK("explicit-layout-invokes-callback",root.layouts > beforeLayouts);
        [w display]; spin(); int beforePaint=child.paints;
        CHECK("initial-paint-callback",beforePaint > 0);
        child.needsDisplay = YES; [w displayIfNeeded]; spin();
        CHECK("redraw-after-invalidation",child.paints > beforePaint);
        [w orderOut:nil]; spin(); CHECK("hidden-after-orderout",!w.isVisible);
        [w orderFront:nil]; spin(); CHECK("visible-after-reopen",w.isVisible);
        [child removeFromSuperview];
        CHECK("removed-view-hierarchy",child.superview == nil && child.window == nil);
        [w close]; spin();
        CHECK("closed-window-not-visible",!w.isVisible);
        CHECK("closed-window-not-listed",![NSApp.windows containsObject:w]);
        printf("WINDOW_LAYOUT_RESULT checks=%d failures=%d\n",checks,failures);
        return failures ? 1 : 0;
    }
}
