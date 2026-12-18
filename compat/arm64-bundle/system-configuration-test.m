/* Exercise the guest's local SC sessions. No network or host settings needed. */
#import <Foundation/Foundation.h>
#include "../arm64-runloop/runloop.h"
extern int puts(const char *);
#define CHECK(x) do { if (!(x)) { puts("FAIL " #x); return __LINE__; } } while (0)
extern NSString *const kSCDynamicStoreDomainState;
extern NSString *const kSCEntNetIPv4;
extern NSString *const kSCPropNetProxiesHTTPSEnable;
extern int SCError(void);
extern NSArray *SCNetworkInterfaceCopyAll(void);
extern NSString *SCNetworkInterfaceGetBSDName(id);
extern NSString *SCNetworkInterfaceGetHardwareAddressString(id);
extern unsigned if_nametoindex(const char *);
extern id SCDynamicStoreCreate(CFAllocatorRef, NSString *, void (*)(id, NSArray *, void *), CFRunLoopTimerContext *);
extern NSString *const kSCDynamicStoreUseSessionKeys;
extern id SCDynamicStoreCreateWithOptions(CFAllocatorRef, NSString *, NSDictionary *, void (*)(id, NSArray *, void *), CFRunLoopTimerContext *);
extern NSString *SCDynamicStoreKeyCreateNetworkGlobalEntity(CFAllocatorRef, NSString *, NSString *);
extern NSString *SCDynamicStoreKeyCreateProxies(CFAllocatorRef);
extern id SCDynamicStoreCopyValue(id, NSString *);
extern NSString *SCDynamicStoreCopyComputerName(id, uint32_t *);
extern NSString *SCDynamicStoreCopyLocalHostName(id);
extern NSDictionary *SCDynamicStoreCopyProxies(id);
extern Boolean SCDynamicStoreSetNotificationKeys(id, NSArray *, NSArray *);
extern Boolean SCDynamicStoreNotifyValue(id, NSString *);
extern NSArray *SCDynamicStoreCopyNotifiedKeys(id);
extern CFRunLoopSourceRef SCDynamicStoreCreateRunLoopSource(CFAllocatorRef, id, CFIndex);
struct Counters { int refs, calls; };
static const void *keep(const void *p) { ++((struct Counters *)p)->refs; return p; }
static void drop(const void *p) { --((struct Counters *)p)->refs; }
static void observe(id session, NSArray *keys, void *info) {
    if (session && [keys count] == 2 && [keys containsObject:@"State:/Network/Global/Proxies"]
        && [keys containsObject:@"State:/Network/Global/IPv4"]) ++((struct Counters *)info)->calls;
}
int main(void) {
    struct Counters c = {0};
    @autoreleasepool {
        NSArray *interfaces = SCNetworkInterfaceCopyAll();
        CHECK(interfaces && [interfaces count] && SCError() == 0);
        NSMutableSet *reported = [NSMutableSet set];
        for (id interface in interfaces) {
            NSString *name = SCNetworkInterfaceGetBSDName(interface);
            CHECK(name && ![reported containsObject:name] && if_nametoindex([name UTF8String]) > 0);
            [reported addObject:name];
            CHECK(!SCNetworkInterfaceGetHardwareAddressString(interface) && SCError() == 1004);
        }
        CHECK(!SCNetworkInterfaceGetBSDName(nil) && SCError() == 1002);
        [interfaces release];
        puts("PASS SystemConfiguration interface deduplication, BSD names and unavailable hardware addresses");
        CFRunLoopTimerContext ctx = {.info = &c, .retain = keep, .release = drop};
        CHECK(!SCDynamicStoreCreateWithOptions(NULL,@"invalid",@{kSCDynamicStoreUseSessionKeys:@"no"},NULL,NULL));
        id watcher = SCDynamicStoreCreateWithOptions(NULL,@"watcher",@{kSCDynamicStoreUseSessionKeys:@YES},observe,&ctx);
        id poster = SCDynamicStoreCreate(NULL, @"poster", NULL, NULL);
        CHECK(watcher && poster && c.refs == 1);
        CHECK(!SCDynamicStoreCreateRunLoopSource(NULL, poster, 0) && SCError() == 1002);
        NSString *ip = SCDynamicStoreKeyCreateNetworkGlobalEntity(NULL, kSCDynamicStoreDomainState, kSCEntNetIPv4);
        NSString *proxy = SCDynamicStoreKeyCreateProxies(NULL);
        CHECK([ip isEqualToString:@"State:/Network/Global/IPv4"]);
        CHECK([proxy isEqualToString:@"State:/Network/Global/Proxies"]);
        CHECK([kSCPropNetProxiesHTTPSEnable isEqualToString:@"HTTPSEnable"]);
        CHECK(!SCDynamicStoreCopyValue(watcher, ip) && SCError() == 1004);
        CHECK(!SCDynamicStoreCopyProxies(nil) && SCError() == 2002);
        CHECK(!SCDynamicStoreCopyLocalHostName(watcher) && SCError() == 1004);
        uint32_t encoding = 1234;
        CHECK(!SCDynamicStoreCopyComputerName(nil, &encoding) && encoding == 1234);
        CHECK(SCDynamicStoreSetNotificationKeys(watcher, [NSArray arrayWithObject:proxy],
                                                  [NSArray arrayWithObject:@"^State:/Network/Global/IPv[46]$"]));
        CHECK(!SCDynamicStoreSetNotificationKeys(watcher, [NSArray arrayWithObject:poster], nil));
        CHECK(SCDynamicStoreNotifyValue(poster, ip));
        CHECK(SCDynamicStoreNotifyValue(poster, proxy));
        CHECK(SCDynamicStoreNotifyValue(poster, proxy));
        CHECK(SCDynamicStoreNotifyValue(poster, @"unrelated"));
        CFRunLoopSourceRef source = SCDynamicStoreCreateRunLoopSource(NULL, watcher, 10);
        CHECK(source && CFRunLoopSourceGetOrder(source) == 10);
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
        CHECK(c.calls == 1);
        CHECK(SCDynamicStoreNotifyValue(poster, ip));
        CHECK(SCDynamicStoreNotifyValue(poster, proxy));
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
        CHECK(c.calls == 2);
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
        CHECK(SCDynamicStoreNotifyValue(poster, proxy));
        NSArray *keys = SCDynamicStoreCopyNotifiedKeys(watcher);
        CHECK([keys count] == 1 && [keys containsObject:proxy]);
        [keys release];
        CHECK(SCDynamicStoreSetNotificationKeys(watcher, nil, nil));
        CHECK(SCDynamicStoreNotifyValue(poster, proxy));
        keys = SCDynamicStoreCopyNotifiedKeys(watcher);
        CHECK(keys && [keys count] == 0);
        [keys release];
        [watcher release];
        [poster release];
        [ip release];
        [proxy release];
    }
    CHECK(c.refs == 0);
    puts("PASS SystemConfiguration local subscriptions, regex, callbacks, ownership and unavailable host data");
    return 0;
}
