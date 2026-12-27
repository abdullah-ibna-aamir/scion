/* runloop.m — scion Foundation: NSRunLoop, NSTimer, NSNotificationCenter, NSOperation(Queue), NSHashTable,
 * NSNumberFormatter, perform-selector helpers and the CFRunLoop entry points. MRC.
 * The main run loop also drains the main dispatch queue, as on macOS.
 * Timer and selector requests honor their registered modes. When AppKit is
 * loaded the loop polls window events every millisecond. */
#import "internal.h"
#include "fieldnumber.h"


typedef struct dqueue *dq_t; typedef struct dgroup *dg_t;
extern struct dqueue _dispatch_main_q; extern int _dispatch_queue_attr_concurrent;
void dispatch_async(dq_t, void (^)(void)); void dispatch_sync(dq_t, void (^)(void));
dq_t dispatch_get_global_queue(long, unsigned long); dq_t dispatch_queue_create(const char *, void *);
dg_t dispatch_group_create(void); void dispatch_group_async(dg_t, dq_t, void (^)(void)); long dispatch_group_wait(dg_t, uint64_t);
int _scion_dispatch_drain_main(void); int usleep(unsigned);
int pthread_key_create(unsigned long *, void (*)(void *)); void *pthread_getspecific(unsigned long); int pthread_setspecific(unsigned long, const void *);
id objc_storeWeak(id *, id); id objc_loadWeakRetained(id *); void objc_destroyWeak(id *);
void *_Block_copy(const void *); void _Block_release(const void *);
#define MAIN_Q (&_dispatch_main_q)

NSString *const NSDefaultRunLoopMode = @"kCFRunLoopDefaultMode", *const NSRunLoopCommonModes = @"kCFRunLoopCommonModes";
const CFStringRef kCFRunLoopDefaultMode = (CFStringRef)@"kCFRunLoopDefaultMode", kCFRunLoopCommonModes = (CFStringRef)@"kCFRunLoopCommonModes";
static NSTimeInterval now(void) { return [NSDate timeIntervalSinceReferenceDate]; }

/* ================================================================ NSTimer */
static char timerOwnerKey, timerModesKey;
static pthread_mutex_t timerScheduleLock;
@interface NSRunLoop (MWTimers)
- (void)_mwRemoveTimer:(NSTimer *)t mode:(NSString *)mode;
- (void)_wake;
@end
@implementation NSTimer {
    NSTimeInterval _fire, _interval, _tolerance;
    BOOL _repeats, _valid, _firing;
    id _target; SEL _sel; id _info;
    void (^_block)(NSTimer *);
    pthread_mutex_t _state;
}
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)t repeats:(BOOL)r block:(void (^)(NSTimer *))b {
    return [[[self alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:t] interval:t repeats:r block:b] autorelease];
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)t repeats:(BOOL)r block:(void (^)(NSTimer *))b {
    NSTimer *x = [self timerWithTimeInterval:t repeats:r block:b]; [[NSRunLoop currentRunLoop] addTimer:x forMode:NSDefaultRunLoopMode]; return x;
}
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)t target:(id)tg selector:(SEL)s userInfo:(id)u repeats:(BOOL)r {
    return [[[self alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:t] interval:t target:tg selector:s userInfo:u repeats:r] autorelease];
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)t target:(id)tg selector:(SEL)s userInfo:(id)u repeats:(BOOL)r {
    NSTimer *x = [self timerWithTimeInterval:t target:tg selector:s userInfo:u repeats:r]; [[NSRunLoop currentRunLoop] addTimer:x forMode:NSDefaultRunLoopMode]; return x;
}
- (instancetype)initWithFireDate:(NSDate *)d interval:(NSTimeInterval)i repeats:(BOOL)r block:(void (^)(NSTimer *))b {
    _fire = [d timeIntervalSinceReferenceDate]; _interval = i <= 0 ? 0.0001 : i; _repeats = r; _valid = YES; _block = _Block_copy(b); return self;
}
- (instancetype)initWithFireDate:(NSDate *)d interval:(NSTimeInterval)i target:(id)tg selector:(SEL)s userInfo:(id)u repeats:(BOOL)r {
    _fire = [d timeIntervalSinceReferenceDate]; _interval = i <= 0 ? 0.0001 : i; _repeats = r; _valid = YES;
    _target = [tg retain]; _sel = s; _info = [u retain]; return self;
}
- (void)dealloc { [_target release]; [_info release]; if (_block) _Block_release(_block); [super dealloc]; }
/* The schedule and loop locks may precede _state, never the reverse.
 * Keep the callback alive during a concurrent invalidate without calling
 * retain/release on a user-defined target under any of these locks. */
- (BOOL)_mwClaimFireAt:(NSTimeInterval)t ifDue:(BOOL)due {
    pthread_mutex_lock(&_state);
    if (!_valid || _firing || (due && t < _fire)) {
        pthread_mutex_unlock(&_state);
        return NO;
    }
    _firing = YES;
    if (due && _repeats) {
        _fire += _interval;
        if (_fire <= t) _fire = t + _interval - __builtin_fmod(t - _fire, _interval);
    }
    pthread_mutex_unlock(&_state);
    return YES;
}
- (void)_mwFinishCallback:(BOOL)fired {
    id target = nil;
    void (^block)(NSTimer *) = nil;
    pthread_mutex_lock(&_state);
    if (fired) _firing = NO;
    if (!_valid && !_firing) {
        target = _target; _target = nil;
        block = _block; _block = nil;
    }
    pthread_mutex_unlock(&_state);
    [target release];
    if (block) _Block_release(block);
}
- (void)_mwInvokeClaimedFire {
    [self retain];
    @try {
        if (_block) _block(self);
        else ((void (*)(id, SEL, id))objc_msgSend)(_target, _sel, self);
    } @finally {
        if (!_repeats) [self invalidate];
        [self _mwFinishCallback:YES];
        [self release];
    }
}
- (void)fire {
    if ([self _mwClaimFireAt:0 ifDue:NO]) [self _mwInvokeClaimedFire];
}
- (void)invalidate {
    [self retain];
    pthread_mutex_lock(&_state);
    BOOL wasValid = _valid;
    _valid = NO;
    pthread_mutex_unlock(&_state);
    if (wasValid) {
        /* A concurrent add may already have checked validity. Wait until
         * it has installed the owner, then detach from every mode. */
        pthread_mutex_lock(&timerScheduleLock);
        NSRunLoop *owner = objc_getAssociatedObject(self, &timerOwnerKey);
        pthread_mutex_unlock(&timerScheduleLock);
        [owner _mwRemoveTimer:self mode:nil];
        [self _mwFinishCallback:NO];
    }
    [self release];
}
- (BOOL)isValid {
    pthread_mutex_lock(&_state);
    BOOL valid = _valid;
    pthread_mutex_unlock(&_state);
    return valid;
}
- (NSDate *)fireDate {
    pthread_mutex_lock(&_state);
    NSTimeInterval date = _fire;
    pthread_mutex_unlock(&_state);
    return [NSDate dateWithTimeIntervalSinceReferenceDate:date];
}
- (void)setFireDate:(NSDate *)d {
    NSTimeInterval date = [d timeIntervalSinceReferenceDate];
    pthread_mutex_lock(&_state);
    _fire = date;
    pthread_mutex_unlock(&_state);
    [(NSRunLoop *)objc_getAssociatedObject(self, &timerOwnerKey) _wake];
}
- (NSTimeInterval)timeInterval { return _repeats ? _interval : 0; }
- (NSTimeInterval)tolerance {
    pthread_mutex_lock(&_state);
    NSTimeInterval t = _tolerance;
    pthread_mutex_unlock(&_state);
    return t;
}
- (void)setTolerance:(NSTimeInterval)t {
    pthread_mutex_lock(&_state);
    _tolerance = t;
    pthread_mutex_unlock(&_state);
}
- (id)userInfo { return _info; }
- (id)_mwCopyDelayedTarget:(Class)cls {
    pthread_mutex_lock(&_state);
    id target = _valid && _target && object_getClass(_target) == cls ? [_target retain] : nil;
    pthread_mutex_unlock(&_state);
    return target;
}
- (NSTimeInterval)_fireTime {
    pthread_mutex_lock(&_state);
    NSTimeInterval date = !_valid || _firing ? 1e300 : _fire;
    pthread_mutex_unlock(&_state);
    return date;
}
@end

/* ================================================================ NSRunLoop */
@interface NSTimer (MWRunLoop) - (NSTimeInterval)_fireTime; - (BOOL)_fireIfDue:(NSTimeInterval)t; @end
extern void (*_scion_main_wake)(void);
/* set by AppKit: dispatches pending window events; returns how many */
int (*_scion_ui_pump)(void);
static unsigned long rl_key;
static NSRunLoop *main_rl;
@interface NSRunLoop (MWWake) - (void)_signal; @end
/* dispatch_async to the main queue: wakes a main run loop that waits without AppKit */
extern void (*_scion_main_rl_wake)(void);
static void main_rl_wake(void) { [main_rl _signal]; }
/* CFRunLoop observer callbacks may schedule or invalidate other observers.
 * Snapshot the ordered list and never invoke user code under the loop lock. */
@interface _MWRunLoopObserver : NSObject {
    @public unsigned long _act; long _order;
    BOOL _repeats, _valid, _firing;
    NSMutableSet *_modes;
    void (^_block)(id, unsigned long);
}
@end
@implementation _MWRunLoopObserver
- (void)dealloc { [_modes release]; [_block release]; [super dealloc]; }
@end
@interface _MWQueuedPerform : NSObject {
    @public SEL selector; id target, argument; NSUInteger order; NSSet *modes;
}
@end
@implementation _MWQueuedPerform
- (void)dealloc { [target release]; [argument release]; [modes release]; [super dealloc]; }
- (BOOL)matches:(SEL)s target:(id)t argument:(id)a {
    return t == target && (!s || (sel_isEqual(s, selector) && (a == argument || [argument isEqual:a])));
}
- (void)invoke:(id)unused { ((void (*)(id, SEL, id))objc_msgSend)(target, selector, argument); }
- (void)invokeDelayed:(NSTimer *)timer {
    /* The timer owns this request. Disarm it before calling out, so a nested
     * run loop cannot fire a due one-shot for a second time. */
    [self retain];
    [timer invalidate];
    @try { [self invoke:nil]; }
    @finally { [self release]; }
}
@end
@implementation NSRunLoop { NSMutableArray *_timers, *_blocks, *_observers, *_performs; NSMutableSet *_commonModes; pthread_mutex_t _m; pthread_cond_t _cv; BOOL _isMain, _stop, _woken, _waiting; NSString *_mode; }
+ (void)_mwSetup {
    pthread_key_create(&rl_key, 0); main_rl = [[NSRunLoop alloc] _initMain:YES]; pthread_setspecific(rl_key, main_rl);
    _scion_main_rl_wake = main_rl_wake;
}
- (instancetype)_initMain:(BOOL)m {
    _timers = [NSMutableArray new]; _blocks = [NSMutableArray new]; _isMain = m;
    _commonModes = [[NSMutableSet alloc] initWithArray:@[NSDefaultRunLoopMode, @"NSModalPanelRunLoopMode", @"NSEventTrackingRunLoopMode"]];
    return self;
}
+ (NSRunLoop *)currentRunLoop {
    NSRunLoop *r = pthread_getspecific(rl_key);
    if (!r) { r = [[NSRunLoop alloc] _initMain:NO]; pthread_setspecific(rl_key, r); } /* ponytail: per-thread run loops are never freed */
    return r;
}
+ (NSRunLoop *)mainRunLoop { return main_rl; }
- (NSString *)currentMode { return _mode; }
- (void *)getCFRunLoop { return self; }
/* run loop modes, for timers: a timer fires only in the modes it was added for (common modes: default, modal panel and
 * event tracking). ponytail: blocks, the main queue and window events are serviced in every mode. */
static BOOL mode_matches(NSSet *modes, NSString *m) {
    if (!m || !modes || [modes containsObject:m]) return YES;
    return [modes containsObject:NSRunLoopCommonModes] && ([m isEqualToString:NSDefaultRunLoopMode] || [m isEqualToString:@"NSModalPanelRunLoopMode"] || [m isEqualToString:@"NSEventTrackingRunLoopMode"]);
}
/* A timer can be scheduled in several modes of one loop. Track common
 * membership separately from the concrete modes it expands into, so a
 * removal from one concrete mode leaves the others alone. */
- (void)addTimer:(NSTimer *)t forMode:(NSString *)mode {
    if (!t) return;
    if (!mode) mode = NSDefaultRunLoopMode;
    pthread_mutex_lock(&timerScheduleLock);
    NSRunLoop *owner = objc_getAssociatedObject(t, &timerOwnerKey);
    if ((owner && owner != self) || ![t isValid]) { pthread_mutex_unlock(&timerScheduleLock); return; }
    pthread_mutex_lock(&_m);
    NSMutableSet *modes = objc_getAssociatedObject(t, &timerModesKey);
    if (!owner) {
        modes = [NSMutableSet set];
        objc_setAssociatedObject(t, &timerModesKey, modes, OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(t, &timerOwnerKey, self, OBJC_ASSOCIATION_ASSIGN);
        [_timers addObject:t];
    }
    [modes addObject:mode];
    if ([mode isEqualToString:NSRunLoopCommonModes])
        for (NSString *item in _commonModes) [modes addObject:item];
    pthread_mutex_unlock(&_m);
    pthread_mutex_unlock(&timerScheduleLock);
    [self _wake];
}
- (void)_mwAddCommonMode:(NSString *)mode {
    if (!mode || [mode isEqualToString:NSRunLoopCommonModes]) return;
    pthread_mutex_lock(&_m);
    if (![_commonModes containsObject:mode]) {
        [_commonModes addObject:mode];
        for (NSTimer *timer in _timers) {
            NSMutableSet *modes = objc_getAssociatedObject(timer, &timerModesKey);
            if ([modes containsObject:NSRunLoopCommonModes]) [modes addObject:mode];
        }
    }
    pthread_mutex_unlock(&_m);
    [self _wake];
}
- (void)_mwRemoveTimer:(NSTimer *)t mode:(NSString *)mode {
    if (!t) return;
    [t retain]; /* release callback state only after unlocking */
    pthread_mutex_lock(&timerScheduleLock);
    BOOL owned = objc_getAssociatedObject(t, &timerOwnerKey) == self;
    if (owned) {
        pthread_mutex_lock(&_m);
        NSMutableSet *modes = objc_getAssociatedObject(t, &timerModesKey);
        if ([mode isEqualToString:NSRunLoopCommonModes] && [modes containsObject:mode])
            for (NSString *item in _commonModes) [modes removeObject:item];
        if (mode) [modes removeObject:mode];
        if (!mode || !modes.count) {
            objc_setAssociatedObject(t, &timerOwnerKey, nil, OBJC_ASSOCIATION_ASSIGN);
            objc_setAssociatedObject(t, &timerModesKey, nil, OBJC_ASSOCIATION_ASSIGN);
            [_timers removeObjectIdenticalTo:t];
        }
        pthread_mutex_unlock(&_m);
    }
    pthread_mutex_unlock(&timerScheduleLock);
    if (owned) [self _wake];
    [t release];
}
static BOOL timer_scheduled(NSRunLoop *loop, NSTimer *timer, NSString *mode) {
    return timer && objc_getAssociatedObject(timer,&timerOwnerKey) == loop &&
           (!mode || [objc_getAssociatedObject(timer,&timerModesKey) containsObject:mode]);
}
- (BOOL)_mwContainsTimer:(NSTimer *)timer mode:(NSString *)mode {
    pthread_mutex_lock(&_m);
    BOOL found = timer_scheduled(self,timer,mode) && [timer isValid];
    pthread_mutex_unlock(&_m);
    return found;
}
- (void)performBlock:(void (^)(void))b {
    pthread_mutex_lock(&_m); id c = [b copy]; [_blocks addObject:c]; [c release]; _woken = YES; pthread_cond_signal(&_cv); pthread_mutex_unlock(&_m);
    if (_isMain && _scion_main_wake) _scion_main_wake();
}
- (void)performSelector:(SEL)s target:(id)t argument:(id)a order:(NSUInteger)n modes:(NSArray *)m {
    if (!s || !t) return;
    _MWQueuedPerform *q = [_MWQueuedPerform new];
    q->target = [t retain]; q->argument = [a retain]; q->selector = s; q->order = n;
    q->modes = [[NSSet setWithArray:m.count ? m : @[NSDefaultRunLoopMode]] retain];
    pthread_mutex_lock(&_m);
    if (!_performs) _performs = [NSMutableArray new];
    NSUInteger i = 0;
    for (_MWQueuedPerform *pending in _performs) {
        if (pending->order > n) break;
        ++i;
    }
    [_performs insertObject:q atIndex:i];
    pthread_mutex_unlock(&_m);
    [q release];
    [self _wake];
}
- (void)cancelPerformSelector:(SEL)s target:(id)t argument:(id)a {
    pthread_mutex_lock(&_m);
    NSArray *snapshot = [_performs copy];
    pthread_mutex_unlock(&_m);
    for (_MWQueuedPerform *q in snapshot) if ([q matches:s target:t argument:a]) {
        pthread_mutex_lock(&_m);
        [_performs removeObjectIdenticalTo:q];
        pthread_mutex_unlock(&_m);
    }
    [snapshot release];
}
- (void)cancelPerformSelectorsWithTarget:(id)t { [self cancelPerformSelector:NULL target:t argument:nil]; }
- (void)_mwCancelDelayed:(SEL)s target:(id)t argument:(id)a {
    pthread_mutex_lock(&_m);
    NSArray *snapshot = [_timers copy];
    pthread_mutex_unlock(&_m);
    for (NSTimer *timer in snapshot) {
        if (![timer isKindOfClass:[NSTimer class]]) continue; /* manual source ticket */
        _MWQueuedPerform *q = [timer _mwCopyDelayedTarget:[_MWQueuedPerform class]];
        if (!q) continue;
        /* Matching may run user-defined isEqual:, and releasing a target
         * may call back into the run loop. Keep both outside the lock. */
        if ([q matches:s target:t argument:a]) {
            [timer invalidate];
        }
        [q release];
    }
    [snapshot release];
}
- (void)_addObserver:(_MWRunLoopObserver *)o mode:(NSString *)mode {
    if (!o || !o->_valid) return;
    pthread_mutex_lock(&_m);
    if (!_observers) _observers = [[NSMutableArray alloc] init];
    if (!o->_modes) o->_modes = [[NSMutableSet alloc] init];
    [o->_modes addObject:mode ?: NSDefaultRunLoopMode];
    if ([_observers indexOfObjectIdenticalTo:o] == NSNotFound) {
        NSUInteger i = 0;
        for (_MWRunLoopObserver *other in _observers) {
            if (other->_order > o->_order) break;
            ++i;
        }
        [_observers insertObject:o atIndex:i];
    }
    pthread_mutex_unlock(&_m);
}
- (void)_removeObserver:(_MWRunLoopObserver *)o mode:(NSString *)mode {
    if (!o) return;
    [o retain];
    pthread_mutex_lock(&_m);
    if (mode) [o->_modes removeObject:mode]; else [o->_modes removeAllObjects];
    if (![o->_modes count] || !o->_valid) [_observers removeObjectIdenticalTo:o];
    pthread_mutex_unlock(&_m);
    [o release];
}
- (void)_observe:(unsigned long)phase {
    pthread_mutex_lock(&_m);
    NSArray *observers = [_observers copy];
    pthread_mutex_unlock(&_m);
    for (_MWRunLoopObserver *o in observers) {
        if (!o->_valid || o->_firing || !(o->_act & phase) || !mode_matches(o->_modes,_mode)) continue;
        o->_firing = YES;
        o->_block(o,phase);
        o->_firing = NO;
        if (!o->_repeats || !o->_valid) { o->_valid = NO; [self _removeObserver:o mode:nil]; }
    }
    [observers release];
}
- (void)performInModes:(NSArray *)modes block:(void (^)(void))b { [self performBlock:b]; }
- (void)_signal { pthread_mutex_lock(&_m); _woken = YES; pthread_cond_signal(&_cv); pthread_mutex_unlock(&_m); }
- (void)_wake { [self _signal]; if (_isMain && _scion_main_wake) _scion_main_wake(); }
/* one pass: perform blocks, fire due timers, drain the main queue. Returns the number of things handled. */
- (int)_pass {
    int n = 0;
    [self _observe:2];  /* before timers */
    [self _observe:4];  /* before sources */
    NSTimeInterval t = now();
    NSArray *blocks = nil;
    NSArray *timers = nil;
    BOOL anyInvalid = NO;
    pthread_mutex_lock(&_m);
    if ([_blocks count]) { blocks = [[_blocks copy] autorelease]; [_blocks removeAllObjects]; }
    if ([_timers count]) {
        BOOL anyDue = NO;
        for (NSTimer *x in _timers) {
            if (![x isValid]) { anyInvalid = YES; }
            else if ([x _fireTime] <= t) { anyDue = YES; break; }
        }
        if (anyDue || anyInvalid) timers = [[_timers copy] autorelease];
    }
    NSArray *performs = [_performs count] ? [[_performs copy] autorelease] : nil;
    pthread_mutex_unlock(&_m);
    for (void (^b)(void) in blocks) { b(); n++; }
    // Callouts may cancel later requests or enter a nested loop.
    for (_MWQueuedPerform *q in performs) if (mode_matches(q->modes, _mode)) {
        pthread_mutex_lock(&_m);
        BOOL pending = [_performs indexOfObjectIdenticalTo:q] != NSNotFound;
        if (pending) [_performs removeObjectIdenticalTo:q];
        pthread_mutex_unlock(&_m);
        if (pending) { [q invoke:nil]; ++n; }
    }
    t = now();
    /* A preceding callback can remove a timer without invalidating it. */
    for (NSTimer *x in timers) {
        if ([x isKindOfClass:[NSTimer class]]) {
            pthread_mutex_lock(&_m);
            BOOL claimed = timer_scheduled(self,x,_mode) && [x _mwClaimFireAt:t ifDue:YES];
            pthread_mutex_unlock(&_m);
            if (claimed) { [x _mwInvokeClaimedFire]; ++n; }
        } else if ([self _mwContainsTimer:x mode:_mode] && [x _fireIfDue:t]) ++n;
        if (![x isValid] && objc_getAssociatedObject(x, &timerOwnerKey) == self)
            [self _mwRemoveTimer:x mode:nil];
    }
    if (_isMain) n += _scion_dispatch_drain_main();
    if (_isMain && _scion_ui_pump) n += _scion_ui_pump(); /* AppKit: window events while the app runs the run loop itself */
    return n;
}
/* An AppKit request may poll the host repeatedly before receiving an event.
 * Keep the same mode and nesting depth across those passes. */
- (NSString *)_mwEnterEventMode:(NSString *)m {
    NSString *old = _mode; _mode = m;
    [self _observe:1];
    return old;
}
- (void)_mwLeaveEventMode:(NSString *)old {
    [self _observe:128];
    _mode = old;
}
- (void)_mwBeforeWait {
    [self _observe:32];
    __atomic_store_n(&_waiting, YES, __ATOMIC_RELEASE);
}
- (void)_mwAfterWait {
    __atomic_store_n(&_waiting, NO, __ATOMIC_RELEASE);
    [self _observe:64];
}
- (BOOL)_mwIsWaiting { return __atomic_load_n(&_waiting, __ATOMIC_ACQUIRE); }
- (int)_passInMode:(NSString *)m {
    NSString *old = [self _mwEnterEventMode:m];
    int n = [self _pass];
    [self _mwLeaveEventMode:old];
    return n;
}
/* the next fire time of a timer that can fire in mode m (nil: any mode). A due timer of another mode must not count,
 * or a modal loop would spin until the modal session ends. */
- (NSTimeInterval)_mwNextTimerInMode:(NSString *)m includeSources:(BOOL)sources {
    NSTimeInterval next = 1e300;
    pthread_mutex_lock(&_m);
    for (NSTimer *x in _timers) {
        if (!sources && ![x isKindOfClass:[NSTimer class]]) continue;
        if (m && ![objc_getAssociatedObject(x, &timerModesKey) containsObject:m]) continue;
        if ([x isValid]) { NSTimeInterval date = [x _fireTime]; if (date < next) next = date; }
    }
    pthread_mutex_unlock(&_m);
    return next;
}
- (NSTimeInterval)_nextTimerInMode:(NSString *)m { return [self _mwNextTimerInMode:m includeSources:YES]; }
- (NSTimeInterval)_nextTimer { return [self _nextTimerInMode:nil]; }
/* CF callers distinguish a handled source from an idle loop that still has
 * work scheduled for a later date. NSRunLoop's Boolean result conflates them. */
enum { MWFinished = 1, MWStopped = 2, MWTimedOut = 3, MWHandled = 4 };
- (int)_mwRunMode:(NSString *)mode deadline:(NSTimeInterval)deadline single:(BOOL)single {
    NSString *old = [self _mwEnterEventMode:mode];
    int status = MWTimedOut;
    for (;;) {
        void *pool = objc_autoreleasePoolPush();
        int n = [self _pass];
        objc_autoreleasePoolPop(pool);
        if (_stop) { status = MWStopped; break; }
        if (n && single) { status = MWHandled; break; }
        NSTimeInterval t = now(), next = [self _nextTimerInMode:mode];
        if (!_isMain && next > 1e299) {
            pthread_mutex_lock(&_m);
            BOOL empty = ![_blocks count]; /* next already excludes timers of other modes */
            pthread_mutex_unlock(&_m);
            if (empty) { status = MWFinished; break; }
        }
        if (t >= deadline) break;
        if (n) continue; /* a source may have signaled another during its callback */
        NSTimeInterval wait = (next < deadline ? next : deadline) - t;
        if (_isMain && _scion_ui_pump && wait > 0.001) wait = 0.001;        /* AppKit: poll window events */
        if (wait > 3600) wait = 3600;
        if (wait > 0) {
            struct timespec ts = {(int64_t)wait, (int64_t)((wait - (int64_t)wait) * 1e9)};
            [self _mwBeforeWait];
            pthread_mutex_lock(&_m);
            if (![_blocks count] && !_woken) pthread_cond_timedwait_relative_np(&_cv, &_m, &ts);
            _woken = NO;
            pthread_mutex_unlock(&_m);
            [self _mwAfterWait];
        }
    }
    [self _mwLeaveEventMode:old];
    return status;
}
- (BOOL)runMode:(NSString *)mode beforeDate:(NSDate *)limit {
    NSTimeInterval deadline = limit ? [limit timeIntervalSinceReferenceDate] : 0;
    return [self _mwRunMode:mode deadline:deadline single:YES] != MWFinished;
}
- (int)_mwRunCFMode:(NSString *)mode seconds:(NSTimeInterval)seconds single:(BOOL)single {
    BOOL outerStop = _stop;
    _stop = NO;
    int result = [self _mwRunMode:mode deadline:now() + seconds single:single];
    _stop = outerStop;
    return result;
}
- (void)runUntilDate:(NSDate *)d {
    _stop = NO;
    while ([d timeIntervalSinceNow] > 0 && !_stop) if (![self runMode:NSDefaultRunLoopMode beforeDate:d]) break;
    _stop = NO;
}
- (void)run { _stop = NO; while (!_stop && [self runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]]) {} _stop = NO; }
- (void)acceptInputForMode:(NSString *)m beforeDate:(NSDate *)d { [self runMode:m beforeDate:d]; }
- (void)_stop { _stop = YES; [self _wake]; }
/* CFRunLoopRun. With nothing to run (a thread that waits for a source scion does not implement, such as a
 * DiskArbitration session), it sleeps until something is added or it is stopped instead of spinning. */
- (void)_runUntilStopped {
    _stop = NO;
    while (!_stop) if (![self runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]]) {
        pthread_mutex_lock(&_m);
        while (!_stop && !_woken && ![_blocks count]) pthread_cond_wait(&_cv, &_m);   /* woken: a block, a timer, a stop */
        _woken = NO;
        pthread_mutex_unlock(&_m);
    }
    _stop = NO;
}
@end

/* CoreFoundation run loop entry points (a CFRunLoopRef is the NSRunLoop) */
CFRunLoopRef CFRunLoopGetCurrent(void) { return (CFRunLoopRef)[NSRunLoop currentRunLoop]; }
CFRunLoopRef CFRunLoopGetMain(void) { return (CFRunLoopRef)[NSRunLoop mainRunLoop]; }
void CFRunLoopRun(void) { [[NSRunLoop currentRunLoop] _runUntilStopped]; }
void CFRunLoopStop(CFRunLoopRef rl) { [(NSRunLoop *)(rl ? (id)rl : [NSRunLoop currentRunLoop]) _stop]; }
void CFRunLoopWakeUp(CFRunLoopRef rl) { [(NSRunLoop *)rl _wake]; }
int CFRunLoopRunInMode(CFRunLoopMode mode, CFTimeInterval seconds, unsigned char returnAfterSource) {
    return [[NSRunLoop currentRunLoop] _mwRunCFMode:(NSString *)mode seconds:seconds single:returnAfterSource];
}
void CFRunLoopPerformBlock(CFRunLoopRef rl, CFTypeRef mode, void (^b)(void)) { [(NSRunLoop *)rl performBlock:b]; }
unsigned char CFRunLoopIsWaiting(CFRunLoopRef rl) { return [(NSRunLoop *)rl _mwIsWaiting]; }
void *CFRunLoopObserverCreateWithHandler(void *alloc, unsigned long activities, unsigned char repeats, long order, void (^b)(void *obs, unsigned long act)) {
    _MWRunLoopObserver *o = [[_MWRunLoopObserver alloc] init];
    o->_order = order;
    o->_act = activities; o->_repeats = repeats; o->_valid = YES; o->_block = (void (^)(id, unsigned long))[b copy];
    return o;
}
void CFRunLoopAddObserver(CFRunLoopRef rl, void *obs, CFTypeRef mode) { [(NSRunLoop *)rl _addObserver:obs mode:(NSString *)mode]; }
void CFRunLoopRemoveObserver(CFRunLoopRef rl, void *obs, CFTypeRef mode) { [(NSRunLoop *)rl _removeObserver:obs mode:(NSString *)mode]; }
void CFRunLoopObserverInvalidate(void *obs) { ((_MWRunLoopObserver *)obs)->_valid = NO; }

/* ================================================================ perform-selector helpers */
@implementation NSObject (NSThreadPerformAdditions)
- (void)performSelectorOnMainThread:(SEL)s withObject:(id)o waitUntilDone:(BOOL)w {
    if (w && [NSThread isMainThread]) { ((id (*)(id, SEL, id))objc_msgSend)(self, s, o); return; }
    [self retain]; [o retain];
    void (^b)(void) = ^{ ((id (*)(id, SEL, id))objc_msgSend)(self, s, o); [o release]; [self release]; };
    if (w) dispatch_sync(MAIN_Q, b); else dispatch_async(MAIN_Q, b);
}
- (void)performSelectorOnMainThread:(SEL)s withObject:(id)o waitUntilDone:(BOOL)w modes:(NSArray *)m { [self performSelectorOnMainThread:s withObject:o waitUntilDone:w]; }
- (void)performSelectorInBackground:(SEL)s withObject:(id)o { [NSThread detachNewThreadSelector:s toTarget:self withObject:o]; }
- (void)performSelector:(SEL)s withObject:(id)o afterDelay:(NSTimeInterval)d {
    [self performSelector:s withObject:o afterDelay:d inModes:@[NSDefaultRunLoopMode]];
}
- (void)performSelector:(SEL)s withObject:(id)o afterDelay:(NSTimeInterval)d inModes:(NSArray *)m {
    if (!s) return;
    _MWQueuedPerform *q = [_MWQueuedPerform new];
    q->target = [self retain]; q->argument = [o retain]; q->selector = s;
    NSTimer *timer = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:d] interval:d
                                                target:q selector:@selector(invokeDelayed:) userInfo:nil repeats:NO];
    [q release];
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    for (NSString *mode in (m.count ? m : @[NSDefaultRunLoopMode])) [loop addTimer:timer forMode:mode];
    [timer release];
}
+ (void)cancelPreviousPerformRequestsWithTarget:(id)t {
    [[NSRunLoop currentRunLoop] _mwCancelDelayed:NULL target:t argument:nil];
}
+ (void)cancelPreviousPerformRequestsWithTarget:(id)t selector:(SEL)s object:(id)o {
    [[NSRunLoop currentRunLoop] _mwCancelDelayed:s target:t argument:o];
}
@end

/* ================================================================ NSNotification / NSNotificationCenter */
@implementation NSNotification { NSString *_name; id _object; NSDictionary *_info; }
+ (instancetype)notificationWithName:(NSString *)n object:(id)o { return [self notificationWithName:n object:o userInfo:nil]; }
+ (instancetype)notificationWithName:(NSString *)n object:(id)o userInfo:(NSDictionary *)u { return [[[self alloc] initWithName:n object:o userInfo:u] autorelease]; }
- (instancetype)initWithName:(NSString *)n object:(id)o userInfo:(NSDictionary *)u { _name = [n copy]; _object = [o retain]; _info = [u copy]; return self; }
- (void)dealloc { [_name release]; [_object release]; [_info release]; [super dealloc]; }
- (NSString *)name { return _name; }
- (id)object { return _object; }
- (NSDictionary *)userInfo { return _info; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSString *)description { return [NSString stringWithFormat:@"NSConcreteNotification %p {name = %@}", self, _name]; }
@end

@interface __NSObserver : NSObject { @public id _weak; SEL _sel; NSString *_name; void *_object; void (^_block)(NSNotification *); NSOperationQueue *_queue; } @end
@implementation __NSObserver
- (void)dealloc { objc_destroyWeak(&_weak); [_name release]; [_queue release]; if (_block) _Block_release(_block); [super dealloc]; }
@end
@implementation NSNotificationCenter { NSMutableArray *_obs; pthread_mutex_t _m; }
+ (NSNotificationCenter *)defaultCenter { static NSNotificationCenter *c; if (!c) c = [[NSNotificationCenter alloc] init]; return c; }
- (instancetype)init { _obs = [[NSMutableArray alloc] init]; return self; }
- (void)_add:(__NSObserver *)o { pthread_mutex_lock(&_m); [_obs addObject:o]; pthread_mutex_unlock(&_m); }
- (void)addObserver:(id)obs selector:(SEL)s name:(NSString *)n object:(id)obj {
    __NSObserver *o = [[__NSObserver alloc] init];
    objc_storeWeak(&o->_weak, obs); o->_sel = s; o->_name = [n copy]; o->_object = obj;
    [self _add:o]; [o release];
}
- (id)addObserverForName:(NSString *)n object:(id)obj queue:(NSOperationQueue *)q usingBlock:(void (^)(NSNotification *))b {
    __NSObserver *o = [[__NSObserver alloc] init];
    o->_name = [n copy]; o->_object = obj; o->_block = _Block_copy(b); o->_queue = [q retain];
    [self _add:o];
    return [o autorelease];   /* the token: pass it to -removeObserver: */
}
/* what goes away is released after the lock: removed observers (their blocks and what those hold) and the observing
   objects it looked at, whose last reference may be the one taken here. Their deallocs may remove observers
   themselves (a Swift deinit often does) */
- (void)removeObserver:(id)obs name:(NSString *)n object:(id)obj {
    NSMutableArray *gone = nil;
    pthread_mutex_lock(&_m);
    for (NSInteger i = (NSInteger)[_obs count] - 1; i >= 0; i--) {
        __NSObserver *o = [_obs objectAtIndex:(NSUInteger)i];
        id w = objc_loadWeakRetained(&o->_weak);
        BOOL match = (o == obs || w == obs) && (!n || [n isEqual:o->_name]) && (!obj || obj == o->_object);
        if (w || match) { if (!gone) gone = [[NSMutableArray alloc] init]; }
        if (w) { [gone addObject:w]; [w release]; }
        if (match) { [gone addObject:o]; [_obs removeObjectAtIndex:(NSUInteger)i]; }
    }
    pthread_mutex_unlock(&_m);
    [gone release];
}
- (void)removeObserver:(id)obs { [self removeObserver:obs name:nil object:nil]; }
- (void)postNotification:(NSNotification *)note {
    pthread_mutex_lock(&_m);
    NSArray *list = [[_obs copy] autorelease];
    pthread_mutex_unlock(&_m);
    NSString *n = [note name]; id obj = [note object];
    BOOL hasDead = NO;
    for (__NSObserver *o in list) {
        if ((o->_name && ![o->_name isEqual:n]) || (o->_object && o->_object != obj)) continue;
        if (o->_block) {
            NSOperationQueue *q = o->_queue;
            if (!q || (q == [NSOperationQueue mainQueue] && [NSThread isMainThread]) || q == [NSOperationQueue currentQueue]) o->_block(note);
            else { NSBlockOperation *op = [NSBlockOperation blockOperationWithBlock:^{ o->_block(note); }]; [q addOperations:[NSArray arrayWithObject:op] waitUntilFinished:YES]; }
        } else {
            id w = objc_loadWeakRetained(&o->_weak);
            if (w) { ((id (*)(id, SEL, id))objc_msgSend)(w, o->_sel, note); [w release]; }
            else hasDead = YES;
        }
    }
    if (hasDead) {
        pthread_mutex_lock(&_m);
        for (NSInteger i = (NSInteger)[_obs count] - 1; i >= 0; i--) {
            __NSObserver *o = [_obs objectAtIndex:(NSUInteger)i];
            if (!o->_block) {
                id w = objc_loadWeakRetained(&o->_weak);
                if (!w) [_obs removeObjectAtIndex:(NSUInteger)i];
                else [w release];
            }
        }
        pthread_mutex_unlock(&_m);
    }
}
- (void)postNotificationName:(NSString *)n object:(id)o { [self postNotification:[NSNotification notificationWithName:n object:o userInfo:nil]]; }
- (void)postNotificationName:(NSString *)n object:(id)o userInfo:(NSDictionary *)u { [self postNotification:[NSNotification notificationWithName:n object:o userInfo:u]]; }
@end

/* ================================================================ NSOperation / NSBlockOperation / NSOperationQueue */
@implementation NSOperation { @protected BOOL _cancelled, _executing, _finished; void (^_completion)(void); NSMutableArray *_deps; NSCondition *_done; NSString *_name; NSInteger _prio; }
- (instancetype)init { _done = [[NSCondition alloc] init]; _deps = [[NSMutableArray alloc] init]; return self; }
- (void)dealloc { [_done release]; [_deps release]; [_name release]; if (_completion) _Block_release(_completion); [super dealloc]; }
- (void)main { }
- (void)start {
    for (NSOperation *d in [[_deps copy] autorelease]) [d waitUntilFinished];   /* ponytail: dependencies wait inside the worker */
    _executing = YES;
    if (!_cancelled) { void *pool = objc_autoreleasePoolPush(); [self main]; objc_autoreleasePoolPop(pool); }
    _executing = NO;
    [_done lock]; _finished = YES; [_done broadcast]; [_done unlock];
    if (_completion) _completion();
}
- (void)cancel { _cancelled = YES; }
- (BOOL)isCancelled { return _cancelled; }
- (BOOL)isExecuting { return _executing; }
- (BOOL)isFinished { return _finished; }
- (BOOL)isReady { return YES; }
- (BOOL)isConcurrent { return NO; }
- (BOOL)isAsynchronous { return NO; }
- (void)waitUntilFinished { [_done lock]; while (!_finished) [_done wait]; [_done unlock]; }
- (void)addDependency:(NSOperation *)o { [_deps addObject:o]; }
- (void)removeDependency:(NSOperation *)o { [_deps removeObjectIdenticalTo:o]; }
- (NSArray *)dependencies { return [[_deps copy] autorelease]; }
- (void (^)(void))completionBlock { return _completion; }
- (void)setCompletionBlock:(void (^)(void))b { if (_completion) _Block_release(_completion); _completion = b ? _Block_copy(b) : 0; }
- (NSString *)name { return _name; }
- (void)setName:(NSString *)n { [_name release]; _name = [n copy]; }
- (NSInteger)queuePriority { return _prio; }
- (void)setQueuePriority:(NSInteger)p { _prio = p; }
- (void)setQualityOfService:(NSInteger)q { }
@end
@implementation NSBlockOperation { NSMutableArray *_blocks; }
+ (instancetype)blockOperationWithBlock:(void (^)(void))b { NSBlockOperation *o = [[[self alloc] init] autorelease]; [o addExecutionBlock:b]; return o; }
- (void)addExecutionBlock:(void (^)(void))b { if (!_blocks) _blocks = [[NSMutableArray alloc] init]; id c = [b copy]; [_blocks addObject:c]; [c release]; }
- (NSArray *)executionBlocks { return [[_blocks copy] autorelease]; }
- (void)dealloc { [_blocks release]; [super dealloc]; }
- (void)main { for (void (^b)(void) in _blocks) b(); }
@end

static unsigned long current_q_key;
@implementation NSOperationQueue { dq_t _q; dg_t _g; NSInteger _max; NSString *_name; BOOL _suspended, _isMain; NSMutableArray *_ops; pthread_mutex_t _m; }
+ (void)_mwSetup { pthread_key_create(&current_q_key, 0); }
+ (NSOperationQueue *)mainQueue {
    static NSOperationQueue *m;
    if (!m) { m = [[NSOperationQueue alloc] init]; m->_q = MAIN_Q; m->_isMain = YES; m->_max = 1; m->_name = @"NSOperationQueue Main Queue"; }
    return m;
}
+ (NSOperationQueue *)currentQueue { NSOperationQueue *q = pthread_getspecific(current_q_key); return q ? q : ([NSThread isMainThread] ? [self mainQueue] : nil); }
- (instancetype)init { _max = -1; _g = dispatch_group_create(); _ops = [[NSMutableArray alloc] init]; return self; }
- (dq_t)_dq {
    if (!_q) _q = _max == 1 ? dispatch_queue_create("NSOperationQueue", 0) : dispatch_get_global_queue(0, 0); /* ponytail: max>1 not throttled */
    return _q;
}
- (void)addOperation:(NSOperation *)op {
    [op retain];
    pthread_mutex_lock(&_m); [_ops addObject:op]; pthread_mutex_unlock(&_m);
    dispatch_group_async(_g, [self _dq], ^{
        void *prev = pthread_getspecific(current_q_key); pthread_setspecific(current_q_key, self);
        [op start];
        pthread_setspecific(current_q_key, prev);
        pthread_mutex_lock(&_m); [_ops removeObjectIdenticalTo:op]; pthread_mutex_unlock(&_m);
        [op release];
    });
}
- (void)addOperations:(NSArray *)ops waitUntilFinished:(BOOL)w {
    for (NSOperation *o in ops) [self addOperation:o];
    if (w) for (NSOperation *o in ops) [o waitUntilFinished];
}
- (void)addOperationWithBlock:(void (^)(void))b { [self addOperation:[NSBlockOperation blockOperationWithBlock:b]]; }
- (void)addBarrierBlock:(void (^)(void))b { [self waitUntilAllOperationsAreFinished]; [self addOperationWithBlock:b]; } /* ponytail: blocks the caller */
- (void)waitUntilAllOperationsAreFinished {
    if (_isMain) { while ([self operationCount]) { if ([NSThread isMainThread]) _scion_dispatch_drain_main(); else usleep(1000); } return; }
    dispatch_group_wait(_g, ~0ull);
}
- (void)cancelAllOperations { pthread_mutex_lock(&_m); for (NSOperation *o in _ops) [o cancel]; pthread_mutex_unlock(&_m); }
- (NSUInteger)operationCount { pthread_mutex_lock(&_m); NSUInteger n = [_ops count]; pthread_mutex_unlock(&_m); return n; }
- (NSArray *)operations { pthread_mutex_lock(&_m); NSArray *a = [[_ops copy] autorelease]; pthread_mutex_unlock(&_m); return a; }
- (NSInteger)maxConcurrentOperationCount { return _max; }
- (void)setMaxConcurrentOperationCount:(NSInteger)n { if (!_isMain && !_q) _max = n; }
- (NSString *)name { return _name; }
- (void)setName:(NSString *)n { [_name release]; _name = [n copy]; }
- (BOOL)isSuspended { return _suspended; }
- (void)setSuspended:(BOOL)s { _suspended = s; } /* ponytail: suspension is not enforced */
- (void)setQualityOfService:(NSInteger)q { }
- (dq_t)underlyingQueue { return [self _dq]; }
- (void)setUnderlyingQueue:(dq_t)q { _q = q; }
@end

/* ================================================================ NSHashTable (weak or strong object sets) */
enum { PF_STRONG = 0, PF_OPAQUE = 2, PF_WEAK = 5, PF_COPYIN = 1 << 16, PF_OBJECT_PERSONALITY = 0, PF_POINTER_PERSONALITY = 1 << 9 };
@implementation NSHashTable { id **_slots; NSUInteger _n, _cap; NSUInteger _opt; unsigned long _mut; }
+ (NSHashTable *)weakObjectsHashTable { return [[[self alloc] initWithOptions:PF_WEAK capacity:0] autorelease]; }
+ (NSHashTable *)hashTableWithOptions:(NSUInteger)o { return [[[self alloc] initWithOptions:o capacity:0] autorelease]; }
+ (NSHashTable *)hashTableWithWeakObjects { return [self weakObjectsHashTable]; }
- (instancetype)init { return [self initWithOptions:PF_STRONG capacity:0]; }
- (instancetype)initWithOptions:(NSUInteger)o capacity:(NSUInteger)c { _opt = o; return self; }
- (BOOL)_weak { return (_opt & 0xFF) == PF_WEAK; }
- (id)_get:(NSUInteger)i { return [self _weak] ? [objc_loadWeakRetained(_slots[i]) autorelease] : *_slots[i]; }
- (void)_compact {
    for (NSUInteger i = 0; i < _n;) {
        if ([self _weak] && !*_slots[i]) { objc_destroyWeak(_slots[i]); free(_slots[i]); _slots[i] = _slots[--_n]; _mut++; } else i++;
    }
}
- (BOOL)_same:(id)a as:(id)b { return a == b || (!(_opt & PF_POINTER_PERSONALITY) && [a isEqual:b]); }
- (NSInteger)_find:(id)o { [self _compact]; for (NSUInteger i = 0; i < _n; i++) if ([self _same:[self _get:i] as:o]) return (NSInteger)i; return -1; }
- (void)addObject:(id)o {
    if (!o || [self _find:o] >= 0) return;
    if (_n == _cap) { _cap = _cap * 2 + 8; _slots = realloc(_slots, _cap * sizeof(id *)); }
    id *box = calloc(1, sizeof(id));
    if ([self _weak]) objc_storeWeak(box, o); else *box = (_opt & PF_COPYIN) ? [o copy] : [o retain];
    _slots[_n++] = box; _mut++;
}
- (void)removeObject:(id)o {
    NSInteger i = [self _find:o]; if (i < 0) return;
    if ([self _weak]) objc_destroyWeak(_slots[i]); else [*_slots[i] release];
    free(_slots[i]); _slots[i] = _slots[--_n]; _mut++;
}
- (void)removeAllObjects { while (_n) { if ([self _weak]) objc_destroyWeak(_slots[_n - 1]); else [*_slots[_n - 1] release]; free(_slots[--_n]); } _mut++; }
- (void)dealloc { [self removeAllObjects]; free(_slots); [super dealloc]; }
- (BOOL)containsObject:(id)o { return o && [self _find:o] >= 0; }
- (id)member:(id)o { NSInteger i = o ? [self _find:o] : -1; return i >= 0 ? [self _get:(NSUInteger)i] : nil; }
- (NSUInteger)count { [self _compact]; return _n; }
- (NSArray *)allObjects { NSMutableArray *a = [NSMutableArray array]; [self _compact]; for (NSUInteger i = 0; i < _n; i++) { id o = [self _get:i]; if (o) [a addObject:o]; } return a; }
- (id)anyObject { return [[self allObjects] firstObject]; }
- (NSSet *)setRepresentation { return [NSSet setWithArray:[self allObjects]]; }
- (NSEnumerator *)objectEnumerator { return [[self allObjects] objectEnumerator]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n {
    /* ponytail: iterates a snapshot (kept in extra[0]); mutating the table while enumerating is allowed */
    if (!s->state) { s->extra[0] = (unsigned long)[[self allObjects] retain]; s->state = 1; }
    NSArray *a = (NSArray *)s->extra[0];
    if (!a) return 0;
    NSUInteger i = s->state - 1, k = 0, total = [a count];
    while (k < n && i + k < total) { b[k] = [a objectAtIndex:i + k]; k++; }
    s->state += k; s->itemsPtr = b; s->mutationsPtr = &s->extra[1];
    if (!k) { [a autorelease]; s->extra[0] = 0; }
    return k;
}
- (id)copyWithZone:(NSZone *)z { NSHashTable *h = [[NSHashTable alloc] initWithOptions:_opt capacity:0]; for (id o in [self allObjects]) [h addObject:o]; return h; }
@end

/* ================================================================ NSMapTable (weak or strong keys and values; keys are not copied)
 * ponytail: linear search, fine for the caches apps keep in them; a hash index if one grows large */
@implementation NSMapTable { id **_k, **_v; NSUInteger _n, _cap, _ko, _vo; }
+ (NSMapTable *)mapTableWithKeyOptions:(NSUInteger)k valueOptions:(NSUInteger)v { return [[[self alloc] initWithKeyOptions:k valueOptions:v capacity:0] autorelease]; }
+ (NSMapTable *)strongToStrongObjectsMapTable { return [self mapTableWithKeyOptions:PF_STRONG valueOptions:PF_STRONG]; }
+ (NSMapTable *)strongToWeakObjectsMapTable { return [self mapTableWithKeyOptions:PF_STRONG valueOptions:PF_WEAK]; }
+ (NSMapTable *)weakToStrongObjectsMapTable { return [self mapTableWithKeyOptions:PF_WEAK valueOptions:PF_STRONG]; }
+ (NSMapTable *)weakToWeakObjectsMapTable { return [self mapTableWithKeyOptions:PF_WEAK valueOptions:PF_WEAK]; }
- (instancetype)init { return [self initWithKeyOptions:PF_STRONG valueOptions:PF_STRONG capacity:0]; }
- (instancetype)initWithKeyOptions:(NSUInteger)k valueOptions:(NSUInteger)v capacity:(NSUInteger)c { _ko = k; _vo = v; return self; }
static id *mt_box(id o, NSUInteger opt) {
    id *b = calloc(1, sizeof(id));
    if ((opt & 0xFF) == PF_WEAK) objc_storeWeak(b, o); else *b = (opt & PF_COPYIN) ? [o copy] : [o retain];
    return b;
}
static void mt_free(id *b, NSUInteger opt) { if ((opt & 0xFF) == PF_WEAK) objc_destroyWeak(b); else [*b release]; free(b); }
static id mt_get(id *b, NSUInteger opt) { return (opt & 0xFF) == PF_WEAK ? [objc_loadWeakRetained(b) autorelease] : *b; }
- (void)_drop:(NSUInteger)i { mt_free(_k[i], _ko); mt_free(_v[i], _vo); _n--; _k[i] = _k[_n]; _v[i] = _v[_n]; }
- (void)_compact { for (NSUInteger i = 0; i < _n;) if (!mt_get(_k[i], _ko) || !mt_get(_v[i], _vo)) [self _drop:i]; else i++; }
- (NSInteger)_find:(id)key {
    [self _compact];
    BOOL ptr = (_ko & PF_POINTER_PERSONALITY) != 0;
    for (NSUInteger i = 0; i < _n; i++) { id k = mt_get(_k[i], _ko); if (k == key || (!ptr && [k isEqual:key])) return (NSInteger)i; }
    return -1;
}
- (id)objectForKey:(id)key { NSInteger i = key ? [self _find:key] : -1; return i >= 0 ? mt_get(_v[i], _vo) : nil; }
- (void)setObject:(id)o forKey:(id)key {
    if (!key) return;
    if (!o) { [self removeObjectForKey:key]; return; }
    NSInteger i = [self _find:key];
    if (i >= 0) { id *nb = mt_box(o, _vo); mt_free(_v[i], _vo); _v[i] = nb; return; }
    if (_n == _cap) { _cap = _cap * 2 + 8; _k = realloc(_k, _cap * sizeof(id *)); _v = realloc(_v, _cap * sizeof(id *)); }
    _k[_n] = mt_box(key, _ko); _v[_n] = mt_box(o, _vo); _n++;
}
- (void)removeObjectForKey:(id)key { NSInteger i = key ? [self _find:key] : -1; if (i >= 0) [self _drop:(NSUInteger)i]; }
- (void)removeAllObjects { while (_n) [self _drop:_n - 1]; }
- (void)dealloc { [self removeAllObjects]; free(_k); free(_v); [super dealloc]; }
- (NSUInteger)count { [self _compact]; return _n; }
- (NSArray *)_keys { NSMutableArray *a = [NSMutableArray array]; [self _compact]; for (NSUInteger i = 0; i < _n; i++) [a addObject:mt_get(_k[i], _ko)]; return a; }
- (NSEnumerator *)keyEnumerator { return [[self _keys] objectEnumerator]; }
- (NSEnumerator *)objectEnumerator { NSMutableArray *a = [NSMutableArray array]; [self _compact]; for (NSUInteger i = 0; i < _n; i++) [a addObject:mt_get(_v[i], _vo)]; return [a objectEnumerator]; }
- (NSDictionary *)dictionaryRepresentation { NSMutableDictionary *d = [NSMutableDictionary dictionary]; [self _compact]; for (NSUInteger i = 0; i < _n; i++) [d setObject:mt_get(_v[i], _vo) forKey:mt_get(_k[i], _ko)]; return d; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n {
    if (!s->state) { s->extra[0] = (unsigned long)[[self _keys] retain]; s->state = 1; }
    NSArray *a = (NSArray *)s->extra[0];
    if (!a) return 0;
    NSUInteger i = s->state - 1, k = 0, total = [a count];
    while (k < n && i + k < total) { b[k] = [a objectAtIndex:i + k]; k++; }
    s->state += k; s->itemsPtr = b; s->mutationsPtr = &s->extra[1];
    if (!k) { [a autorelease]; s->extra[0] = 0; }
    return k;
}
- (id)copyWithZone:(NSZone *)z {
    NSMapTable *m = [[NSMapTable alloc] initWithKeyOptions:_ko valueOptions:_vo capacity:0];
    [self _compact];
    for (NSUInteger i = 0; i < _n; i++) [m setObject:mt_get(_v[i], _vo) forKey:mt_get(_k[i], _ko)];
    return m;
}
@end

/* Public ordinary decimal/currency/percent formats used by numeric fields.
 * Locale defaults are the existing Foundation locale model; no full ICU or
 * localized non-Latin digit repertoire is implied. */
static BOOL mw_field_integer(NSNumber *n,BOOL *neg,uint64_t *mag){
    const char *t=[n objCType];if(!t||!*t||!strchr("cCsSiIlLqQB",*t))return NO;
    if(strchr("CSILQB",*t)){*neg=NO;*mag=[n unsignedLongLongValue];}
    else {long long v=[n longLongValue];*neg=v<0;*mag=*neg?0ull-(uint64_t)v:(uint64_t)v;}
    return YES;
}
static NSComparisonResult mw_field_compare(NSNumber *a,NSNumber *b){
    BOOL na,nb;uint64_t ma,mb;
    if(mw_field_integer(a,&na,&ma)&&mw_field_integer(b,&nb,&mb)){
        if(na!=nb)return na?NSOrderedAscending:NSOrderedDescending;
        if(ma==mb)return NSOrderedSame;
        return ((ma<mb)!=na)?NSOrderedAscending:NSOrderedDescending;
    }
    double x=[a doubleValue],y=[b doubleValue];return x<y?NSOrderedAscending:x>y?NSOrderedDescending:NSOrderedSame;
}
@implementation NSNumberFormatter {
    NSUInteger _style,_minFrac,_maxFrac,_minInt,_maxInt,_groupSize;
    BOOL _grouping,_groupingSet,_allowsFloats,_minFracSet,_maxFracSet;
    NSLocale *_locale; NSString *_gsep,*_dsep,*_currency; NSNumber *_minimum,*_maximum;
}
- (instancetype)init {if((self=[super init])){_minInt=1;_maxInt=42;_groupSize=3;_allowsFloats=YES;}return self;}
- (void)dealloc {[_locale release];[_gsep release];[_dsep release];[_currency release];[_minimum release];[_maximum release];[super dealloc];}
- (id)copyWithZone:(NSZone *)z {
    NSNumberFormatter *f=[[NSNumberFormatter allocWithZone:z]init];
    f->_style=_style;f->_minFrac=_minFrac;f->_maxFrac=_maxFrac;f->_minInt=_minInt;f->_maxInt=_maxInt;f->_groupSize=_groupSize;
    f->_grouping=_grouping;f->_groupingSet=_groupingSet;f->_allowsFloats=_allowsFloats;f->_minFracSet=_minFracSet;f->_maxFracSet=_maxFracSet;
    f->_locale=[_locale copy];f->_gsep=[_gsep copy];f->_dsep=[_dsep copy];f->_currency=[_currency copy];
    f->_minimum=[_minimum copy];f->_maximum=[_maximum copy];return f;
}
- (NSLocale *)locale {return _locale?:[NSLocale currentLocale];}
- (void)setLocale:(NSLocale *)l {NSLocale *v=[l copy];[_locale release];_locale=v;}
- (NSUInteger)numberStyle {return _style;}
- (NSUInteger)_mwCurrencyDigits {return [[[self locale] currencyCode]isEqual:@"JPY"]?0:2;}
- (void)setNumberStyle:(NSUInteger)s {_style=s;if(!_groupingSet)_grouping=s==1||s==2||s==3;}
- (BOOL)usesGroupingSeparator {return _grouping;}
- (void)setUsesGroupingSeparator:(BOOL)v {_grouping=v;_groupingSet=YES;}
- (BOOL)allowsFloats {return _allowsFloats;}
- (void)setAllowsFloats:(BOOL)v {_allowsFloats=v;}
- (NSString *)groupingSeparator {return _gsep?:[[self locale] groupingSeparator];}
- (void)setGroupingSeparator:(NSString *)s {NSString *v=[s copy];[_gsep release];_gsep=v;}
- (NSString *)decimalSeparator {return _dsep?:[[self locale] decimalSeparator];}
- (void)setDecimalSeparator:(NSString *)s {NSString *v=[s copy];[_dsep release];_dsep=v;}
- (NSString *)currencySymbol {return _currency?:[[self locale] currencySymbol];}
- (void)setCurrencySymbol:(NSString *)s {NSString *v=[s copy];[_currency release];_currency=v;}
- (NSUInteger)groupingSize {return _groupSize;}
- (void)setGroupingSize:(NSUInteger)n {_groupSize=n;}
- (NSUInteger)minimumIntegerDigits {return _minInt;}
- (void)setMinimumIntegerDigits:(NSUInteger)n {_minInt=MIN(n,400);if(_maxInt<_minInt)_maxInt=_minInt;}
- (NSUInteger)maximumIntegerDigits {return _maxInt;}
- (void)setMaximumIntegerDigits:(NSUInteger)n {_maxInt=MIN(n,400);if(_minInt>_maxInt)_minInt=_maxInt;}
- (NSUInteger)minimumFractionDigits {return _minFracSet?_minFrac:(_style==2?[self _mwCurrencyDigits]:0);}
- (NSUInteger)maximumFractionDigits {return _maxFracSet?_maxFrac:(_style==2?[self _mwCurrencyDigits]:_style==1?3:0);}
- (void)setMinimumFractionDigits:(NSUInteger)n {_minFrac=MIN(n,100);_minFracSet=YES;if([self maximumFractionDigits]<_minFrac){_maxFrac=_minFrac;_maxFracSet=YES;}}
- (void)setMaximumFractionDigits:(NSUInteger)n {_maxFrac=MIN(n,100);_maxFracSet=YES;if([self minimumFractionDigits]>_maxFrac){_minFrac=_maxFrac;_minFracSet=YES;}}
- (NSNumber *)minimum {return _minimum;}
- (void)setMinimum:(NSNumber *)n {NSNumber *v=[n copy];[_minimum release];_minimum=v;}
- (NSNumber *)maximum {return _maximum;}
- (void)setMaximum:(NSNumber *)n {NSNumber *v=[n copy];[_maximum release];_maximum=v;}
- (BOOL)_mwSuffixCurrency {return [[[self locale] languageCode]isEqual:@"de"];}
- (NSString *)stringFromNumber:(NSNumber *)num {
    if(![num isKindOfClass:[NSNumber class]]||_style>3)return nil;
    double v=[num doubleValue];if(!__builtin_isfinite(v))return __builtin_isnan(v)?@"NaN":v<0?@"−∞":@"+∞";
    char buf[512];BOOL neg=v<0;NSUInteger maxf=[self maximumFractionDigits],minf=MIN([self minimumFractionDigits],maxf);
    const char *type=[num objCType];BOOL exact=type&&strchr("cCsSiIlLqQB",type[0])&&_style!=3;
    int wrote;
    if(exact){
        if(type[0]=='C'||type[0]=='S'||type[0]=='I'||type[0]=='L'||type[0]=='Q'||type[0]=='B'){
            wrote=snprintf(buf,sizeof buf,"%llu",[num unsignedLongLongValue]);neg=NO;
        }else{
            long long k=[num longLongValue];neg=k<0;
            unsigned long long mag=neg?0ull-(unsigned long long)k:(unsigned long long)k;
            wrote=snprintf(buf,sizeof buf,"%llu",mag);
        }
    }else{
        if(_style==3)v*=100;if(!__builtin_isfinite(v))return nil;
        wrote=snprintf(buf,sizeof buf,"%.*f",(int)maxf,__builtin_fabs(v));
    }
    if(wrote<0||(NSUInteger)wrote>=sizeof buf)return nil;
    char *dot=strchr(buf,'.');NSUInteger len=dot?(NSUInteger)(dot-buf):strlen(buf),fr=dot?strlen(dot+1):0;
    while(fr>minf&&dot[fr]=='0')fr--;
    NSUInteger start=len>_maxInt?len-_maxInt:0,keep=len-start,pad=_minInt>keep?_minInt-keep:0;
    NSMutableString *s=[NSMutableString string];
    if(neg&&strspn(buf,"0.")!=strlen(buf))[s appendString:@"-"];
    BOOL curr=_style==2,suffix=curr&&[self _mwSuffixCurrency];
    if(curr&&!suffix)[s appendString:[self currencySymbol]];
    for(NSUInteger i=0;i<pad+keep;i++){
        [s appendFormat:@"%c",i<pad?'0':buf[start+i-pad]];
        NSUInteger remaining=pad+keep-i-1;
        if(_grouping&&_groupSize&&remaining&&remaining%_groupSize==0)[s appendString:[self groupingSeparator]];
    }
    NSUInteger shown=MAX(fr,minf);
    if(shown){[s appendString:[self decimalSeparator]];for(NSUInteger i=0;i<shown;i++)[s appendFormat:@"%c",i<fr?dot[i+1]:'0'];}
    if(suffix)[s appendFormat:@" %@",[self currencySymbol]];
    if(_style==3)[s appendString:[[[self locale] languageCode]isEqual:@"de"]?@" %":@"%"];
    return [NSString stringWithString:s];
}
- (NSNumber *)numberFromString:(NSString *)str {
    if(!str||_style>3)return nil;
    NSCharacterSet *spaces=[NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSString *t=[str stringByTrimmingCharactersInSet:spaces];BOOL neg=[t hasPrefix:@"-"]||[t hasPrefix:@"−"];
    if(neg||[t hasPrefix:@"+"])t=[t substringFromIndex:1];
    if(_style==2){
        NSString *sym=[self currencySymbol];
        if([sym length]&&[t hasPrefix:sym])t=[t substringFromIndex:[sym length]];
        else if([sym length]&&[t hasSuffix:sym])t=[t substringToIndex:[t length]-[sym length]];
        t=[t stringByTrimmingCharactersInSet:spaces];
    }
    BOOL pct=_style==3&&[t hasSuffix:@"%"];
    if(pct)t=[[t substringToIndex:[t length]-1]stringByTrimmingCharactersInSet:spaces];
    const char *c=[t UTF8String];if(!c)return nil;size_t len=strlen(c);char clean[512];bool frac=false;
    if(len!=[t lengthOfBytesUsingEncoding:NSUTF8StringEncoding]||!mw_nf_normalize(c,len,[[self decimalSeparator]UTF8String],[[self groupingSeparator]UTF8String],_allowsFloats,_grouping,_groupSize,clean,sizeof clean,&frac))return nil;
    NSNumber *value=nil;uint64_t mag;
    if(!frac&&!pct&&mw_nf_u64(clean,&mag)){
        if(neg&&mag>0x8000000000000000ull)return nil;
        if(neg)value=[NSNumber numberWithLongLong:mag==0x8000000000000000ull?(-9223372036854775807LL-1):-(long long)mag];
        else value=mag<=0x7fffffffffffffffull?[NSNumber numberWithLongLong:(long long)mag]:[NSNumber numberWithUnsignedLongLong:mag];
    }else{
        char *end;double d=strtod(clean,&end);if(*end||!__builtin_isfinite(d))return nil;
        if(pct)d/=100;
        value=[NSNumber numberWithDouble:neg?-d:d];
    }
    if((_minimum&&mw_field_compare(value,_minimum)==NSOrderedAscending)||(_maximum&&mw_field_compare(value,_maximum)==NSOrderedDescending))return nil;
    return value;
}
+ (NSString *)localizedStringFromNumber:(NSNumber *)n numberStyle:(NSUInteger)s {NSNumberFormatter *f=[[[NSNumberFormatter alloc]init]autorelease];[f setNumberStyle:s];return [f stringFromNumber:n];}
- (NSString *)stringForObjectValue:(id)o {return [o isKindOfClass:[NSNumber class]]?[self stringFromNumber:o]:nil;}
- (BOOL)getObjectValue:(id *)obj forString:(NSString *)s errorDescription:(NSString **)e {
    id v=[s length]?[self numberFromString:s]:nil;if(obj)*obj=v;
    if(v||![s length])return YES;if(e)*e=@"Formatting error.";return NO;
}
@end

void mw_runloop_setup(void) { [NSRunLoop _mwSetup]; [NSOperationQueue _mwSetup]; }
