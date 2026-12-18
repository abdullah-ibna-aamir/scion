/* CFRunLoop additions for Scion's existing Foundation implementation.
 * Runs as an ARM64 Mach-O dylib. NSRunLoop reaches the native Windows event
 * pump, pthread conditions and Windows host clock through Scion hostcalls.
 * Objective-C manual reference counting, as in src/foundation/runloop.m. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <mach/mach.h>
#include <stdlib.h>
#include "runloop.h"
#include "../arm64-ports/bridge.h"

_Static_assert(sizeof(CFRunLoopSourceContext) == 80, "Darwin 64-bit source context");
_Static_assert(sizeof(CFRunLoopTimerContext) == 40, "Darwin 64-bit timer context");

CFRunLoopMode CFRunLoopCopyCurrentMode(CFRunLoopRef loop) {
    return (CFRunLoopMode)[[(NSRunLoop *)loop currentMode] copy];
}

/* Scion knows about default, tracking and modal modes. Retain additional
 * common mode names on the loop and track common members weakly so adding a
 * mode later also schedules previously added objects in the new mode. */
@interface SCWinCommonModes : NSObject {
@public NSMutableArray *modes;
    NSHashTable *members;
}
@end
@implementation SCWinCommonModes
- (instancetype)init {
    if ((self = [super init])) {
        modes = [NSMutableArray new];
        members = [[NSHashTable weakObjectsHashTable] retain];
    }
    return self;
}
- (void)dealloc { [members release]; [modes release]; [super dealloc]; }
@end

static char modesKey, timerLoopKey;
static pthread_mutex_t modesLock = PTHREAD_MUTEX_INITIALIZER;
static SCWinCommonModes *getModes(NSRunLoop *loop) {
    SCWinCommonModes *state = objc_getAssociatedObject(loop, &modesKey);
    if (!state) {
        state = [SCWinCommonModes new];
        objc_setAssociatedObject(loop, &modesKey, state, OBJC_ASSOCIATION_RETAIN);
        [state release];
    }
    return state;
}
static void schedule(NSRunLoop *loop, NSTimer *timer, NSString *mode) {
    [loop addTimer:timer forMode:mode ?: NSDefaultRunLoopMode];
    if ([mode isEqualToString:NSRunLoopCommonModes]) {
        pthread_mutex_lock(&modesLock);
        SCWinCommonModes *state = getModes(loop);
        [state->members addObject:timer];
        NSArray *modes = [state->modes copy];
        pthread_mutex_unlock(&modesLock);
        for (NSString *extra in modes) [loop addTimer:timer forMode:extra];
        [modes release];
    }
    CFRunLoopWakeUp((CFRunLoopRef)loop);
}

void CFRunLoopAddCommonMode(CFRunLoopRef rl, CFRunLoopMode mode) {
    if (!rl || !mode) return;
    NSRunLoop *loop = (NSRunLoop *)rl;
    pthread_mutex_lock(&modesLock);
    SCWinCommonModes *state = getModes(loop);
    NSArray *members = nil;
    if (![state->modes containsObject:(id)mode]) {
        [state->modes addObject:(id)mode];
        members = [[state->members allObjects] retain];
    }
    pthread_mutex_unlock(&modesLock);
    for (NSTimer *timer in members)
        if ([timer isValid]) [loop addTimer:timer forMode:(NSString *)mode];
    [members release];
    CFRunLoopWakeUp(rl);
}

/* A copied block owns this context independently of the caller's stack. */
@interface SCWinRunContext : NSObject {
@public void *info;
    void (*drop)(const void *);
}
@end
@implementation SCWinRunContext
- (void)dealloc { if (drop) drop(info); [super dealloc]; }
@end
static SCWinRunContext *newContext(const CFRunLoopTimerContext *ctx) {
    SCWinRunContext *box = [SCWinRunContext new];
    if (ctx) {
        box->info = ctx->retain ? (void *)ctx->retain(ctx->info) : ctx->info;
        box->drop = ctx->release;
    }
    return box;
}

CFRunLoopObserverRef CFRunLoopObserverCreate(CFAllocatorRef alloc, CFOptionFlags activities,
                                            Boolean repeats, CFIndex order,
                                            CFRunLoopObserverCallBack callback,
                                            CFRunLoopObserverContext *ctx) {
    if (!callback || (ctx && ctx->version)) return NULL;
    SCWinRunContext *box = newContext(ctx);
    CFRunLoopObserverRef observer = CFRunLoopObserverCreateWithHandler(alloc, activities, repeats, order,
        ^(CFRunLoopObserverRef obj, CFOptionFlags activity) {
            SCWinRunContext *hold = [box retain];
            callback(obj, activity, hold->info);
            [hold release];
        });
    [box release];
    return observer;
}

CFRunLoopTimerRef CFRunLoopTimerCreateWithHandler(CFAllocatorRef alloc, CFAbsoluteTime fire,
                                                 CFTimeInterval interval, CFOptionFlags flags,
                                                 CFIndex order, void (^handler)(CFRunLoopTimerRef)) {
    (void)alloc; (void)flags; (void)order;
    if (!handler) return NULL;
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:fire];
    NSTimer *timer = [[NSTimer alloc] initWithFireDate:date interval:interval repeats:(interval > 0)
        block:^(NSTimer *t) {
            // The handler is allowed to invalidate its own timer.
            void (^hold)(CFRunLoopTimerRef) = [handler copy];
            hold((CFRunLoopTimerRef)t);
            [hold release];
        }];
    return (CFRunLoopTimerRef)timer;
}

CFRunLoopTimerRef CFRunLoopTimerCreate(CFAllocatorRef alloc, CFAbsoluteTime fire, CFTimeInterval interval,
                                      CFOptionFlags flags, CFIndex order, CFRunLoopTimerCallBack callback,
                                      CFRunLoopTimerContext *ctx) {
    if (!callback || (ctx && ctx->version)) return NULL;
    SCWinRunContext *box = newContext(ctx);
    CFRunLoopTimerRef timer = CFRunLoopTimerCreateWithHandler(alloc, fire, interval, flags, order,
        ^(CFRunLoopTimerRef t) { callback(t, box->info); });
    [box release];
    return timer;
}

void CFRunLoopAddTimer(CFRunLoopRef loop, CFRunLoopTimerRef timer, CFRunLoopMode mode) {
    if (!loop || ![(NSTimer *)timer isValid]) return;
    objc_setAssociatedObject((id)timer, &timerLoopKey, (id)loop, OBJC_ASSOCIATION_ASSIGN);
    schedule((NSRunLoop *)loop, (NSTimer *)timer, (NSString *)mode);
}
static void wakeTimerLoop(CFRunLoopTimerRef timer) {
    CFRunLoopRef loop = (CFRunLoopRef)objc_getAssociatedObject((id)timer, &timerLoopKey);
    if (loop) CFRunLoopWakeUp(loop);
}
void CFRunLoopTimerSetNextFireDate(CFRunLoopTimerRef timer, CFAbsoluteTime fire) {
    if (![(NSTimer *)timer isValid]) return;
    [(NSTimer *)timer setFireDate:[NSDate dateWithTimeIntervalSinceReferenceDate:fire]];
    wakeTimerLoop(timer);
}
CFAbsoluteTime CFRunLoopTimerGetNextFireDate(CFRunLoopTimerRef t) {
    return [(NSTimer *)t isValid] ? [[(NSTimer *)t fireDate] timeIntervalSinceReferenceDate] : 0;
}
void CFRunLoopTimerInvalidate(CFRunLoopTimerRef t) {
    if (!t) return;
    [(NSTimer *)t invalidate];
    wakeTimerLoop(t);
}
void CFRunLoopTimerSetTolerance(CFRunLoopTimerRef t, CFTimeInterval value) {
    [(NSTimer *)t setTolerance:value > 0 ? value : 0];
}
CFTimeInterval CFRunLoopTimerGetTolerance(CFRunLoopTimerRef t) { return [(NSTimer *)t tolerance]; }
CFTimeInterval CFRunLoopTimerGetInterval(CFRunLoopTimerRef t) { return [(NSTimer *)t timeInterval]; }
Boolean CFRunLoopTimerDoesRepeat(CFRunLoopTimerRef t) { return [(NSTimer *)t timeInterval] > 0; }
Boolean CFRunLoopTimerIsValid(CFRunLoopTimerRef t) { return [(NSTimer *)t isValid]; }

/* Version-zero manual sources. Each scheduled (source, loop, mode) owns
 * one ticket in the run loop's timer queue. Its deadline changes from the
 * distant future to zero when signalled, requiring no extra thread or poll.
 * This is the private timer protocol used in Foundation's _pass method.
 * Multiple signals coalesce; the first eligible loop claims the pending bit.
 * No client callbacks or NSRunLoop locks are taken while sourceLock is held. */
static pthread_mutex_t sourceLock = PTHREAD_MUTEX_INITIALIZER;
@interface SCWinSource : NSObject {
@public CFRunLoopSourceContext ctx;
    NSMutableArray *tickets;
    CFIndex order;
    BOOL live, pending;
}
@end
@implementation SCWinSource
- (void)dealloc {
    if (ctx.release) ctx.release(ctx.info);
    [tickets release];
    [super dealloc];
}
@end
@interface SCWinSourceTicket : NSObject {
@public SCWinSource *owner;
    NSRunLoop *loop;
    NSString *mode;
}
- (BOOL)isValid;
- (NSTimeInterval)_fireTime;
- (BOOL)_fireIfDue:(NSTimeInterval)now;
@end
@implementation SCWinSourceTicket
- (void)dealloc { [mode release]; [super dealloc]; }
- (BOOL)isValid {
    pthread_mutex_lock(&sourceLock);
    BOOL ok = owner && owner->live;
    pthread_mutex_unlock(&sourceLock);
    return ok;
}
- (NSTimeInterval)_fireTime {
    pthread_mutex_lock(&sourceLock);
    BOOL due = owner && owner->live && owner->pending;
    pthread_mutex_unlock(&sourceLock);
    return due ? 0 : 1e12;
}
- (BOOL)_fireIfDue:(NSTimeInterval)now {
    (void)now;
    SCWinSource *held = nil;
    pthread_mutex_lock(&sourceLock);
    if (owner && owner->live && owner->pending) {
        owner->pending = NO;
        held = [owner retain];
    }
    pthread_mutex_unlock(&sourceLock);
    if (!held) return NO;
    held->ctx.perform(held->ctx.info);
    [held release];
    return YES;
}
@end

CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef alloc, CFIndex order, CFRunLoopSourceContext *ctx) {
    (void)alloc;
    // Version 1 uses a Mach port and a distinct callback ABI.
    if (!ctx || ctx->version || !ctx->perform) return NULL;
    SCWinSource *s = [SCWinSource new];
    s->live = YES;
    s->tickets = [NSMutableArray new];
    s->order = order;
    s->ctx = *ctx;
    if (ctx->retain) s->ctx.info = (void *)ctx->retain(ctx->info);
    return (CFRunLoopSourceRef)s;
}
static SCWinSourceTicket *lookup(SCWinSource *s, NSRunLoop *loop, NSString *mode) {
    for (SCWinSourceTicket *t in s->tickets)
        if (t->loop == loop && [t->mode isEqualToString:mode]) return t;
    return nil;
}
void CFRunLoopAddSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    if (!rl || !source || !mode) return;
    SCWinSource *s = (SCWinSource *)source;
    NSRunLoop *loop = (NSRunLoop *)rl;
    pthread_mutex_lock(&sourceLock);
    SCWinSourceTicket *t = nil;
    if (s->live && !lookup(s, loop, (NSString *)mode)) {
        t = [SCWinSourceTicket new];
        t->mode = [(NSString *)mode copy];
        t->loop = loop;
        t->owner = [s retain];
        [s->tickets addObject:t];
    }
    pthread_mutex_unlock(&sourceLock);
    if (!t) return;
    if (s->ctx.schedule) s->ctx.schedule(s->ctx.info, rl, mode);
    if ([t isValid]) schedule(loop, (NSTimer *)t, t->mode);
    [t release];
}
Boolean CFRunLoopContainsSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    if (!rl || !source || !mode) return 0;
    pthread_mutex_lock(&sourceLock);
    BOOL found = lookup((SCWinSource *)source, (NSRunLoop *)rl, (NSString *)mode) != nil;
    pthread_mutex_unlock(&sourceLock);
    return found;
}
static void cancelTicket(SCWinSource *s, SCWinSourceTicket *t) {
    if (s->ctx.cancel) s->ctx.cancel(s->ctx.info, (CFRunLoopRef)t->loop, (CFRunLoopMode)t->mode);
    CFRunLoopWakeUp((CFRunLoopRef)t->loop);
    [s release];  // balances the ticket's retain
}
void CFRunLoopRemoveSource(CFRunLoopRef rl, CFRunLoopSourceRef source, CFRunLoopMode mode) {
    if (!rl || !source || !mode) return;
    SCWinSource *s = (SCWinSource *)source;
    pthread_mutex_lock(&sourceLock);
    SCWinSourceTicket *t = [lookup(s, (NSRunLoop *)rl, (NSString *)mode) retain];
    if (t) {
        t->owner = nil;
        [s->tickets removeObjectIdenticalTo:t];
    }
    pthread_mutex_unlock(&sourceLock);
    if (t) { cancelTicket(s, t); [t release]; }
}
void CFRunLoopSourceSignal(CFRunLoopSourceRef source) {
    if (!source) return;
    SCWinSource *s = (SCWinSource *)source;
    pthread_mutex_lock(&sourceLock);
    NSArray *tickets = nil;
    if (s->live && !s->pending) {
        s->pending = YES;
        tickets = [s->tickets copy];
    }
    pthread_mutex_unlock(&sourceLock);
    for (SCWinSourceTicket *t in tickets) CFRunLoopWakeUp((CFRunLoopRef)t->loop);
    [tickets release];
}
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef source) {
    if (!source) return;
    SCWinSource *s = (SCWinSource *)source;
    pthread_mutex_lock(&sourceLock);
    s->live = s->pending = NO;
    NSArray *tickets = [s->tickets copy];
    for (SCWinSourceTicket *t in tickets) t->owner = nil;
    [s->tickets removeAllObjects];
    pthread_mutex_unlock(&sourceLock);
    for (SCWinSourceTicket *t in tickets) cancelTicket(s, t);
    [tickets release];
}
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef source) {
    pthread_mutex_lock(&sourceLock);
    BOOL live = source && ((SCWinSource *)source)->live;
    pthread_mutex_unlock(&sourceLock);
    return live;
}
CFIndex CFRunLoopSourceGetOrder(CFRunLoopSourceRef s) { return s ? ((SCWinSource *)s)->order : 0; }
void CFRunLoopSourceGetContext(CFRunLoopSourceRef s, CFRunLoopSourceContext *ctx) {
    if (s && ctx) *ctx = ((SCWinSource *)s)->ctx;
}

/* CFMachPort builds on the local inline queue. The sending thread wakes a
 * run-loop source and never calls the receiver's message handler directly.
 * Weak imports keep unrelated Foundation programs usable without Ports. */
extern __typeof__(scion_port_watch) scion_port_watch __attribute__((weak_import));
extern __typeof__(mach_port_construct) mach_port_construct __attribute__((weak_import));
extern __typeof__(mach_port_destruct) mach_port_destruct __attribute__((weak_import));
extern __typeof__(mach_port_peek) mach_port_peek __attribute__((weak_import));
extern id objc_loadWeakRetained(id *);
extern void objc_destroyWeak(id *);
static pthread_mutex_t portLock = PTHREAD_MUTEX_INITIALIZER;
static id weakPorts[SCION_PORT_SLOTS];

@interface SCWinMachPort : NSObject {
@public mach_port_t name;
    BOOL live, owns;
    CFMachPortContext context;
    SCWinRunContext *box;
    CFMachPortCallBack receive;
    CFMachPortInvalidationCallBack invalidated;
    id source;  // zeroing weak, retained by its scheduled tickets
}
@end

static void detachPort(SCWinMachPort *p) {
    pthread_mutex_lock(&portLock);
    if (!p->live) { pthread_mutex_unlock(&portLock); return; }
    p->live = NO;
    id *slot = &weakPorts[p->name % SCION_PORT_SLOTS];
    id occupant = objc_loadWeakRetained(slot);
    if (!occupant || occupant == p) {
        objc_storeWeak(slot, nil);
        scion_port_watch(p->name, NULL);
    }
    id source = objc_loadWeakRetained(&p->source);
    objc_storeWeak(&p->source, nil);
    SCWinRunContext *ctx = p->box;
    p->box = nil;
    p->context.info = NULL;
    CFMachPortInvalidationCallBack invalidate = p->invalidated;
    pthread_mutex_unlock(&portLock);
    if (source) CFRunLoopSourceInvalidate((CFRunLoopSourceRef)source);
    if (invalidate) invalidate((CFMachPortRef)p, ctx->info);
    if (p->owns) mach_port_destruct(mach_task_self(), p->name, -1, 0);
    [ctx release];
    [source release];
    [occupant release];
}
@implementation SCWinMachPort
- (void)dealloc {
    detachPort(self);
    objc_destroyWeak(&source);
    [box release];
    [super dealloc];
}
@end

static SCWinMachPort *portForName(mach_port_t name) {
    SCWinMachPort *p = objc_loadWeakRetained(&weakPorts[name % SCION_PORT_SLOTS]);
    if (p && p->name != name) { [p release]; return nil; }
    return p;
}
static void onPortEvent(mach_port_t name, int dead) {
    SCWinMachPort *p = portForName(name);
    if (!p) return;
    if (dead) detachPort(p);
    else {
        id source = objc_loadWeakRetained(&p->source);
        if (source) CFRunLoopSourceSignal((CFRunLoopSourceRef)source);
        [source release];
    }
    [p release];
}
static CFMachPortRef bindPort(mach_port_t name, BOOL owns, CFMachPortCallBack receive,
                             CFMachPortContext *ctx, Boolean *unused) {
    if (unused) *unused = 1;
    if (!scion_port_watch || !mach_port_peek || !receive || (ctx && ctx->version)) return NULL;
    SCWinMachPort *existing = portForName(name);
    if (existing) return (CFMachPortRef)existing;
    SCWinMachPort *p = [SCWinMachPort new];
    p->name = name;
    p->owns = owns;
    p->receive = receive;
    p->box = newContext(ctx);
    if (ctx) p->context = *ctx;
    p->context.info = p->box->info;
    pthread_mutex_lock(&portLock);
    existing = objc_loadWeakRetained(&weakPorts[name % SCION_PORT_SLOTS]);
    if (existing || scion_port_watch(name, onPortEvent) < 0) {
        pthread_mutex_unlock(&portLock);
        [p release];
        if (existing && existing->name != name) { [existing release]; return NULL; }
        return (CFMachPortRef)existing;
    }
    p->live = YES;
    objc_storeWeak(&weakPorts[name % SCION_PORT_SLOTS], p);
    pthread_mutex_unlock(&portLock);
    if (unused) *unused = 0;
    return (CFMachPortRef)p;
}
CFMachPortRef CFMachPortCreate(CFAllocatorRef alloc, CFMachPortCallBack receive,
                               CFMachPortContext *ctx, Boolean *unused) {
    (void)alloc;
    if (unused) *unused = 1;
    if (!mach_port_construct || !mach_port_destruct) return NULL;
    mach_port_options_t opts = {.flags=MPO_INSERT_SEND_RIGHT};
    mach_port_t name;
    if (mach_port_construct(mach_task_self(), &opts, 0, &name)) return NULL;
    CFMachPortRef port = bindPort(name, YES, receive, ctx, unused);
    if (!port) mach_port_destruct(mach_task_self(), name, -1, 0);
    return port;
}
CFMachPortRef CFMachPortCreateWithPort(CFAllocatorRef alloc, mach_port_t name, CFMachPortCallBack receive,
                                       CFMachPortContext *ctx, Boolean *unused) {
    (void)alloc;
    return bindPort(name, NO, receive, ctx, unused);
}
mach_port_t CFMachPortGetPort(CFMachPortRef port) {
    return port ? ((SCWinMachPort *)port)->name : MACH_PORT_NULL;
}
void CFMachPortGetContext(CFMachPortRef port, CFMachPortContext *ctx) {
    pthread_mutex_lock(&portLock);
    if (port && ctx) *ctx = ((SCWinMachPort *)port)->context;
    pthread_mutex_unlock(&portLock);
}
void CFMachPortInvalidate(CFMachPortRef port) {
    SCWinMachPort *p = [(SCWinMachPort *)port retain];
    if (p) detachPort(p);
    [p release];
}
Boolean CFMachPortIsValid(CFMachPortRef port) {
    pthread_mutex_lock(&portLock);
    BOOL live = port && ((SCWinMachPort *)port)->live;
    pthread_mutex_unlock(&portLock);
    return live;
}
CFMachPortInvalidationCallBack CFMachPortGetInvalidationCallBack(CFMachPortRef port) {
    pthread_mutex_lock(&portLock);
    CFMachPortInvalidationCallBack cb = port ? ((SCWinMachPort *)port)->invalidated : NULL;
    pthread_mutex_unlock(&portLock);
    return cb;
}
void CFMachPortSetInvalidationCallBack(CFMachPortRef port, CFMachPortInvalidationCallBack cb) {
    pthread_mutex_lock(&portLock);
    if (port) ((SCWinMachPort *)port)->invalidated = cb;
    pthread_mutex_unlock(&portLock);
}
static mach_msg_size_t pendingSize(mach_port_t name) {
    mach_port_seqno_t seq = 0;
    mach_msg_size_t size = 0;
    mach_msg_id_t msgid;
    mach_msg_trailer_t trailer;
    mach_msg_type_number_t count = sizeof(trailer);
    return mach_port_peek(mach_task_self(),name,0,&seq,&size,&msgid,(char *)&trailer,&count) ? 0 : size;
}
static void receivePort(void *info) {
    SCWinMachPort *p = info;
    mach_msg_size_t size = pendingSize(p->name);
    if (!size) return;
    mach_msg_size_t capacity = size + sizeof(mach_msg_trailer_t);
    mach_msg_header_t *msg = malloc(capacity);
    if (!msg) return;
    int result = mach_msg(msg, MACH_RCV_MSG|MACH_RCV_TIMEOUT|MACH_RCV_LARGE, 0, capacity, p->name, 0, 0);
    if (!result) {
        pthread_mutex_lock(&portLock);
        SCWinRunContext *ctx = [p->box retain];
        pthread_mutex_unlock(&portLock);
        if (ctx) p->receive((CFMachPortRef)p, msg, msg->msgh_size, ctx->info);
        [ctx release];
    }
    free(msg);
    if ((!result || result == MACH_RCV_TOO_LARGE) && pendingSize(p->name)) onPortEvent(p->name, 0);
}
static const void *keepPort(const void *p) { return [(id)p retain]; }
static void dropPort(const void *p) { [(id)p release]; }
CFRunLoopSourceRef CFMachPortCreateRunLoopSource(CFAllocatorRef alloc, CFMachPortRef port, CFIndex order) {
    if (!port) return NULL;
    SCWinMachPort *p = (SCWinMachPort *)port;
    pthread_mutex_lock(&portLock);
    if (!p->live) { pthread_mutex_unlock(&portLock); return NULL; }
    CFRunLoopSourceRef source = (CFRunLoopSourceRef)objc_loadWeakRetained(&p->source);
    CFRunLoopSourceRef old = NULL;
    if (!source || !CFRunLoopSourceIsValid(source)) {
        old = source;
        CFRunLoopSourceContext ctx = {.info=p, .retain=keepPort, .release=dropPort, .perform=receivePort};
        source = CFRunLoopSourceCreate(alloc, order, &ctx);
        objc_storeWeak(&p->source, (id)source);
    }
    pthread_mutex_unlock(&portLock);
    [(id)old release];
    if (pendingSize(p->name)) CFRunLoopSourceSignal(source);
    return source;
}
