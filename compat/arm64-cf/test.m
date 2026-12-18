#import "cf.h"
extern int puts(const char *);
extern int memcmp(const void *, const void *, size_t);
#define CHECK(x) do { if (!(x)) { puts("FAIL " #x); return __LINE__; } } while(0)
extern void *dispatch_queue_create(const char *, void *);
extern void dispatch_queue_set_specific(void *, const void *, void *, void (*)(void *));
extern void *dispatch_get_specific(const void *);
extern void dispatch_sync(void *, void (^)(void));
extern void dispatch_release(void *);
extern uint32_t notify_register_dispatch(const char *, int *, void *, void (^)(int));
extern uint32_t notify_register_check(const char *, int *);
extern uint32_t notify_post(const char *);
extern uint32_t notify_cancel(int), notify_suspend(int), notify_resume(int);
extern uint32_t notify_check(int, int *);
extern _Bool notify_is_valid_token(int);
extern uint32_t notify_get_state(int, uint64_t *), notify_set_state(int, uint64_t);
extern uint32_t notify_register_file_descriptor(const char *, int *, int, int *);
extern uint32_t notify_register_mach_port(const char *, uint32_t *, int, int *);
extern uint32_t notify_register_signal(const char *, int, int *);

typedef struct { int token, calls, errors; } Delivery;
static char queue_key;
static const char *event = "self.scion.test.power";
/* Register from a separate frame. Both the block and the mutable name have
 * to outlive their original stack storage. */
__attribute__((noinline))
static int subscribe(void *queue, Delivery *d, uint64_t expected) {
    char name[] = "self.scion.test.power";
    uint32_t rc = notify_register_dispatch(name, &d->token, queue, ^(int token) {
        uint64_t value = 0;
        ++d->calls;
        if (token != d->token || dispatch_get_specific(&queue_key) != d ||
            notify_get_state(token, &value) || value != expected) ++d->errors;
        if (d->calls == 2 && notify_cancel(token)) ++d->errors;
    });
    name[0] = 'X';
    return (int)rc;
}
static int test_notify(void) {
    int check = -1, changed = 0, other = -1;
    uint64_t state = 0, expected = 0xf123456789abcdefULL;
    CHECK(!notify_register_check(event, &check) && notify_is_valid_token(check));
    CHECK(!notify_check(check, &changed) && changed);
    CHECK(!notify_check(check, &changed) && !changed);
    CHECK(!notify_set_state(check, expected));
    CHECK(!notify_check(check, &changed) && !changed);
    CHECK(!notify_register_check("self.scion.other", &other));
    CHECK(!notify_get_state(other, &state) && !state);
    CHECK(!notify_check(other, &changed) && changed);

    void *queue = dispatch_queue_create("scion.notify.test", NULL);
    CHECK(queue);
    Delivery d = {0};
    dispatch_queue_set_specific(queue, &queue_key, &d, NULL);
    CHECK(!subscribe(queue, &d, expected) && d.token != check);
    CHECK(!notify_get_state(d.token, &state) && state == expected);
    CHECK(!notify_suspend(d.token) && !notify_suspend(d.token));
    CHECK(!notify_post(event) && !notify_post(event));
    CHECK(!notify_check(check, &changed) && changed);
    CHECK(!notify_check(check, &changed) && !changed);
    CHECK(!notify_check(other, &changed) && !changed);
    CHECK(!notify_resume(d.token));
    dispatch_sync(queue, ^{});
    CHECK(!d.calls);
    CHECK(!notify_resume(d.token));
    dispatch_sync(queue, ^{});
    CHECK(d.calls == 1 && !d.errors);
    CHECK(!notify_post(event));
    dispatch_sync(queue, ^{});
    CHECK(d.calls == 2 && !d.errors && !notify_is_valid_token(d.token));
    CHECK(notify_cancel(d.token) == 2 && notify_get_state(d.token, &state) == 2);

    /* Cancel before the delivery block reaches the head of the serial queue. */
    Delivery pending = {0};
    CHECK(!subscribe(queue, &pending, expected) && pending.token != d.token);
    __block int failed = 0;
    dispatch_sync(queue, ^{
        if (notify_post(event) || notify_cancel(pending.token)) failed = 1;
    });
    dispatch_sync(queue, ^{});
    CHECK(!failed && !pending.calls && d.calls == 2);
    dispatch_queue_set_specific(queue, &queue_key, NULL, NULL);
    dispatch_release(queue);
    CHECK(!notify_cancel(check) && !notify_cancel(other));

    int fd = 42, token = 0;
    uint32_t port = 1;
    CHECK(notify_register_file_descriptor(event, &fd, 1, &token) == 9 && fd == 42 && token == -1);
    CHECK(notify_register_file_descriptor(event, &fd, 0, &token) == 9 && fd == -1);
    CHECK(notify_register_mach_port(event, &port, 0, &token) == 9 && !port);
    CHECK(notify_register_signal(event, 1, &token) == 9 && token == -1);
    CHECK(notify_register_check("", &token) == 1 && token == -1);
    CHECK(notify_register_dispatch(event, &token, NULL, NULL) != 0 && token == -1);
    CHECK(!notify_post(event));
    puts("PASS notify: dispatch queue, state, coalescing, cancellation and unavailable services");
    return 0;
}

static void count_value(const void *value, void *n) { if (value) ++*(int *)n; }
static void count_pair(const void *key, const void *value, void *n) { if (key) count_value(value, n); }
typedef struct { int calls; const void *sender; int info; SCNotificationCenter source; } Listener;
static void notify(SCNotificationCenter center, void *identity, CFStringRef name, const void *sender, CFDictionaryRef data) {
    Listener *listener = identity;
    listener->calls++;
    listener->source = center;
    listener->sender = sender;
    listener->info = [[(NSDictionary *)data objectForKey:@"value"] intValue];
    if ([(NSString *)name isEqualToString:@"removeSelf"])
        CFNotificationCenterRemoveEveryObserver(center, identity);
}
static int test_centers(void) {
    SCNotificationCenter local = CFNotificationCenterGetLocalCenter();
    SCNotificationCenter distributed = CFNotificationCenterGetDistributedCenter();
    SCNotificationCenter darwin = CFNotificationCenterGetDarwinNotifyCenter();
    CHECK(local && distributed && darwin);
    CHECK(local != distributed && local != darwin && distributed != darwin);
    CHECK(distributed == CFNotificationCenterGetDistributedCenter());
    CHECK(darwin == CFNotificationCenterGetDarwinNotifyCenter());

    /* Same observer identity and event in each namespace. */
    Listener listener = {0};
    CFStringRef eventName = (CFStringRef)@"scion.event";
    CFDictionaryRef info = (CFDictionaryRef)@{@"value": @39};
    const void *sender = @"first";
    CFNotificationCenterAddObserver(local, &listener, notify, eventName, NULL, 0);
    CFNotificationCenterAddObserver(distributed, &listener, notify, eventName, sender, 0);
    CFNotificationCenterAddObserver(darwin, &listener, notify, eventName, sender, 0);
    CFNotificationCenterPostNotification(distributed, eventName, @"another", info, 1);
    CHECK(listener.calls == 0);
    CFNotificationCenterPostNotificationWithOptions(distributed, eventName, sender, info, 1);
    CHECK(listener.calls == 1 && listener.source == distributed && listener.sender == sender && listener.info == 39);
    CFNotificationCenterRemoveEveryObserver(distributed, &listener);
    CFNotificationCenterPostNotification(distributed, eventName, sender, info, 1);
    CHECK(listener.calls == 1);
    CFNotificationCenterPostNotification(darwin, eventName, @"another", info, 1);
    CHECK(listener.calls == 2 && listener.source == darwin && !listener.sender && !listener.info);
    CFNotificationCenterRemoveObserver(darwin, &listener, eventName, NULL);
    CFNotificationCenterPostNotification(darwin, eventName, NULL, NULL, 1);
    CHECK(listener.calls == 2);
    CFNotificationCenterPostNotification(local, eventName, sender, info, 1);
    CHECK(listener.calls == 3 && listener.source == local && listener.info == 39);
    CFNotificationCenterRemoveEveryObserver(local, &listener);

    CFNotificationCenterAddObserver(darwin, &listener, notify, (CFStringRef)@"removeSelf", NULL, 0);
    CFNotificationCenterPostNotification(darwin, (CFStringRef)@"removeSelf", NULL, NULL, 1);
    CFNotificationCenterPostNotification(darwin, (CFStringRef)@"removeSelf", NULL, NULL, 1);
    CHECK(listener.calls == 4 && listener.source == darwin);
    puts("PASS CF notification center isolation and removal");
    return 0;
}
int main(void) {
    @autoreleasepool {
        CHECK(!test_notify());
        CHECK(!test_centers());
        const char *utf8 = "A\xc3\xa9\xf0\x9f\x8c\x8dZ";
        CFStringRef s = CFStringCreateWithFileSystemRepresentation(NULL, utf8);
        CHECK(s && CFStringGetLength(s) == 5);
        CHECK(CFStringGetCharacterAtIndex(s, 1) == 0xe9);
        CHECK(CFStringGetCharacterAtIndex(s, -1) == 0);
        UniChar code[2] = {0};
        CFStringGetCharacters(s, CFRangeMake(2,2), code);
        CHECK(code[0] == 0xd83c && code[1] == 0xdf0d);
        CFIndex bytes = -1;
        CFRange all = CFRangeMake(0, 5);
        CHECK(CFStringGetBytes(s, all, kCFStringEncodingUTF8, 0, 0, NULL, 0, &bytes) == 5 && bytes == 8);
        UInt8 result[32] = {0};
        CHECK(CFStringGetBytes(s, all, kCFStringEncodingUTF8, 0, 0, result, 6, &bytes) == 2 && bytes == 3);
        CHECK(CFStringGetBytes(s, all, kCFStringEncodingUTF8, 0, 0, result, 8, &bytes) == 5 && bytes == 8);
        CHECK(!memcmp(utf8, result, 8));
        CHECK(CFStringGetBytes(s, all, kCFStringEncodingUTF16BE, 0, 0, result, 10, &bytes) == 5 && bytes == 10);
        CHECK(result[0] == 0 && result[1] == 'A' && result[4] == 0xd8 && result[5] == 0x3c);
        CHECK(CFStringGetBytes(s, all, kCFStringEncodingASCII, 0, 0, result, 8, &bytes) == 1 && bytes == 1);
        CHECK(CFStringGetBytes(s, all, kCFStringEncodingASCII, '?', 0, result, 8, &bytes) == 5 && bytes == 4);
        CHECK(!memcmp(result, "A??Z", 4));
        CHECK(CFStringGetBytes(s, CFRangeMake(3,5), kCFStringEncodingUTF8, 0, 0, result, 8, &bytes) == 0 && !bytes);
        CHECK(CFStringGetMaximumSizeForEncoding(5,kCFStringEncodingUTF8) == 15);
        CHECK(CFStringGetMaximumSizeForEncoding(INTPTR_MAX,kCFStringEncodingUTF8) < 0);
        CHECK(CFStringGetMaximumSizeOfFileSystemRepresentation(s) == 16);
        CHECK(CFStringHasSuffix(s, (CFStringRef)@"Z"));
        CHECK(CFStringFind(s, (CFStringRef)@"z", 1).location == 4);
        CHECK(CFStringFind(s, (CFStringRef)@"$", 0).location == -1);
        CFStringRef copy = CFStringCreateCopy(NULL, s);
        CHECK(CFStringGetLength(copy) == 5);
        CFRelease(copy); CFRelease(s);

        int64_t i = 0x20000000000001, out = 0;
        CFNumberRef n = CFNumberCreate(NULL, 4, &i);
        CHECK(n && !CFNumberIsFloatType(n));
        CHECK(CFNumberGetValue(n, 4, &out) && out == i);
        double lossy;
        CHECK(!CFNumberGetValue(n, 6, &lossy));
        CFRelease(n);
        double value = 3.25;
        n = CFNumberCreate(NULL, 6, &value);
        CHECK(n && CFNumberIsFloatType(n));
        float f;
        CHECK(CFNumberGetValue(n, 5, &f) && f == 3.25f);
        CHECK(!CFNumberGetValue(n, 4, &out) && out == 3);
        CFRelease(n);
        CHECK(CFBundleGetMainBundle());
        CHECK(kCFAbsoluteTimeIntervalSince1970 == 978307200.0);
        CFMutableDataRef data = CFDataCreateMutable(NULL, 8);
        CFDataAppendBytes(data, (const UInt8 *)"abcde", 5);
        CFDataGetBytes((CFDataRef)data, CFRangeMake(2,3), result);
        CHECK(memcmp(result, "cde", 3) == 0);
        CFRelease(data);
        const void *values[3] = {@"one", @"one", @"two"};
        CFSetRef set = CFSetCreate(NULL, values, 3, NULL);
        CHECK(set && CFSetGetCount(set) == 2);
        CFRelease(set);
        int calls = 0;
        CFArrayApplyFunction((CFArrayRef)@[@"one", @"two"], CFRangeMake(1, 1), count_value, &calls);
        CFDictionaryApplyFunction((CFDictionaryRef)@{@"a": @"b"}, count_pair, &calls);
        CHECK(calls == 2);
        const void *uuid = CFUUIDGetConstantUUIDWithBytes(NULL, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16);
        CHECK(uuid && uuid == CFUUIDGetConstantUUIDWithBytes(NULL, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16));
        UUIDBytes fields = CFUUIDGetUUIDBytes(uuid);
        CHECK(fields.bytes[0] == 1 && fields.bytes[7] == 8 && fields.bytes[15] == 16);
        CFLocaleRef loc = CFLocaleCreate(NULL, (CFStringRef)@"en_AU");
        CHECK(loc);
        CFRelease(loc);
        SCNotificationCenter local = CFNotificationCenterGetLocalCenter();
        Listener a = {0}, b = {0};
        int token = 123;
        CHECK(local && local == [NSNotificationCenter defaultCenter]);
        CFNotificationCenterAddObserver(local, &a, notify, (CFStringRef)@"event", &token, 1);
        CFNotificationCenterAddObserver(local, &b, notify, (CFStringRef)@"event", NULL, 1);
        CFNotificationCenterPostNotification(local, (CFStringRef)@"other", &token, NULL, 1);
        CHECK(a.calls == 0 && b.calls == 0);
        CFNotificationCenterPostNotification(local, (CFStringRef)@"event", &token, (CFDictionaryRef)@{@"value": @73}, 1);
        CHECK(a.calls == 1 && b.calls == 1 && a.sender == &token && b.info == 73);
        [local postNotificationName:@"event" object:@"source"];
        CHECK(a.calls == 1 && b.calls == 2);
        CFNotificationCenterRemoveObserver(local, &a, (CFStringRef)@"event", &token);
        CFNotificationCenterRemoveEveryObserver(local, &b);
        CFNotificationCenterPostNotificationWithOptions(local, (CFStringRef)@"event", &token, NULL, 0);
        CHECK(a.calls == 1 && b.calls == 2);
        CFNotificationCenterAddObserver(local, &a, notify, (CFStringRef)@"removeSelf", NULL, 1);
        CFNotificationCenterPostNotification(local, (CFStringRef)@"removeSelf", NULL, NULL, 1);
        CFNotificationCenterPostNotification(local, (CFStringRef)@"removeSelf", NULL, NULL, 1);
        CHECK(a.calls == 2);
    }
    puts("PASS ARM64 CF: Unicode, numbers, bundles, data, collections, locale, UUID and local notifications");
    return 0;
}
