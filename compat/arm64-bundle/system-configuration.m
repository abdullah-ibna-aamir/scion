/* SystemConfiguration ABI subset. Changes explicitly posted by other Scion
 * sessions in the same guest are observable. There is no configd connection
 * or Windows proxy provider. Never manufacture a direct proxy policy. */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include "../arm64-runloop/runloop.h"

extern id objc_loadWeakRetained(id *);
extern void objc_destroyWeak(id *);
extern __typeof__(CFRunLoopSourceCreate) CFRunLoopSourceCreate __attribute__((weak_import));
extern __typeof__(CFRunLoopSourceSignal) CFRunLoopSourceSignal __attribute__((weak_import));
extern __typeof__(CFRunLoopSourceIsValid) CFRunLoopSourceIsValid __attribute__((weak_import));

NSString *const kSCDynamicStoreDomainState = @"State:";
NSString *const kSCDynamicStoreUseSessionKeys = @"UseSessionKeys";
NSString *const kSCDynamicStoreDomainSetup = @"Setup:";
NSString *const kSCDynamicStorePropNetPrimaryInterface = @"PrimaryInterface";
NSString *const kSCEntNetInterface = @"Interface";
NSString *const kSCEntNetIPv4 = @"IPv4";
NSString *const kSCEntNetIPv6 = @"IPv6";
NSString *const kSCEntNetDNS = @"DNS";
NSString *const kSCEntNetProxies = @"Proxies";
#define PROXY_KEY(s) NSString *const kSCPropNetProxies##s = @#s
PROXY_KEY(ExceptionsList);
PROXY_KEY(ExcludeSimpleHostnames);
PROXY_KEY(FTPEnable);
PROXY_KEY(FTPPort);
PROXY_KEY(FTPProxy);
PROXY_KEY(HTTPEnable);
PROXY_KEY(HTTPPort);
PROXY_KEY(HTTPProxy);
PROXY_KEY(HTTPSEnable);
PROXY_KEY(HTTPSPort);
PROXY_KEY(HTTPSProxy);
PROXY_KEY(ProxyAutoConfigEnable);
PROXY_KEY(ProxyAutoConfigURLString);
PROXY_KEY(ProxyAutoDiscoveryEnable);
PROXY_KEY(SOCKSEnable);
PROXY_KEY(SOCKSPort);
PROXY_KEY(SOCKSProxy);
#undef PROXY_KEY

enum { kOK = 0, kFailed = 1001, kInvalidArgument = 1002, kNoKey = 1004,
       kNoSession = 2001, kNoServer = 2002 };
static __thread int status;
int SCError(void) { return status; }
const char *SCErrorString(int error) {
    switch (error) {
        case kOK: return "Success";
        case kFailed: return "Failed";
        case kInvalidArgument: return "Invalid argument";
        case kNoKey: return "No such key";
        case kNoSession: return "No dynamic store session";
        case kNoServer: return "System configuration service unavailable";
        default: return "Unknown SystemConfiguration error";
    }
}

/* The Windows host's getifaddrs supplies POSIX aliases. Copy that alias once
 * per interface, regardless of how many IPv4 and IPv6 addresses it has. */
struct IfAddr {
    struct IfAddr *next;
    char *name;
    unsigned flags;
    void *addr, *mask, *dst, *data;
};
_Static_assert(sizeof(struct IfAddr) == 56, "Darwin arm64 ifaddrs");
extern int getifaddrs(struct IfAddr **) __attribute__((weak_import));
extern void freeifaddrs(struct IfAddr *) __attribute__((weak_import));
@interface ScionNetworkInterface : NSObject {
@public
    NSString *bsdName;
}
@end
@implementation ScionNetworkInterface
- (void)dealloc { [bsdName release]; [super dealloc]; }
@end

NSArray *SCNetworkInterfaceCopyAll(void) {
    struct IfAddr *list = NULL;
    if (!getifaddrs || !freeifaddrs) { status = kNoServer; return nil; }
    if (getifaddrs(&list) != 0) { status = kFailed; return nil; }
    NSArray *result;
    @autoreleasepool {
        NSMutableArray *interfaces = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        for (struct IfAddr *ifa = list; ifa; ifa = ifa->next) {
            if (!ifa->name || !*ifa->name) continue;
            NSString *name = [NSString stringWithUTF8String:ifa->name];
            if (!name || [seen containsObject:name]) continue;
            [seen addObject:name];
            ScionNetworkInterface *interface = [ScionNetworkInterface new];
            interface->bsdName = [name copy];
            [interfaces addObject:interface];
            [interface release];
        }
        if (list) freeifaddrs(list);
        result = [interfaces copy];
    }
    status = kOK;
    return result;
}
NSString *SCNetworkInterfaceGetBSDName(ScionNetworkInterface *interface) {
    if (![interface isKindOfClass:[ScionNetworkInterface class]]) { status = kInvalidArgument; return nil; }
    status = kOK;
    return interface->bsdName;
}
NSString *SCNetworkInterfaceGetHardwareAddressString(ScionNetworkInterface *interface) {
    status = [interface isKindOfClass:[ScionNetworkInterface class]] ? kNoKey : kInvalidArgument;
    return nil;
}

@class ScionDynamicStore;
typedef CFRunLoopTimerContext StoreContext;
typedef void (*StoreCallback)(ScionDynamicStore *, NSArray *, void *);
@interface ScionDynamicStore : NSObject {
@public
    StoreCallback callback;
    StoreContext context;
    NSArray *exact, *patterns;
    NSMutableArray *pending;
    id weakSource;
}
@end
@implementation ScionDynamicStore
- (void)dealloc {
    objc_destroyWeak(&weakSource);
    [exact release];
    [patterns release];
    [pending release];
    if (context.release) context.release(context.info);
    [super dealloc];
}
@end

static NSHashTable *sessions;
static BOOL validStore(ScionDynamicStore *store) {
    if (store && [store isKindOfClass:[ScionDynamicStore class]]) return YES;
    status = store ? kInvalidArgument : kNoSession;
    return NO;
}
static BOOL validKey(NSString *key) { return [key isKindOfClass:[NSString class]]; }

ScionDynamicStore *SCDynamicStoreCreate(CFAllocatorRef alloc, NSString *name, StoreCallback callback,
                                       const StoreContext *context) {
    (void)alloc;
    if (!validKey(name) || (context && context->version != 0)) {
        status = kInvalidArgument;
        return nil;
    }
    ScionDynamicStore *store = [ScionDynamicStore new];
    if (!store) { status = kFailed; return nil; }
    store->callback = callback;
    store->pending = [NSMutableArray new];
    if (context) {
        store->context = *context;
        if (context->retain) store->context.info = (void *)context->retain(context->info);
    }
    @autoreleasepool {
        @synchronized([ScionDynamicStore class]) {
            if (!sessions) sessions = [[NSHashTable weakObjectsHashTable] retain];
            [sessions addObject:store];
        }
    }
    status = kOK;
    return store;
}

ScionDynamicStore *SCDynamicStoreCreateWithOptions(CFAllocatorRef alloc, NSString *name,
        NSDictionary *options, StoreCallback callback, const StoreContext *context) {
    // These stores expose a read-only system snapshot. All pending keys
    // and callback contexts are already scoped to the individual store.
    if (options && ![options isKindOfClass:[NSDictionary class]]) { status = kInvalidArgument; return nil; }
    for (id key in options) {
        if (![key isEqual:kSCDynamicStoreUseSessionKeys] || ![options[key] isKindOfClass:[NSNumber class]]) {
            status = kInvalidArgument;
            return nil;
        }
    }
    return SCDynamicStoreCreate(alloc,name,callback,context);
}
NSString *SCDynamicStoreKeyCreateNetworkGlobalEntity(CFAllocatorRef alloc, NSString *domain, NSString *entity) {
    (void)alloc;
    if (!validKey(domain) || !validKey(entity)) { status = kInvalidArgument; return nil; }
    status = kOK;
    return [[NSString alloc] initWithFormat:@"%@/Network/Global/%@", domain, entity];
}
NSString *SCDynamicStoreKeyCreateProxies(CFAllocatorRef alloc) {
    return SCDynamicStoreKeyCreateNetworkGlobalEntity(alloc, kSCDynamicStoreDomainState, kSCEntNetProxies);
}

id SCDynamicStoreCopyValue(ScionDynamicStore *store, NSString *key) {
    if (store && !validStore(store)) return nil;
    if (!validKey(key)) { status = kInvalidArgument; return nil; }
    status = [key isEqualToString:@"State:/Network/Global/Proxies"] ? kNoServer : kNoKey;
    return nil;
}
NSDictionary *SCDynamicStoreCopyProxies(ScionDynamicStore *store) {
    return SCDynamicStoreCopyValue(store, @"State:/Network/Global/Proxies");
}
NSString *SCDynamicStoreCopyComputerName(ScionDynamicStore *store, uint32_t *encoding) {
    (void)encoding; /* Output remains untouched on failure. */
    return SCDynamicStoreCopyValue(store, @"Setup:/System/ComputerName");
}
NSString *SCDynamicStoreCopyLocalHostName(ScionDynamicStore *store) {
    return SCDynamicStoreCopyValue(store, @"Setup:/System/HostNames");
}

Boolean SCDynamicStoreSetNotificationKeys(ScionDynamicStore *store, NSArray *keys, NSArray *patterns) {
    if (!validStore(store)) return 0;
    status = kInvalidArgument;
    if ((keys && ![keys isKindOfClass:[NSArray class]]) ||
        (patterns && ![patterns isKindOfClass:[NSArray class]])) return 0;
    @autoreleasepool {
        NSMutableArray *names = [NSMutableArray array];
        NSMutableArray *compiled = [NSMutableArray array];
        for (NSString *key in keys) {
            if (!validKey(key)) return 0;
            [names addObject:[[key copy] autorelease]];
        }
        for (NSString *pattern in patterns) {
            if (!validKey(pattern)) return 0;
            NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
            if (!re) return 0;
            [compiled addObject:re];
        }
        @synchronized(store) {
            [store->exact release];
            [store->patterns release];
            store->exact = [names copy];
            store->patterns = [compiled copy];
        }
    }
    status = kOK;
    return 1;
}

static BOOL matches(ScionDynamicStore *store, NSString *key) {
    if ([store->exact containsObject:key]) return YES;
    for (NSRegularExpression *re in store->patterns)
        if ([re numberOfMatchesInString:key options:0 range:NSMakeRange(0, [key length])]) return YES;
    return NO;
}

Boolean SCDynamicStoreNotifyValue(ScionDynamicStore *store, NSString *key) {
    if (store && !validStore(store)) return 0;
    if (!validKey(key)) { status = kInvalidArgument; return 0; }
    @autoreleasepool {
        NSArray *snapshot;
        @synchronized([ScionDynamicStore class]) { snapshot = [sessions allObjects]; }
        for (ScionDynamicStore *other in snapshot) {
            id source = nil;
            @synchronized(other) {
                if (matches(other, key)) {
                    if (![other->pending containsObject:key]) [other->pending addObject:[[key copy] autorelease]];
                    source = objc_loadWeakRetained(&other->weakSource);
                }
            }
            if (source) {
                CFRunLoopSourceSignal((CFRunLoopSourceRef)source);
                [source release];
            }
        }
    }
    status = kOK;
    return 1;
}

NSArray *SCDynamicStoreCopyNotifiedKeys(ScionDynamicStore *store) {
    if (!validStore(store)) return nil;
    @synchronized(store) {
        NSArray *changed = [store->pending copy];
        [store->pending removeAllObjects];
        status = kOK;
        return changed;
    }
}

static const void *keepStore(const void *p) { return [(id)p retain]; }
static void dropStore(const void *p) { [(id)p release]; }
static void performStore(void *info) {
    ScionDynamicStore *store = info;
    NSArray *changed = SCDynamicStoreCopyNotifiedKeys(store);
    if ([changed count]) store->callback(store, changed, store->context.info);
    [changed release];
}
CFRunLoopSourceRef SCDynamicStoreCreateRunLoopSource(CFAllocatorRef alloc, ScionDynamicStore *store, CFIndex order) {
    if (!validStore(store)) return NULL;
    if (!store->callback) { status = kInvalidArgument; return NULL; }
    if (!CFRunLoopSourceCreate || !CFRunLoopSourceSignal || !CFRunLoopSourceIsValid) {
        status = kNoServer;
        return NULL;
    }
    CFRunLoopSourceRef source;
    BOOL pending;
    @synchronized(store) {
        source = (CFRunLoopSourceRef)objc_loadWeakRetained(&store->weakSource);
        if (!source || !CFRunLoopSourceIsValid(source)) {
            [(id)source release];
            CFRunLoopSourceContext ctx = { .info = store, .retain = keepStore, .release = dropStore,
                                           .perform = performStore };
            source = CFRunLoopSourceCreate(alloc, order, &ctx);
            objc_storeWeak(&store->weakSource, (id)source);
        }
        pending = [store->pending count] != 0;
    }
    if (source && pending) CFRunLoopSourceSignal(source);
    status = source ? kOK : kFailed;
    return source;
}
