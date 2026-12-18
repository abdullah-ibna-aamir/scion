/* Only local routing-table queries. A separate executable supplies test
 * route changes to exercise callback behavior without changing the host. */
#import <Foundation/Foundation.h>
#include "reachability.h"
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#ifndef SCION_ROUTE_EVENTS
#include <dlfcn.h>
#include <sys/socket.h>
#include <net/if.h>
#include <ifaddrs.h>
#endif
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

typedef struct {
    SCNetworkReachabilityRef ref;
    CFRunLoopRef loop;
    pthread_t thread;
    int refs, calls, errors;
    uint32_t flags;
} State;

#ifdef SCION_ROUTE_EVENTS
static int route = 1;
int scion_route_reachable(const unsigned char *address) {
    if (address[0] == 16 && address[1] == 2) return route;
    if (address[0] == 28 && address[1] == 30) return 1;
    return -1;
}
#else
/* These four entry points are provided by the native host rather than
 * the stock guest import library. Resolve through Darwin's flat lookup.
 * Keep all interface names, addresses and counts out of test output. */
static int checkInterfaces(void) {
    __typeof__(&getifaddrs) list = dlsym(RTLD_DEFAULT, "getifaddrs");
    __typeof__(&freeifaddrs) dropList = dlsym(RTLD_DEFAULT, "freeifaddrs");
    __typeof__(&if_nametoindex) indexFor = dlsym(RTLD_DEFAULT, "if_nametoindex");
    __typeof__(&if_indextoname) nameFor = dlsym(RTLD_DEFAULT, "if_indextoname");
    CHECK(list && dropList && indexFor && nameFor);
    char name[IF_NAMESIZE];
    CHECK(!nameFor(0, name) && !indexFor("scion-invalid"));
    struct ifaddrs *head = NULL, *copy = NULL;
    CHECK(!list(&head) && head && !list(&copy) && copy && head != copy);
    dropList(copy);
    int loopback = 0;
    for (struct ifaddrs *p = head; p; p = p->ifa_next) {
        CHECK(p->ifa_name && *p->ifa_name && memchr(p->ifa_name,0,sizeof name));
        unsigned index = indexFor(p->ifa_name);
        CHECK(index && nameFor(index,name) == name && !strcmp(name,p->ifa_name));
        const struct sockaddr *a = p->ifa_addr, *mask = p->ifa_netmask;
        CHECK(a && mask && a->sa_len == mask->sa_len && a->sa_family == mask->sa_family);
        CHECK((a->sa_family == AF_INET && a->sa_len == 16) ||
              (a->sa_family == AF_INET6 && a->sa_len == 28));
        if (p->ifa_flags & IFF_LOOPBACK) loopback = 1;
        if (p->ifa_flags & IFF_BROADCAST)
            CHECK(p->ifa_broadaddr && p->ifa_broadaddr->sa_family == AF_INET);
    }
    dropList(head);
    CHECK(loopback);
    puts("INTERFACES OK: independent snapshots, Darwin layout and name/index round trip");
    return 0;
}
#endif

static const void *keep(const void *p) { ++((State *)p)->refs; return p; }
static void drop(const void *p) { --((State *)p)->refs; }
static void callback(SCNetworkReachabilityRef ref, uint32_t flags, void *info) {
    State *s = info;
    s->calls++;
    s->flags = flags;
    if (s->thread != pthread_self() || s->loop != CFRunLoopGetCurrent() || s->ref != ref || s->refs != 1)
        s->errors++;
    if (s->calls == 2) {
        if (!SCNetworkReachabilityUnscheduleFromRunLoop(ref,s->loop,kCFRunLoopCommonModes) ||
            !SCNetworkReachabilitySetCallback(ref,NULL,NULL) || s->refs != 1)
            s->errors++;
    }
}
static SCNetworkReachabilityRef make(unsigned char *bytes) {
    return SCNetworkReachabilityCreateWithAddress(NULL,(const struct sockaddr *)bytes);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        unsigned char bad[16] = {16, 1};
        CHECK(!make(NULL) && !make(bad));
        bad[0] = 8; bad[1] = 2;
        CHECK(!make(bad));
        unsigned char v4[16] = {16, 2, 0, 0, 127, 0, 0, 1};
        unsigned char v6[28] = {28, 30, [23] = 1};
        unsigned char any[16] = {16, 2};
        State s = {.ref=make(v4), .loop=CFRunLoopGetCurrent(), .thread=pthread_self()};
        CHECK(s.ref);
        memset(v4, 0, sizeof v4); /* the target owns a copy */
        uint32_t flags = 999;
        CHECK(!SCNetworkReachabilityGetFlags(NULL,&flags) && !SCNetworkReachabilityGetFlags(s.ref,NULL));
        if (argc > 1 && !strcmp(argv[1],"--unsupported")) {
            CHECK(!SCNetworkReachabilityGetFlags(s.ref,&flags) && flags == 999);
            CHECK(!SCNetworkReachabilityScheduleWithRunLoop(s.ref,s.loop,kCFRunLoopCommonModes));
            CFRelease(s.ref);
            puts("REACHABILITY UNSUPPORTED OK: no flags without the host bridge");
            return 0;
        }
#ifndef SCION_ROUTE_EVENTS
        CHECK(!checkInterfaces());
#endif
        CHECK(SCNetworkReachabilityGetFlags(s.ref,&flags) && flags == kSCNetworkReachabilityFlagsReachable);
        SCNetworkReachabilityRef other = make(v6);
        CHECK(other && SCNetworkReachabilityGetFlags(other,&flags) && flags == kSCNetworkReachabilityFlagsReachable);
        CFRelease(other);
        other = make(any);
        CHECK(other && SCNetworkReachabilityGetFlags(other,&flags));
        CHECK(flags == 0 || flags == kSCNetworkReachabilityFlagsReachable);
        CFRelease(other);
        SCNetworkReachabilityContext ctx = {.version=1,.info=&s,.retain=keep,.release=drop};
        CHECK(!SCNetworkReachabilitySetCallback(s.ref,callback,&ctx) && !s.refs);
        ctx.version = 0;
        CHECK(SCNetworkReachabilitySetCallback(s.ref,callback,&ctx) && s.refs == 1);
        CHECK(SCNetworkReachabilitySetCallback(s.ref,callback,&ctx) && s.refs == 1);
        CHECK(!SCNetworkReachabilityScheduleWithRunLoop(s.ref,NULL,kCFRunLoopCommonModes));
        CHECK(SCNetworkReachabilityScheduleWithRunLoop(s.ref,s.loop,kCFRunLoopCommonModes));
        CHECK(SCNetworkReachabilityScheduleWithRunLoop(s.ref,s.loop,kCFRunLoopCommonModes));
        CHECK(!SCNetworkReachabilityUnscheduleFromRunLoop(s.ref,s.loop,kCFRunLoopDefaultMode));
        CHECK(!s.calls);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.2,1);
        CHECK(s.calls == 1 && !s.errors && s.flags == kSCNetworkReachabilityFlagsReachable);
#ifdef SCION_ROUTE_EVENTS
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,1.2,0);
        CHECK(s.calls == 1 && !s.errors);
        route = -1;
        CHECK(!SCNetworkReachabilityGetFlags(s.ref,&flags));
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,1.1,0);
        CHECK(s.calls == 1 && !s.errors);
        route = 0;
        CHECK(SCNetworkReachabilityGetFlags(s.ref,&flags) && flags == 0);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,1.3,1);
        CHECK(s.calls == 2 && !s.errors && !s.refs && !s.flags);
        puts("REACHABILITY EVENTS OK: state changes, unchanged suppression, unsupported status");
#else
        CHECK(SCNetworkReachabilityUnscheduleFromRunLoop(s.ref,s.loop,kCFRunLoopCommonModes));
        CHECK(SCNetworkReachabilityScheduleWithRunLoop(s.ref,s.loop,kCFRunLoopCommonModes));
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.2,1);
        CHECK(s.calls == 2 && !s.errors && !s.refs && s.flags == kSCNetworkReachabilityFlagsReachable);
        puts("REACHABILITY OK: local IPv4/IPv6 routes, callback ownership, scheduling and removal");
#endif
        CHECK(!SCNetworkReachabilityUnscheduleFromRunLoop(s.ref,s.loop,kCFRunLoopCommonModes));
        CFRelease(s.ref);
    }
    return 0;
}
