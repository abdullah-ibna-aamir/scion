/* Darwin power notifications delivered by a scheduled CFRunLoop source.
 * Only the host bridge touches Windows power APIs. No guest code runs on
 * the foreign system callback thread, and sleep never waits on this app. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include "power.h"
#include "../../src/hostcalls.h"
extern int64_t _scion_stats(struct dstats *);

/* A power-source change differs from a system sleep event. Sample the
 * same host state as AppKit's IOPSCopyPowerSourcesInfo in scheduled modes.
 * The CF source owns its context and cancels the sampler on removal. */
@interface SCBatteryWatch : NSObject {
@public
    CFRunLoopSourceRef source;
    void (*callback)(void *);
    void *context;
    NSMutableArray *samplers;
    int percent, charging, ac;
    BOOL initialized;
}
@end
@implementation SCBatteryWatch
- (void)dealloc { [samplers release]; [super dealloc]; }
- (void)sample:(NSTimer *)timer {
    struct dstats stats = {0};
    if (_scion_stats(&stats) != 0) return;
    @synchronized (self) {
        if (timer && !timer.isValid) return;
        BOOL changed = initialized && (percent != stats.bat_percent ||
                       charging != stats.bat_charging || ac != stats.bat_ac);
        percent = stats.bat_percent;
        charging = stats.bat_charging;
        ac = stats.bat_ac;
        initialized = YES;
        if (changed) CFRunLoopSourceSignal(source);
    }
}
@end
static void batterySchedule(void *info, CFRunLoopRef loop, CFRunLoopMode mode) {
    SCBatteryWatch *watch = (id)info;
    NSTimer *timer = [NSTimer timerWithTimeInterval:2.0 target:watch selector:@selector(sample:)
                                          userInfo:@[(id)loop,(id)mode] repeats:YES];
    @synchronized (watch) {
        [watch->samplers addObject:timer];
        [(NSRunLoop *)loop addTimer:timer forMode:(NSString *)mode];
    }
}
static void batteryCancel(void *info, CFRunLoopRef loop, CFRunLoopMode mode) {
    SCBatteryWatch *watch = (id)info;
    @synchronized (watch) {
        for (NSUInteger i = 0; i < watch->samplers.count; i++) {
            NSTimer *timer = watch->samplers[i];
            NSArray *key = timer.userInfo;
            if (key[0] == (id)loop && [key[1] isEqual:(id)mode]) {
                [timer invalidate];
                [watch->samplers removeObjectAtIndex:i];
                break;
            }
        }
    }
}
static void batteryChanged(void *info) {
    SCBatteryWatch *watch = (id)info;
    watch->callback(watch->context);
}
static const void *batteryRetain(const void *info) { return [(id)info retain]; }
static void batteryRelease(const void *info) { [(id)info release]; }
CFRunLoopSourceRef IOPSNotificationCreateRunLoopSource(void (*callback)(void *), void *context) {
    if (!callback) return NULL;
    SCBatteryWatch *watch = [SCBatteryWatch new];
    watch->callback = callback;
    watch->context = context;
    watch->samplers = [NSMutableArray new];
    [watch sample:nil];
    CFRunLoopSourceContext ctx = {0};
    ctx.info = watch;
    ctx.perform = batteryChanged;
    ctx.retain = batteryRetain;
    ctx.release = batteryRelease;
    ctx.schedule = batterySchedule;
    ctx.cancel = batteryCancel;
    CFRunLoopSourceRef source = watch->source = CFRunLoopSourceCreate(NULL, 0, &ctx);
    [watch release];
    return source;
}

extern uint64_t scion_power_open(void) __attribute__((weak_import));
extern int scion_power_wait(uint64_t) __attribute__((weak_import));
extern void scion_power_close(uint64_t) __attribute__((weak_import));

enum { BadArgument = (int)0xe00002c2, NotFound = (int)0xe00002f0, QueueSize = 16 };
@interface SCWinPowerPort : NSObject {
@public
    SCWinPowerPort *next;
    void *queue;
    uint64_t subscription;
    uint32_t root, notifier;
    IOServiceInterestCallback callback;
    void *refcon;
    CFRunLoopSourceRef source;
    pthread_t worker, delivering;
    unsigned first, count;
    int events[QueueSize];
    intptr_t pending;
    BOOL closed, stopped, ended;
}
@end
@implementation SCWinPowerPort
@end

static SCWinPowerPort *ports;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static uint32_t nextHandle = 0x53000000;
static uint32_t nextToken;
static const void *keep(const void *p) { return [(id)p retain]; }
static void drop(const void *p) { [(id)p release]; }

/* A coalesced source signal must still deliver both a sleep and a wake.
 * The source retains the port while the callback runs, even when that
 * callback deregisters and destroys its own notification port. */
static void deliver(void *info) {
    SCWinPowerPort *p = info;
    pthread_mutex_lock(&lock);
    if (p->delivering) { pthread_mutex_unlock(&lock); return; }
    p->delivering = pthread_self();
    while (!p->closed && p->count) {
        int event = p->events[p->first];
        p->first = (p->first + 1) % QueueSize;
        --p->count;
        pthread_cond_broadcast(&changed);
        if (event == 1 && ++nextToken == 0) ++nextToken;
        p->pending = event == 1 ? nextToken : 0;
        void *token = (void *)p->pending;
        pthread_mutex_unlock(&lock);
        p->callback(p->refcon, p->root,
                    event == 1 ? kIOMessageSystemWillSleep : kIOMessageSystemHasPoweredOn, token);
        pthread_mutex_lock(&lock);
    }
    p->delivering = NULL;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&lock);
}

/* Host wait blocks without polling. Closing a subscription unblocks the
 * wait, including when a close races the very first wait on this thread. */
static void *watch(void *info) {
    SCWinPowerPort *p = info;
    for (;;) {
        int event = scion_power_wait(p->subscription);
        pthread_mutex_lock(&lock);
        while (!p->closed && p->count == QueueSize) pthread_cond_wait(&changed, &lock);
        if (p->closed || (event != 1 && event != 2)) {
            p->ended = YES;
            pthread_mutex_unlock(&lock);
            break;
        }
        p->events[(p->first + p->count++) % QueueSize] = event;
        pthread_mutex_unlock(&lock);
        @autoreleasepool { CFRunLoopSourceSignal(p->source); }
    }
    return NULL;
}

uint32_t IORegisterForSystemPower(void *refcon, IONotificationPortRef *port,
                                  IOServiceInterestCallback callback, uint32_t *notifier) {
    if (port) *port = NULL;
    if (notifier) *notifier = 0;
    if (!port || !callback || !notifier ||
        !scion_power_open || !scion_power_wait || !scion_power_close) return 0;
    uint64_t subscription = scion_power_open();
    if (!subscription) return 0;
    SCWinPowerPort *p = [SCWinPowerPort new];
    if (!p) { scion_power_close(subscription); return 0; }
    p->subscription = subscription;
    p->refcon = refcon;
    p->callback = callback;
    CFRunLoopSourceContext context = {.info=p, .retain=keep, .release=drop, .perform=deliver};
    p->source = CFRunLoopSourceCreate(NULL, 0, &context);
    if (!p->source || pthread_create(&p->worker, NULL, watch, p)) {
        scion_power_close(subscription);
        [(id)p->source release];
        [p release];
        return 0;
    }
    pthread_mutex_lock(&lock);
    p->root = ++nextHandle;
    p->notifier = ++nextHandle;
    p->next = ports;
    ports = p;
    *port = (IONotificationPortRef)p;
    *notifier = p->notifier;
    uint32_t root = p->root;
    pthread_mutex_unlock(&lock);
    return root;
}

// Regular notification ports can be scheduled without subscribing to
// sleep/wake. No Mac IORegistry device classes are published by this host.
static void unboundSource(void *info) { (void)info; }
IONotificationPortRef IONotificationPortCreate(uint32_t mainPort) {
    if (mainPort) return NULL;
    SCWinPowerPort *p = [SCWinPowerPort new];
    CFRunLoopSourceContext ctx = {.perform=unboundSource};
    p->source = CFRunLoopSourceCreate(NULL, 0, &ctx);
    if (!p->source) { [p release]; return NULL; }
    pthread_mutex_lock(&lock);
    p->next = ports;
    ports = p;
    pthread_mutex_unlock(&lock);
    return (IONotificationPortRef)p;
}
void IONotificationPortSetDispatchQueue(IONotificationPortRef port, void *queue) {
    void *old = NULL;
    pthread_mutex_lock(&lock);
    for (SCWinPowerPort *p = ports; p; p = p->next)
        if (p == (SCWinPowerPort *)port && !p->subscription && !p->closed) {
            old = p->queue;
            if (queue) dispatch_retain((dispatch_queue_t)queue);
            p->queue = queue;
            break;
        }
    pthread_mutex_unlock(&lock);
    if (old) dispatch_release((dispatch_queue_t)old);
}
int32_t IOServiceAddMatchingNotification(IONotificationPortRef port, const char *kind,
    CFDictionaryRef dict, void (*fn)(void *, uint32_t), void *arg, uint32_t *iterator) {
    (void)arg;
    if (dict) CFRelease(dict);
    if (iterator) *iterator = 0;
    if (!port || !kind || !dict || !fn || !iterator) return BadArgument;
    return (int32_t)0xe00002c7; // kIOReturnUnsupported
}
int32_t IOServiceAddInterestNotification(IONotificationPortRef port, uint32_t service,
    const char *kind, IOServiceInterestCallback fn, void *arg, uint32_t *notifier) {
    (void)port; (void)service; (void)kind; (void)fn; (void)arg;
    if (notifier) *notifier = 0;
    return NotFound;
}
CFRunLoopSourceRef IONotificationPortGetRunLoopSource(IONotificationPortRef port) {
    CFRunLoopSourceRef result = NULL;
    pthread_mutex_lock(&lock);
    for (SCWinPowerPort *p = ports; p; p = p->next)
        if (p == (SCWinPowerPort *)port && !p->closed && !p->ended) { result = p->source; break; }
    pthread_mutex_unlock(&lock);
    return result; /* borrowed */
}

int32_t IOAllowPowerChange(uint32_t root, intptr_t token) {
    if (!root || !token) return BadArgument;
    int result = NotFound;
    pthread_mutex_lock(&lock);
    for (SCWinPowerPort *p = ports; p; p = p->next) {
        if (p->root == root && !p->closed && p->pending == token) {
            /* Acknowledge exactly one delivered suspend. Windows power
             * notifications do not offer a sleep veto or delay. */
            p->pending = 0;
            result = 0;
            break;
        }
    }
    pthread_mutex_unlock(&lock);
    return result;
}

static void stop(SCWinPowerPort *p) {
    pthread_mutex_lock(&lock);
    BOOL owner = !p->closed;
    p->closed = YES;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&lock);
    if (owner) {
        if (p->subscription) {
            scion_power_close(p->subscription);
            pthread_join(p->worker, NULL);
        }
        if (p->queue) { dispatch_release((dispatch_queue_t)p->queue); p->queue = NULL; }
        CFRunLoopSourceInvalidate(p->source);
    }
    pthread_mutex_lock(&lock);
    if (owner) { p->stopped = YES; pthread_cond_broadcast(&changed); }
    while (!p->stopped || (p->delivering && p->delivering != pthread_self()))
        pthread_cond_wait(&changed, &lock);
    pthread_mutex_unlock(&lock);
}

int32_t IODeregisterForSystemPower(uint32_t *notifier) {
    if (!notifier || !*notifier) return BadArgument;
    SCWinPowerPort *match = nil;
    pthread_mutex_lock(&lock);
    for (SCWinPowerPort *p = ports; p; p = p->next) {
        if (p->notifier != *notifier || p->closed) continue;
        p->notifier = *notifier = 0;
        match = [p retain];
        break;
    }
    pthread_mutex_unlock(&lock);
    if (!match) return NotFound;
    stop(match);
    [match release];
    return 0;
}

void IONotificationPortDestroy(IONotificationPortRef port) {
    if (!port) return;
    pthread_mutex_lock(&lock);
    SCWinPowerPort **slot = &ports;
    while (*slot && *slot != (SCWinPowerPort *)port) slot = &(*slot)->next;
    SCWinPowerPort *p = *slot;
    if (p) *slot = p->next;
    pthread_mutex_unlock(&lock);
    if (p) {
        stop(p);
        /* Keep a previously borrowed source alive until port destruction. */
        [(id)p->source release];
        [p release];
    }
}
