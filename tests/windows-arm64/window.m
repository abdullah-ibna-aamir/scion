#import <Cocoa/Cocoa.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

/* Private interfaces implemented by Scion for guest AppKit clients. */
@interface _NSServiceEntry : NSObject
@property(copy) NSString *title;
@property(retain) id target;
@property(assign) SEL action;
@end
@interface _NSServicesMenuUpdater : NSObject
- (void)populateMenu:(NSMenu *)menu withServiceEntries:(NSArray *)entries forDisplay:(BOOL)display;
@end
typedef void (*DisplayCallback)(CGDirectDisplayID, uint32_t, void *);
extern CGError CGDisplayRegisterReconfigurationCallback(DisplayCallback, void *);
extern CGError CGDisplayRemoveReconfigurationCallback(DisplayCallback, void *);
extern CGColorSpaceRef CGDisplayCopyColorSpace(CGDirectDisplayID);
extern void mw_display_callbacks(unsigned, unsigned);
static void displayChanged(CGDirectDisplayID display, uint32_t flags, void *ctx) {
    if (display == 1 && flags == 8) ++*(int *)ctx;
}

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
static int checkAppKit(void) {
    UTType *jpeg = [UTType typeWithMIMEType:@"IMAGE/JPEG"];
    CHECK([jpeg isEqual:UTTypeJPEG] && [jpeg conformsToType:UTTypeImage] && [jpeg conformsToType:UTTypeData]);
    CHECK([jpeg.tags[UTTagClassFilenameExtension] containsObject:@"jpg"]);
    CHECK([[[UTType typeWithFilenameExtension:@"HTM"] preferredMIMEType] isEqual:@"text/html"]);
    CHECK([UTTypeSVG conformsToType:UTTypeContent] && ![UTTypePNG conformsToType:UTTypeHTML]);
    CHECK(![UTType typeWithMIMEType:@"image/jpeg" conformingToType:UTTypeHTML]);
    CHECK(![UTType typeWithMIMEType:@"application/x-scion-unknown"]);
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Services"];
    _NSServicesMenuUpdater *updater = [_NSServicesMenuUpdater new];
    _NSServiceEntry *active = [_NSServiceEntry new], *inactive = [_NSServiceEntry new];
    active.title = @"Open"; active.target = NSApp; active.action = @selector(unhide:);
    inactive.title = @"Unavailable";
    [updater populateMenu:menu withServiceEntries:@[active, @"skip", [_NSServiceEntry new], inactive] forDisplay:YES];
    CHECK(menu.numberOfItems == 2);
    NSMenuItem *item = [menu itemAtIndex:0];
    CHECK([item.title isEqualToString:@"Open"] && item.enabled && item.representedObject == active);
    CHECK(item.target == NSApp && item.action == active.action && ![menu itemAtIndex:1].enabled);
    [updater populateMenu:menu withServiceEntries:nil forDisplay:NO];
    CHECK(menu.numberOfItems == 0);

    CGDirectDisplayID display = CGMainDisplayID();
    CHECK(display && [NSScreen mainScreen].colorSpace == [NSColorSpace sRGBColorSpace]);
    CGColorSpaceRef color = CGDisplayCopyColorSpace(display);
    CHECK(color && CGColorSpaceGetNumberOfComponents(color) == 3);
    CGColorSpaceRelease(color);
    /* Only the fixture's guest callback list is exercised. No monitor settings change. */
    int calls = 0, other = 0;
    CHECK(CGDisplayRegisterReconfigurationCallback(displayChanged, &calls) == kCGErrorSuccess);
    CHECK(CGDisplayRemoveReconfigurationCallback(displayChanged, &other) != kCGErrorSuccess);
    mw_display_callbacks(1, 1);
    CHECK(CGDisplayRemoveReconfigurationCallback(displayChanged, &calls) == kCGErrorSuccess);
    mw_display_callbacks(1, 1);
    CHECK(calls == 1);
    double (*rotation)(CGDirectDisplayID) = dlsym(RTLD_DEFAULT, "CGDisplayRotation");
    int (*builtIn)(CGDirectDisplayID) = dlsym(RTLD_DEFAULT, "CGDisplayIsBuiltin");
    CHECK(rotation && builtIn);
    double angle = rotation(display);
    int internal = builtIn(display);
    CHECK(angle == 0 || angle == 90 || angle == 180 || angle == 270);
    CHECK(internal == 0 || internal == 1);
    printf("SERVICES AND DISPLAY OK rotation=%.0f built-in=%d\n", angle, internal);
    return 0;
}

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
        if (checkAppKit()) return 8;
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
