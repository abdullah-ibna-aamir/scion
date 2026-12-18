/* Local route-table reachability. No socket, DNS query or network probe. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include "reachability.h"

extern int scion_route_reachable(const unsigned char *) __attribute__((weak_import));

/* Retain this context across callbacks so a client can replace or remove
 * itself without freeing its own info during the call. */
@interface SCWinReachClient : NSObject {
@public
    SCNetworkReachabilityCallBack call;
    void *info;
    void (*drop)(const void *);
}
@end
@implementation SCWinReachClient
- (void)dealloc { if (drop) drop(info); [super dealloc]; }
@end

typedef struct Schedule {
    struct Schedule *next;
    CFRunLoopRef loop;
    NSString *mode;
    CFRunLoopTimerRef timer;
} Schedule;

@interface SCWinReachTarget : NSObject {
@public
    unsigned char address[28];
    SCWinReachClient *client;
    Schedule *schedules;
    SCNetworkReachabilityFlags last;
    BOOL reported;
}
@end
@implementation SCWinReachTarget
- (void)dealloc { [client release]; [super dealloc]; }
@end

static pthread_mutex_t reachLock = PTHREAD_MUTEX_INITIALIZER;

SCNetworkReachabilityRef SCNetworkReachabilityCreateWithAddress(CFAllocatorRef alloc, const struct sockaddr *address) {
    (void)alloc;
    const unsigned char *a = (const unsigned char *)address;
    if (!a || !((a[0] == 16 && a[1] == 2) || (a[0] == 28 && a[1] == 30))) return NULL;
    SCWinReachTarget *target = [SCWinReachTarget new];
    if (target) memcpy(target->address, a, a[0]);
    return (SCNetworkReachabilityRef)target;
}

Boolean SCNetworkReachabilityGetFlags(SCNetworkReachabilityRef ref, SCNetworkReachabilityFlags *flags) {
    if (!ref || !flags || !scion_route_reachable) return 0;
    int result = scion_route_reachable(((SCWinReachTarget *)ref)->address);
    if (result != 0 && result != 1) return 0;
    *flags = result ? kSCNetworkReachabilityFlagsReachable : 0;
    return 1;
}

Boolean SCNetworkReachabilitySetCallback(SCNetworkReachabilityRef ref, SCNetworkReachabilityCallBack call,
                                         SCNetworkReachabilityContext *ctx) {
    if (!ref || (call && ctx && ctx->version)) return 0;
    SCWinReachTarget *target = (SCWinReachTarget *)ref;
    SCWinReachClient *client = nil;
    if (call) {
        client = [SCWinReachClient new];
        if (!client) return 0;
        client->call = call;
        if (ctx) {
            client->info = ctx->retain ? (void *)ctx->retain(ctx->info) : ctx->info;
            client->drop = ctx->release;
        }
    }
    pthread_mutex_lock(&reachLock);
    SCWinReachClient *old = target->client;
    target->client = client;
    target->reported = NO;
    if (client) {
        for (Schedule *s = target->schedules; s; s = s->next)
            CFRunLoopTimerSetNextFireDate(s->timer, 0);
    }
    pthread_mutex_unlock(&reachLock);
    [old release];
    return 1;
}

static const void *keepTarget(const void *p) { return [(id)p retain]; }
static void dropTarget(const void *p) { [(id)p release]; }
static void sample(CFRunLoopTimerRef timer, void *info) {
    SCWinReachTarget *target = info;
    SCNetworkReachabilityFlags flags;
    if (!SCNetworkReachabilityGetFlags(info, &flags)) return;
    SCWinReachClient *client = nil;
    pthread_mutex_lock(&reachLock);
    for (Schedule *s = target->schedules; s; s = s->next) {
        if (s->timer != timer) continue;
        if (target->client && (!target->reported || target->last != flags)) {
            target->reported = YES;
            target->last = flags;
            client = [target->client retain];
        }
        break;
    }
    pthread_mutex_unlock(&reachLock);
    if (client) {
        client->call(info, flags, client->info);
        [client release];
    }
}

static Schedule **findSchedule(SCWinReachTarget *target, CFRunLoopRef loop, CFStringRef mode) {
    Schedule **slot = &target->schedules;
    while (*slot && ((*slot)->loop != loop || ![(*slot)->mode isEqualToString:(NSString *)mode]))
        slot = &(*slot)->next;
    return slot;
}

Boolean SCNetworkReachabilityScheduleWithRunLoop(SCNetworkReachabilityRef ref, CFRunLoopRef loop, CFStringRef mode) {
    SCNetworkReachabilityFlags flags;
    if (!loop || !mode || !SCNetworkReachabilityGetFlags(ref, &flags)) return 0;
    SCWinReachTarget *target = (SCWinReachTarget *)ref;
    pthread_mutex_lock(&reachLock);
    Schedule **slot = findSchedule(target, loop, mode);
    if (*slot) { pthread_mutex_unlock(&reachLock); return 1; }
    Schedule *s = calloc(1, sizeof *s);
    if (!s) { pthread_mutex_unlock(&reachLock); return 0; }
    CFRunLoopTimerContext ctx = {.info=target, .retain=keepTarget, .release=dropTarget};
    s->timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 1, 0, 0, sample, &ctx);
    if (!s->timer) { free(s); pthread_mutex_unlock(&reachLock); return 0; }
    s->loop = loop;
    s->mode = [(NSString *)mode copy];
    *slot = s;
    CFRunLoopAddTimer(loop, s->timer, (CFRunLoopMode)mode);
    pthread_mutex_unlock(&reachLock);
    return 1;
}

Boolean SCNetworkReachabilityUnscheduleFromRunLoop(SCNetworkReachabilityRef ref, CFRunLoopRef loop, CFStringRef mode) {
    if (!ref || !loop || !mode) return 0;
    SCWinReachTarget *target = (SCWinReachTarget *)ref;
    pthread_mutex_lock(&reachLock);
    Schedule **slot = findSchedule(target, loop, mode);
    Schedule *s = *slot;
    if (s) *slot = s->next;
    if (!target->schedules) target->reported = NO;
    pthread_mutex_unlock(&reachLock);
    if (!s) return 0;
    CFRunLoopTimerInvalidate(s->timer);
    CFRelease(s->timer);
    [s->mode release];
    free(s);
    return 1;
}
