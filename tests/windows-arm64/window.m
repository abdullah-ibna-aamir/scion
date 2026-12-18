#import <Cocoa/Cocoa.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/clock_types.h>
#include <time.h>
#include <stdio.h>
#include <stdlib.h>
extern NSString *const NSAccessibilityValueChangedNotification;
extern void NSAccessibilityPostNotification(id element, NSString *name);
@interface SKPaymentQueue : NSObject
+ (instancetype)defaultQueue;
+ (BOOL)canMakePayments;
@property(readonly) NSArray *transactions, *transactionObservers;
- (void)addTransactionObserver:(id)observer;
- (void)removeTransactionObserver:(id)observer;
@end
@interface NSView (TouchTypesTest)
@property NSUInteger allowedTouchTypes;
@end
@interface NSWindow (NavigationTest)
- (NSUInteger)keyViewSelectionDirection;
@end
@interface FocusView : NSView
@property NSUInteger direction;
@end
@implementation FocusView
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder { _direction = self.window.keyViewSelectionDirection; return YES; }
@end
@interface LAContext : NSObject
- (BOOL)canEvaluatePolicy:(NSInteger)policy error:(NSError **)error;
- (void)invalidate;
@end
@interface NSAccessibilityElement : NSObject
@property BOOL accessibilityElement;
+ (instancetype)accessibilityElementWithRole:(NSString *)role frame:(NSRect)frame label:(NSString *)label parent:(id)parent;
@end
extern id NSAccessibilityUnignoredAncestor(id element);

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
    typedef kern_return_t (*GetService)(host_t,clock_id_t,clock_serv_t *);
    typedef kern_return_t (*GetTime)(clock_serv_t,mach_timespec_t *);
    GetService getClock = (GetService)dlsym(RTLD_DEFAULT, "host_get_clock_service");
    GetTime getTime = (GetTime)dlsym(RTLD_DEFAULT, "clock_get_time");
    CHECK(getClock && getTime);
    clock_serv_t continuous = 0, calendar = 0;
    CHECK(getClock(mach_host_self(),-1,&calendar));
    CHECK(!getClock(mach_host_self(),SYSTEM_CLOCK,&continuous));
    CHECK(!getClock(mach_host_self(),CALENDAR_CLOCK,&calendar));
    CHECK(calendar && continuous && continuous != calendar);
    mach_timespec_t now, then;
    CHECK(!getTime(continuous,&then) && then.tv_nsec < 1000000000);
    CHECK(!getTime(calendar,&now) && llabs((long long)time(NULL) - now.tv_sec) < 3);
    CHECK(getTime(MACH_PORT_NULL,&now));
    CHECK(!mach_port_deallocate(mach_task_self(),continuous));
    CHECK(!mach_port_deallocate(mach_task_self(),calendar));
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
        SKPaymentQueue *payments = [SKPaymentQueue defaultQueue];
        CHECK(payments && payments == [SKPaymentQueue defaultQueue] && ![SKPaymentQueue canMakePayments]);
        [payments addTransactionObserver:window];
        [payments addTransactionObserver:window];
        CHECK(!payments.transactions.count && payments.transactionObservers.count == 1);
        [payments removeTransactionObserver:window];
        CHECK(!payments.transactionObservers.count);
        NSView *initialContent = window.contentView;
        NSView *frameView = initialContent.superview;
        CHECK(frameView && !frameView.superview && frameView.window == window);
        CHECK(initialContent.nextResponder == frameView && frameView.nextResponder == window);
        CHECK([frameView.subviews containsObject:initialContent]);
        CHECK([frameView respondsToSelector:@selector(swipeWithEvent:)]);
        CHECK(NSEqualSizes(frameView.bounds.size, initialContent.frame.size));
        NSButton *close = [window standardWindowButton:NSWindowCloseButton];
        NSButton *mini = [window standardWindowButton:NSWindowMiniaturizeButton];
        NSButton *zoom = [window standardWindowButton:NSWindowZoomButton];
        CHECK(close && mini && zoom && close.window == window && zoom.superview == close.superview);
        CHECK(close == [window standardWindowButton:NSWindowCloseButton]);
        CHECK(close.target == window && close.action == @selector(performClose:));
        CHECK(close.enabled && !mini.enabled && !zoom.enabled);
        PaintView *view = [[PaintView alloc] initWithFrame:NSMakeRect(0,0,340,110)];
        view.allowedTouchTypes = 3;
        CHECK(view.allowedTouchTypes == 3 && view.acceptsTouchEvents);
        view.allowedTouchTypes = 0;
        CHECK(!view.acceptsTouchEvents);
        NSAccessibilityElement *ax = [NSAccessibilityElement accessibilityElementWithRole:@"AXGroup"
            frame:view.frame label:@"Test" parent:view];
        CHECK(NSAccessibilityUnignoredAncestor(ax) == ax);
        ax.accessibilityElement = NO;
        CHECK(NSAccessibilityUnignoredAncestor(ax) == view);
        LAContext *local = [LAContext new];
        NSError *error = nil;
        CHECK(![local canEvaluatePolicy:1 error:&error] && error.code == -6);
        [local invalidate];
        CHECK(![local canEvaluatePolicy:1 error:&error] && error.code == -10);
        window.contentView = view;
        CHECK(view.superview == frameView && [frameView.subviews containsObject:view]);
        CHECK(!initialContent.superview && !initialContent.window && !initialContent.nextResponder);
        CHECK([NSAccessibilityValueChangedNotification isEqual:@"AXValueChanged"]);
        NSAccessibilityPostNotification(view, NSAccessibilityValueChangedNotification);
        FocusView *first = [[FocusView alloc] initWithFrame:NSMakeRect(0,0,1,1)];
        FocusView *second = [[FocusView alloc] initWithFrame:NSMakeRect(0,0,1,1)];
        [view addSubview:first]; [view addSubview:second];
        first.nextKeyView = second;
        CHECK([window makeFirstResponder:first]);
        [window selectNextKeyView:nil];
        CHECK(window.firstResponder == second && second.direction == 1);
        [window selectPreviousKeyView:nil];
        CHECK(window.firstResponder == first && first.direction == 2);
        CHECK(window.keyViewSelectionDirection == 0);
        CHECK([window makeFirstResponder:window]);
        [first removeFromSuperview]; [second removeFromSuperview];
        [window makeKeyAndOrderFront:nil];
        [NSTimer scheduledTimerWithTimeInterval:argc > 1 ? 12.0 : 1.5
              target:view selector:@selector(finished:) userInfo:nil repeats:NO];
        [NSApp run];
    }
    return 10;
}
