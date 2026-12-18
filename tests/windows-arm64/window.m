#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <stdlib.h>

static int paints;
static NSWindow *window;
@interface PaintView : NSView
@end
@implementation PaintView
- (void)drawRect:(NSRect)dirty {
    [[NSColor whiteColor] setFill];
    NSRectFill(self.bounds);
    [[NSColor colorWithRed:0.04 green:0.46 blue:0.51 alpha:1.0] setFill];
    NSRectFill(NSMakeRect(0, 0, 12, 110));
    [@"Scion  /  Windows ARM64" drawAtPoint:NSMakePoint(32, 63)
        withAttributes:@{NSFontAttributeName:[NSFont boldSystemFontOfSize:18]}];
    [@"Drawing with macOS AppKit" drawAtPoint:NSMakePoint(32, 30)
        withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:14]}];
    paints++;
}
- (void)finished:(NSTimer *)timer {
    printf("APPKIT %s paints=%d\n",paints ? "OK" : "FAIL", paints);
    fflush(stdout);
    exit(paints ? 0 : 9);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(100, 100, 340, 110);
        window = [[NSWindow alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
            backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Scion AppKit test";
        PaintView *view = [[PaintView alloc] initWithFrame:NSMakeRect(0,0,340,110)];
        window.contentView = view;
        [window makeKeyAndOrderFront:nil];
        [NSTimer scheduledTimerWithTimeInterval:argc > 1 ? 12.0 : 1.5
              target:view selector:@selector(finished:) userInfo:nil repeats:NO];
        [NSApp run];
    }
    return 10;
}
