/* Exercise an application-driven AppKit pump without a window or user input. */
#import <Cocoa/Cocoa.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <unistd.h>

extern CFTypeRef CFRunLoopObserverCreateWithHandler(CFAllocatorRef, unsigned long, Boolean, long,
                                                    void (^)(CFTypeRef, unsigned long));
extern void CFRunLoopAddObserver(CFRunLoopRef, CFTypeRef, CFStringRef);
extern void CFRunLoopRemoveObserver(CFRunLoopRef, CFTypeRef, CFStringRef);
enum { Entry = 1, Timers = 2, Sources = 4, BeforeWait = 32, AfterWait = 64, Exit = 128 };
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

@interface NSRunLoop (PerformTests)
- (void)performSelector:(SEL)s target:(id)t argument:(id)a order:(NSUInteger)n modes:(NSArray *)m;
- (void)cancelPerformSelector:(SEL)s target:(id)t argument:(id)a;
- (void)cancelPerformSelectorsWithTarget:(id)t;
@end
@interface NSObject (DelayedPerformTests)
- (void)performSelector:(SEL)s withObject:(id)o afterDelay:(NSTimeInterval)d inModes:(NSArray *)m;
+ (void)cancelPreviousPerformRequestsWithTarget:(id)t selector:(SEL)s object:(id)o;
@end

static int digits, destroyed;
@interface PerformProbe : NSObject
@end
@implementation PerformProbe
- (void)dealloc { ++destroyed; }
- (void)record:(NSNumber *)n { digits = digits * 10 + n.intValue; }
- (void)cancelNext:(NSNumber *)n {
    [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(record:) target:self argument:n];
}
- (void)nested:(NSNumber *)n {
    [self record:n];
    if (digits == n.intValue) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, 1);
}
@end

static int testPerforms(NSRunLoop *loop, NSString *mode) {
    CFRunLoopMode custom = (__bridge CFStringRef)mode;
    PerformProbe *p = [PerformProbe new], *other = [PerformProbe new];
    SEL record = @selector(record:);
    [loop performSelector:record target:p argument:@3 order:30 modes:@[mode]];
    [loop performSelector:record target:p argument:@1 order:10 modes:@[mode]];
    [loop performSelector:record target:p argument:@2 order:10 modes:@[mode]];
    [loop performSelector:record target:p argument:@9 order:40 modes:@[mode]];
    [loop performSelector:@selector(cancelNext:) target:p argument:@9 order:20 modes:@[mode]];
    [loop performSelector:record target:other argument:@8 order:5 modes:@[mode]];
    [loop cancelPerformSelectorsWithTarget:other];
    [loop performSelector:record target:p argument:@7 order:1 modes:@[mode]];
    [loop cancelPerformSelector:record target:p argument:@7];
    CHECK(!digits);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, 1);
    CHECK(!digits);
    CHECK(CFRunLoopRunInMode(custom, 0, 1) == 4 && digits == 123);

    // Selective cancellation leaves immediate requests and unrelated timers intact.
    [loop performSelector:record target:p argument:@4 order:1 modes:@[mode]];
    [p performSelector:record withObject:@4 afterDelay:0 inModes:@[mode]];
    [p performSelector:record withObject:@5 afterDelay:0 inModes:@[mode, NSDefaultRunLoopMode]];
    [NSObject cancelPreviousPerformRequestsWithTarget:p selector:record object:@4];
    [other performSelector:record withObject:@8 afterDelay:0];
    [other performSelector:record withObject:@9 afterDelay:0 inModes:@[mode]];
    [NSObject cancelPreviousPerformRequestsWithTarget:other];
    CFRunLoopRunInMode(custom, 0, 1);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, 1);
    CHECK(digits == 12345);
    digits = 0;
    [p performSelector:@selector(nested:) withObject:@6 afterDelay:0];
    CFRunLoopRunInMode(custom, 0, 1);
    CHECK(!digits);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, 1);
    CHECK(digits == 6);

    // Cancelling must release both target and argument without waiting for a tick.
    int before = destroyed;
    @autoreleasepool {
        PerformProbe *t = [PerformProbe new];
        [t performSelector:record withObject:[PerformProbe new] afterDelay:3600];
        [NSObject cancelPreviousPerformRequestsWithTarget:t];
    }
    CHECK(destroyed == before + 2);
    return 0;
}

static NSEvent *event(NSInteger n) {
    return [NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:[NSGraphicsContext currentContext] subtype:0 data1:n data2:0];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRunLoop *loop = [NSRunLoop mainRunLoop];
        CFRunLoopRef cf = CFRunLoopGetCurrent();
        NSString *mode = @"ScionEventPumpTest";
        __block unsigned entries = 0, exits = 0, waits = 0, wakes = 0, seen = 0, errors = 0;
        CFTypeRef observer = CFRunLoopObserverCreateWithHandler(NULL, 0xff, 1, 0, ^(CFTypeRef observer, unsigned long phase) {
            if (![loop.currentMode isEqualToString:mode]) ++errors;
            seen |= phase;
            if (phase == Entry) ++entries;
            if (phase == Exit) ++exits;
            if (phase == BeforeWait) {
                if (waits != wakes) ++errors;
                if (++waits == 1) {
                    /* A nested nonblocking poll must restore the caller's mode. */
                    [NSApp nextEventMatchingMask:NSEventMaskApplicationDefined untilDate:[NSDate distantPast]
                                          inMode:NSDefaultRunLoopMode dequeue:NO];
                    if (![loop.currentMode isEqualToString:mode]) ++errors;
                    dispatch_async(dispatch_get_global_queue(0, 0), ^{
                        for (int i = 0; i < 500 && !CFRunLoopIsWaiting(cf); ++i) usleep(1000);
                        BOOL waited = CFRunLoopIsWaiting(cf);
                        [loop performBlock:^{
                            if (!waited || CFRunLoopIsWaiting(cf)) ++errors;
                            [NSApp postEvent:event(73) atStart:NO];
                        }];
                    });
                }
            }
            if (phase == AfterWait && ++wakes != waits) ++errors;
        });
        CHECK(observer);
        CFRunLoopAddObserver(cf, observer, (__bridge CFStringRef)mode);
        NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskApplicationDefined
            untilDate:[NSDate dateWithTimeIntervalSinceNow:2] inMode:mode dequeue:NO];
        CFRunLoopRemoveObserver(cf, observer, (__bridge CFStringRef)mode);
        CFRelease(observer);
        CHECK(e && e.data1 == 73 && !errors);
        CHECK(entries == 1 && exits == 1 && waits && waits == wakes);
        CHECK(seen == (Entry | Timers | Sources | BeforeWait | AfterWait | Exit));
        CHECK(!loop.currentMode && !CFRunLoopIsWaiting(cf));
        CHECK([NSApp nextEventMatchingMask:NSEventMaskApplicationDefined untilDate:[NSDate distantPast]
                                    inMode:mode dequeue:YES] == e);
        CHECK(![NSApp nextEventMatchingMask:NSEventMaskApplicationDefined untilDate:[NSDate distantPast]
                                     inMode:mode dequeue:YES]);
        /* A completed nonblocking poll must stop reporting work once the
         * queue drains. Stop requests end this invocation only. */
        CFRunLoopMode custom = (__bridge CFStringRef)mode;
        int status = 4;
        for (int i = 0; i < 8 && status == 4; ++i) status = CFRunLoopRunInMode(custom, 0, 1);
        CHECK(status == 3); /* timed out */
        [loop performBlock:^{ CFRunLoopStop(cf); }];
        CHECK(CFRunLoopRunInMode(custom, 1, 0) == 2); /* stopped */
        CHECK(CFRunLoopRunInMode(custom, 0, 1) == 3);
        CHECK(!testPerforms(loop, mode));
        puts("EVENT PUMP OK");
    }
    return 0;
}
