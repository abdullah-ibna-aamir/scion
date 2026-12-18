/* Run on the guest, including a cross-thread wake via the Windows host. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>
#include "runloop.h"

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
struct Counts {
    int refs, scheduled, cancelled, fired, mode;
    int entries, exits, waits, wakes, inLoop, sleeping, badOrder;
};
static const void *keep(const void *p) { ++((struct Counts *)p)->refs; return p; }
static void drop(const void *p) { --((struct Counts *)p)->refs; }
static void schedule(void *p, CFRunLoopRef rl, CFRunLoopMode mode) {
    if (rl && mode) ++((struct Counts *)p)->scheduled;
}
static void cancel(void *p, CFRunLoopRef rl, CFRunLoopMode mode) {
    if (rl && mode) ++((struct Counts *)p)->cancelled;
}
static void perform(void *p) {
    struct Counts *counts = p;
    counts->fired++;
    CFRunLoopMode m = CFRunLoopCopyCurrentMode(CFRunLoopGetCurrent());
    if (m && [(NSString *)m isEqualToString:@"custom"]) counts->mode++;
    if (m) CFRelease(m);
}
static void on_timer(CFRunLoopTimerRef timer, void *p) {
    if (++((struct Counts *)p)->fired == 2) CFRunLoopTimerInvalidate(timer);
}
static void on_observer(CFRunLoopObserverRef observer, CFOptionFlags activity, void *p) {
    struct Counts *c = p;
    if (!observer) ++c->badOrder;
    switch (activity) {
        case 0x01: /* entry */
            if (c->inLoop || c->sleeping) ++c->badOrder;
            c->inLoop = 1;
            ++c->entries;
            break;
        case 0x20: /* before waiting */
            if (!c->inLoop || c->sleeping) ++c->badOrder;
            c->sleeping = 1;
            ++c->waits;
            break;
        case 0x40: /* after waiting */
            if (!c->inLoop || !c->sleeping) ++c->badOrder;
            c->sleeping = 0;
            ++c->wakes;
            break;
        case 0x80: /* exit */
            if (!c->inLoop || c->sleeping) ++c->badOrder;
            c->inLoop = 0;
            ++c->exits;
            break;
        default:
            ++c->badOrder;
    }
}
static void *signal_worker(void *source) {
    @autoreleasepool {
        usleep(20000);
        CFRunLoopSourceSignal(source);
    }
    return source;
}
int main(void) {
    struct Counts c = {0};
    @autoreleasepool {
        CFRunLoopRef rl = CFRunLoopGetCurrent();
        CHECK(rl && rl == CFRunLoopGetMain());
        CFRunLoopSourceContext ctx = {.info=&c, .retain=keep, .release=drop,
                                       .schedule=schedule, .cancel=cancel, .perform=perform};
        CFRunLoopSourceRef source = CFRunLoopSourceCreate(NULL, 17, &ctx);
        CHECK(source && c.refs == 1 && CFRunLoopSourceIsValid(source));
        CHECK(CFRunLoopSourceGetOrder(source) == 17);
        CFRunLoopSourceContext other = {0};
        CFRunLoopSourceGetContext(source, &other);
        CHECK(other.info == &c && other.perform == perform);
        CFRunLoopMode custom = (CFRunLoopMode)@"custom";
        CFRunLoopSourceSignal(source);
        CFRunLoopAddSource(rl, source, kCFRunLoopCommonModes);
        CFRunLoopAddSource(rl, source, kCFRunLoopCommonModes);
        CHECK(c.scheduled == 1 && CFRunLoopContainsSource(rl,source,kCFRunLoopCommonModes));
        CFRunLoopRunInMode(custom, 0.002, 1);
        CHECK(c.fired == 0);
        CFRunLoopAddCommonMode(rl, custom);
        CFRunLoopRunInMode(custom, 0.05, 1);
        CHECK(c.fired == 1 && c.mode == 1);
        CFRunLoopSourceSignal(source);
        CFRunLoopSourceSignal(source);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, 1);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.002, 1);
        CHECK(c.fired == 2);
        CFRunLoopRemoveSource(rl, source, kCFRunLoopCommonModes);
        CHECK(c.cancelled == 1 && !CFRunLoopContainsSource(rl,source,kCFRunLoopCommonModes));
        CFRunLoopAddSource(rl, source, kCFRunLoopDefaultMode);
        pthread_t worker;
        CHECK(!pthread_create(&worker, NULL, signal_worker, source));
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 2, 1);
        CHECK(c.fired == 3 && CFAbsoluteTimeGetCurrent() - now < 1.5);
        CHECK(!pthread_join(worker, NULL));
        CFRunLoopSourceInvalidate(source);
        CHECK(c.cancelled == 2 && !CFRunLoopSourceIsValid(source));
        CFRunLoopSourceSignal(source);
        CFRelease(source);
        CHECK(c.refs == 0);
        puts("SOURCE OK: registration, common modes, coalescing, cross-thread wake, invalidation");
        c.fired = 0;
        CFRunLoopObserverContext observerCtx = {.info=&c, .retain=keep, .release=drop};
        CFRunLoopObserverRef observer = CFRunLoopObserverCreate(NULL, 0xe1, 1, 0, on_observer, &observerCtx);
        CHECK(observer && c.refs == 1);
        CFRunLoopAddObserver(rl, observer, custom);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.002, 1);
        CHECK(!c.entries && !c.exits && !c.waits && !c.wakes && !c.badOrder);
        /* Exercise waiting independently. A timer already due may skip waiting. */
        CFRunLoopRunInMode(custom, 0.02, 1);
        CHECK(c.entries == 1 && c.exits == 1 && !c.inLoop && !c.badOrder);
        CHECK(c.waits > 0 && c.waits == c.wakes && !c.sleeping);
        CFRunLoopTimerContext tc = {.info=&c, .retain=keep, .release=drop};
        now = CFAbsoluteTimeGetCurrent();
        CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, now + 10, 0.01, 0, 0, on_timer, &tc);
        CHECK(timer && c.refs == 2 && CFRunLoopTimerDoesRepeat(timer));
        CFRunLoopTimerSetTolerance(timer, 0.002);
        CHECK(CFRunLoopTimerGetTolerance(timer) == 0.002 && CFRunLoopTimerGetInterval(timer) == 0.01);
        CFRunLoopAddTimer(rl, timer, kCFRunLoopCommonModes);
        CFRunLoopTimerSetNextFireDate(timer, now + 0.005);
        CHECK(CFRunLoopTimerGetNextFireDate(timer) == now + 0.005);
        for (int i=0; i<4 && c.fired<2; ++i) CFRunLoopRunInMode(custom, 0.1, 1);
        CHECK(c.fired == 2 && !CFRunLoopTimerIsValid(timer));
        CHECK(c.entries >= 3 && c.entries == c.exits && !c.inLoop && !c.badOrder);
        CHECK(c.waits == c.wakes && !c.sleeping);
        CFRelease(timer);
        CFRunLoopObserverInvalidate(observer);
        CFRunLoopRemoveObserver(rl, observer, custom);
        CFRelease(observer);
        puts("OBSERVER OK: mode filtering, entry/exit ordering and paired wait/wake phases");
        __block int once = 0;
        CFRunLoopTimerRef timer2 = CFRunLoopTimerCreateWithHandler(NULL, 0, 0, 0, 0,
            ^(CFRunLoopTimerRef t) { if (t) ++once; });
        CFRunLoopAddTimer(rl, timer2, kCFRunLoopDefaultMode);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, 1);
        CHECK(once == 1 && !CFRunLoopTimerIsValid(timer2));
        CFRelease(timer2);
    }
    CHECK(c.refs == 0);
    puts("RUNLOOP OK: repeating timer, one-shot timer, observer and context ownership");
    return 0;
}
