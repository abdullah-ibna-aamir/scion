/* Additional CoreFoundation entry points for the ARM64 guest.
 * Scion bridges CF collections, strings and numbers to their Foundation classes. */
#import "cf.h"
extern size_t strlen(const char *);
extern void *memcpy(void *, const void *, size_t);
const CFAbsoluteTime kCFAbsoluteTimeIntervalSince1970 = 978307200.0;
CFAbsoluteTime CFDateGetAbsoluteTime(CFDateRef d) { return [(NSDate *)d timeIntervalSinceReferenceDate]; }
CFTypeRef CFAutorelease(CFTypeRef object) { return [(id)object autorelease]; }
CFIndex CFStringGetLength(CFStringRef s) { return (CFIndex)[(NSString *)s length]; }
static Boolean valid_range(CFRange r, CFIndex n) {
    return r.location >= 0 && r.length >= 0 && r.location <= n && r.length <= n - r.location;
}
UniChar CFStringGetCharacterAtIndex(CFStringRef s, CFIndex i) {
    if (i < 0 || i >= CFStringGetLength(s)) return 0;
    return [(NSString *)s characterAtIndex:(NSUInteger)i];
}
void CFStringGetCharacters(CFStringRef s, CFRange r, UniChar *chars) {
    if (chars && valid_range(r, CFStringGetLength(s)) && r.length)
        [(NSString *)s getCharacters:chars range:NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length)];
}
CFStringRef CFStringCreateCopy(CFAllocatorRef a, CFStringRef s) {
    (void)a; return (CFStringRef)[(NSString *)s copy];
}
CFStringRef CFStringCreateWithFileSystemRepresentation(CFAllocatorRef a, const char *path) {
    return path ? CFStringCreateWithCString(a, path, kCFStringEncodingUTF8) : NULL;
}
/* Scion aliases the default and null deallocators to the same pointer. Copy inputs
 * and leave their storage untouched rather than freeing potential string literals. */
CFStringRef CFStringCreateWithCStringNoCopy(CFAllocatorRef a, const char *s, CFStringEncoding enc, CFAllocatorRef dealloc) {
    (void)dealloc; return s ? CFStringCreateWithCString(a, s, enc) : NULL;
}
CFStringRef CFStringCreateWithBytesNoCopy(CFAllocatorRef a, const UInt8 *s, CFIndex n, CFStringEncoding enc, Boolean ext, CFAllocatorRef dealloc) {
    (void)dealloc; return n < 0 || (!s && n) ? NULL : CFStringCreateWithBytes(a, s, n, enc, ext);
}
Boolean CFStringHasSuffix(CFStringRef s, CFStringRef suffix) {
    return suffix && [(NSString *)s hasSuffix:(NSString *)suffix];
}
Boolean CFStringFindWithOptions(CFStringRef s, CFStringRef needle, CFRange r, CFOptionFlags opts, CFRange *out) {
    if (!s || !needle || !valid_range(r, CFStringGetLength(s))) return 0;
    NSStringCompareOptions flags = opts & (NSCaseInsensitiveSearch | NSBackwardsSearch | NSAnchoredSearch);
    NSRange ns = [(NSString *)s rangeOfString:(NSString *)needle options:flags range:NSMakeRange(r.location, r.length)];
    if (ns.location == NSNotFound) return 0;
    if (out) *out = CFRangeMake((CFIndex)ns.location, (CFIndex)ns.length);
    return 1;
}
CFRange CFStringFind(CFStringRef s, CFStringRef needle, CFOptionFlags opts) {
    CFRange out = CFRangeMake(kCFNotFound, 0);
    CFStringFindWithOptions(s, needle, CFRangeMake(0, CFStringGetLength(s)), opts, &out);
    return out;
}
CFIndex CFStringGetMaximumSizeForEncoding(CFIndex n, CFStringEncoding enc) {
    unsigned factor;
    switch (enc) {
    case kCFStringEncodingASCII: case kCFStringEncodingISOLatin1: factor = 1; break;
    case kCFStringEncodingUTF8: factor = 3; break; /* per UTF-16 unit */
    case kCFStringEncodingUTF16: case kCFStringEncodingUTF16LE: case kCFStringEncodingUTF16BE: factor = 2; break;
    case kCFStringEncodingUTF32: case kCFStringEncodingUTF32LE: case kCFStringEncodingUTF32BE: factor = 4; break;
    default: return kCFNotFound;
    }
    return n < 0 || n > INTPTR_MAX / factor ? kCFNotFound : n * factor;
}
CFIndex CFStringGetMaximumSizeOfFileSystemRepresentation(CFStringRef s) {
    CFIndex n = CFStringGetMaximumSizeForEncoding(CFStringGetLength(s), kCFStringEncodingUTF8);
    return n < 0 || n == INTPTR_MAX ? kCFNotFound : n + 1;
}
static int utf8(uint32_t c, UInt8 *buf) {
    if (c <= 127) { buf[0] = c; return 1; }
    int n = c <= 0x7ff ? 2 : c <= 0xffff ? 3 : 4;
    for (int i = n - 1; i > 0; --i) { buf[i] = 0x80 | (c & 63); c >>= 6; }
    buf[0] = (n == 2 ? 0xc0 : n == 3 ? 0xe0 : 0xf0) | c;
    return n;
}
static void fixed_bytes(UInt8 *buf, uint32_t c, unsigned width, Boolean big) {
    for (unsigned i = 0; i < width; ++i) { buf[big ? width-1-i : i] = c & 255; c >>= 8; }
}
CFIndex CFStringGetBytes(CFStringRef s, CFRange r, CFStringEncoding enc, UInt8 loss, Boolean external,
                         UInt8 *buffer, CFIndex limit, CFIndex *used) {
    if (used) *used = 0;
    if (!s || !valid_range(r, CFStringGetLength(s)) || CFStringGetMaximumSizeForEncoding(r.length, enc) < 0) return 0;
    if (!buffer) limit = INTPTR_MAX;
    if (limit < 0) return 0;
    Boolean u16 = enc == kCFStringEncodingUTF16 || enc == kCFStringEncodingUTF16LE || enc == kCFStringEncodingUTF16BE;
    Boolean u32 = enc == kCFStringEncodingUTF32 || enc == kCFStringEncodingUTF32LE || enc == kCFStringEncodingUTF32BE;
    Boolean big = enc == kCFStringEncodingUTF16BE || enc == kCFStringEncodingUTF32BE;
    CFIndex n = 0, pos = 0;
    if (external && (enc == kCFStringEncodingUTF8 || enc == kCFStringEncodingUTF16 || enc == kCFStringEncodingUTF32)) {
        UInt8 bom[4];
        if (enc == kCFStringEncodingUTF8) n = utf8(0xfeff, bom);
        else { n = u16 ? 2 : 4; fixed_bytes(bom, 0xfeff, n, 0); }
        if (limit < n) return 0;
        if (buffer) memcpy(buffer, bom, n);
    }
    while (pos < r.length) {
        UInt8 tmp[4];
        uint32_t c = [(NSString *)s characterAtIndex:r.location + pos];
        unsigned take = 1, count = 0;
        if (u16) {
            fixed_bytes(tmp, c, 2, big);
            count = 2;
        } else {
            if (c >= 0xd800 && c < 0xdc00 && pos + 1 < r.length) {
                uint32_t next = [(NSString *)s characterAtIndex:r.location + pos + 1];
                if (next >= 0xdc00 && next < 0xe000) {
                    c = 0x10000 + ((c - 0xd800) << 10) + (next - 0xdc00);
                    take = 2;
                }
            }
            if (c >= 0xd800 && c < 0xe000) {
                if (!loss) break;
                c = loss;
            }
            if (enc == kCFStringEncodingUTF8) count = utf8(c, tmp);
            else if (u32) { fixed_bytes(tmp, c, 4, big); count = 4; }
            else {
                unsigned max = enc == kCFStringEncodingASCII ? 127 : 255;
                if (c > max && !loss) break;
                tmp[0] = c > max ? loss : c;
                count = 1;
            }
        }
        if (count > limit - n) break;
        if (buffer) memcpy(buffer + n, tmp, count);
        n += count;
        pos += take;
    }
    if (used) *used = n;
    return pos;
}

/* CFNumberType as defined for Darwin LP64. Avoid narrowing a floating point
 * number outside the representable range of the destination integer. */
CFNumberRef CFNumberCreate(CFAllocatorRef a, CFIndex type, const void *p) {
    (void)a;
    if (!p) return NULL;
    long long value;
    switch (type) {
    case 1: case 7: value = *(const int8_t *)p; break;
    case 2: case 8: value = *(const int16_t *)p; break;
    case 3: case 9: value = *(const int32_t *)p; break;
    case 4: case 10: case 11: case 14: case 15: value = *(const int64_t *)p; break;
    case 5: case 12: return (CFNumberRef)[[NSNumber numberWithFloat:*(const float *)p] retain];
    case 6: case 13: case 16: return (CFNumberRef)[[NSNumber alloc] initWithDouble:*(const double *)p];
    default: return NULL;
    }
    return (CFNumberRef)[[NSNumber alloc] initWithLongLong:value];
}
Boolean CFNumberIsFloatType(CFNumberRef n) {
    const char *t = [(NSNumber *)n objCType];
    return t && (*t == 'd' || *t == 'f');
}
Boolean CFNumberGetValue(CFNumberRef n, CFIndex type, void *out) {
    if (!n || !out) return 0;
    NSNumber *v = (NSNumber *)n;
    Boolean fp = CFNumberIsFloatType(n);
    double d = [v doubleValue];
    if (type == 5 || type == 12 || type == 6 || type == 13 || type == 16) {
        double w = d;
        if (type == 5 || type == 12) {
            *(float *)out = (float)d;
            w = *(float *)out;
        } else *(double *)out = d;
        if (fp) return d == w || (d != d && w != w);
        return w >= -0x1p63 && w < 0x1p63 && (int64_t)w == [v longLongValue];
    }
    Boolean exact = 1;
    int64_t i;
    if (!fp) i = [v longLongValue];
    else if (d != d) { i = 0; exact = 0; }
    else if (d >= 0x1p63) { i = INT64_MAX; exact = 0; }
    else if (d < -0x1p63) { i = INT64_MIN; exact = 0; }
    else { i = (int64_t)d; exact = (double)i == d; }
    switch (type) {
    case 1: case 7: *(int8_t *)out = (int8_t)i; return exact && i == (int8_t)i;
    case 2: case 8: *(int16_t *)out = (int16_t)i; return exact && i == (int16_t)i;
    case 3: case 9: *(int32_t *)out = (int32_t)i; return exact && i == (int32_t)i;
    case 4: case 10: case 11: case 14: case 15: *(int64_t *)out = i; return exact;
    default: return 0;
    }
}
NSBundle *CFBundleGetMainBundle(void) { return [NSBundle mainBundle]; }
CFStringRef CFBundleGetIdentifier(NSBundle *bundle) { return (CFStringRef)[bundle bundleIdentifier]; }
NSBundle *CFBundleCreate(CFAllocatorRef a, CFURLRef url) { (void)a; return [[NSBundle alloc] initWithURL:(NSURL *)url]; }
static uint32_t code4(NSString *s, uint32_t fallback) {
    if ([s length] != 4) return fallback;
    uint32_t x = 0;
    for (unsigned i = 0; i < 4; ++i) x = (x << 8) | ([s characterAtIndex:i] & 255u);
    return x;
}
void CFBundleGetPackageInfo(NSBundle *bundle, uint32_t *kind, uint32_t *creator) {
    NSDictionary *d = [bundle infoDictionary];
    if (kind) *kind = code4([d objectForKey:@"CFBundlePackageType"], 0x3f3f3f3f);
    if (creator) *creator = code4([d objectForKey:@"CFBundleSignature"], 0x3f3f3f3f);
}

CFStringRef CFStringCreateWithCharacters(CFAllocatorRef alloc, const UniChar *chars, CFIndex n) {
    (void)alloc;
    if (n < 0 || (n && !chars) || n > INTPTR_MAX/2-1) return NULL;
    return (CFStringRef)[[NSString alloc] initWithCharacters:chars length:n];
}
CFRange CFStringGetRangeOfCharacterClusterAtIndex(CFStringRef s, CFIndex i, CFIndex kind) {
    (void)kind;
    if (i < 0 || i >= CFStringGetLength(s)) return CFRangeMake(kCFNotFound, 0);
    NSRange r = [(NSString *)s rangeOfComposedCharacterSequenceAtIndex:i];
    return CFRangeMake(r.location, r.length);
}
CFDataRef CFDataCreate(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length) {
    (void)allocator;
    if (length < 0 || (!bytes && length)) return NULL;
    return (CFDataRef)[[NSData alloc] initWithBytes:bytes length:(NSUInteger)length];
}
CFIndex CFDataGetLength(CFDataRef data) {
    return (CFIndex)[(NSData *)data length];
}
const UInt8 *CFDataGetBytePtr(CFDataRef data) {
    // The holder owns the storage. Don't create a temporary or copy here.
    return (const UInt8 *)[(NSData *)data bytes];
}
CFMutableDataRef CFDataCreateMutable(CFAllocatorRef a, CFIndex capacity) {
    (void)a;
    if (capacity < 0) return NULL;
    return (CFMutableDataRef)[[NSMutableData alloc] initWithCapacity:capacity];
}
void CFDataAppendBytes(CFMutableDataRef d, const UInt8 *p, CFIndex n) {
    if (n > 0 && p && (NSUInteger)n <= (NSUInteger)INTPTR_MAX - [(NSData *)d length])
        [(NSMutableData *)d appendBytes:p length:(NSUInteger)n];
}
void CFDataGetBytes(CFDataRef d, CFRange range, UInt8 *out) {
    NSData *x = (NSData *)d;
    if (out && range.length && valid_range(range, (CFIndex)[x length]))
        memcpy(out, (const UInt8 *)[x bytes] + range.location, range.length);
}
CFDataRef CFDataCreateWithBytesNoCopy(CFAllocatorRef alloc, const UInt8 *p, CFIndex n, CFAllocatorRef dealloc) {
    (void)dealloc;
    return CFDataCreate(alloc, p, n);
}
void CFArrayApplyFunction(CFArrayRef array, CFRange r, void (*apply)(const void *, void *), void *context) {
    if (!apply || !valid_range(r, CFArrayGetCount(array))) return;
    for (CFIndex i = 0; i < r.length; ++i)
        apply(CFArrayGetValueAtIndex(array, r.location + i), context);
}
void CFDictionaryApplyFunction(CFDictionaryRef dict, void (*apply)(const void *, const void *, void *), void *context) {
    if (!apply) return;
    NSDictionary *d = (NSDictionary *)dict;
    for (id key in d) apply(key, [d objectForKey:key], context);
}
/* As in Scion's CFArrayCreate, the contents must be Foundation-compatible objects. */
CFSetRef CFSetCreate(CFAllocatorRef alloc, const void **values, CFIndex n, const void *cb) {
    (void)alloc; (void)cb;
    if (n < 0 || (!values && n)) return NULL;
    NSArray *objects = [[NSArray alloc] initWithObjects:(const id *)values count:n];
    NSSet *result = [[NSSet alloc] initWithArray:objects];
    [objects release];
    return (CFSetRef)result;
}
CFMutableSetRef CFSetCreateMutable(CFAllocatorRef alloc, CFIndex capacity, const void *cb) {
    (void)alloc; (void)cb;
    return capacity < 0 ? NULL : (CFMutableSetRef)[[NSMutableSet alloc] initWithCapacity:capacity];
}
void CFSetAddValue(CFMutableSetRef s, const void *value) {
    if (value) [(NSMutableSet *)s addObject:(id)value];
}
CFLocaleRef CFLocaleCreate(CFAllocatorRef a, CFStringRef key) {
    (void)a;
    return key ? (CFLocaleRef)[[NSLocale alloc] initWithLocaleIdentifier:(NSString *)key] : NULL;
}
CFLocaleRef CFLocaleCopyCurrent(void) { return (CFLocaleRef)[[NSLocale currentLocale] retain]; }
CFTypeRef CFLocaleGetValue(CFLocaleRef locale, CFStringRef key) {
    return [(NSLocale *)locale objectForKey:(NSString *)key];
}
CFTypeRef CFPropertyListCreateWithData(CFAllocatorRef a, CFDataRef d, CFOptionFlags options, CFIndex *format, CFErrorRef *error) {
    (void)a;
    NSError *err = nil;
    NSPropertyListFormat f = 0;
    id result = [NSPropertyListSerialization propertyListWithData:(NSData *)d options:options format:&f error:&err];
    if (format && result) *format = (CFIndex)f;
    if (error) *error = (CFErrorRef)[err retain];
    return [result retain];
}
UUIDBytes CFUUIDGetUUIDBytes(const void *uuid) {
    UUIDBytes result = {{0}};
    [(NSUUID *)uuid getUUIDBytes:result.bytes];
    return result;
}
const void *CFUUIDGetConstantUUIDWithBytes(CFAllocatorRef alloc, UInt8 a, UInt8 b, UInt8 c, UInt8 d,
    UInt8 e, UInt8 f, UInt8 g, UInt8 h, UInt8 i, UInt8 j, UInt8 k, UInt8 l, UInt8 m, UInt8 n, UInt8 o, UInt8 p) {
    (void)alloc;
    static NSMutableDictionary *cache;
    const UInt8 bytes[16] = {a,b,c,d,e,f,g,h,i,j,k,l,m,n,o,p};
    NSData *key = [NSData dataWithBytes:bytes length:16];
    @synchronized([NSUUID class]) {
        if (!cache) cache = [[NSMutableDictionary alloc] init];
        NSUUID *value = [cache objectForKey:key];
        if (!value) {
            value = [[NSUUID alloc] initWithUUIDBytes:bytes];
            [cache setObject:value forKey:key];
            [value release];
        }
        return value;
    }
}
const CFStringRef kCFErrorDescriptionKey = (CFStringRef)@"NSDescription";
const CFAllocatorRef kCFAllocatorMallocZone = NULL;

/* The local CF broker shares Foundation's process-wide default center.
 * The sender may be an opaque C address. Do not retain or message it. */
@interface SCFLocalNotification : NSNotification {
@public
    const void *sender;
}
@end
@implementation SCFLocalNotification
- (id)object { return (id)sender; }
@end

@interface SCFObserverRelay : NSObject {
@public
    SCNotificationCenter source;
    const void *identity;
    const void *sender;
    NSString *event;
    SCNotificationCallback callback;
    unsigned active;
}
- (void)receive:(NSNotification *)note;
@end
@implementation SCFObserverRelay
- (void)receive:(NSNotification *)note {
    if (__atomic_load_n(&active, __ATOMIC_ACQUIRE))
        callback(source, (void *)identity, (CFStringRef)[note name],
                 [note object], (CFDictionaryRef)[note userInfo]);
}
- (void)dealloc { [event release]; [super dealloc]; }
@end

/* The distributed and Darwin centers have separate observer lists and no
 * cross-process transport. Delivery stays inside this guest process. */
typedef struct { SCNotificationCenter center; NSMutableArray *observers; } Registry;
static Registry local, distributed, darwin;
extern void dispatch_once(volatile long *, void (^)(void));
static void init_centers(void) {
    static volatile long once;
    dispatch_once(&once, ^{
        local.center = [NSNotificationCenter defaultCenter];
        distributed.center = [[NSNotificationCenter alloc] init];
        darwin.center = [[NSNotificationCenter alloc] init];
        local.observers = [[NSMutableArray alloc] init];
        distributed.observers = [[NSMutableArray alloc] init];
        darwin.observers = [[NSMutableArray alloc] init];
    });
}
static NSMutableArray *observers_for(SCNotificationCenter center) {
    init_centers();
    if (center == local.center) return local.observers;
    if (center == distributed.center) return distributed.observers;
    if (center == darwin.center) return darwin.observers;
    return nil;
}
SCNotificationCenter CFNotificationCenterGetLocalCenter(void) {
    init_centers();
    return local.center;
}
SCNotificationCenter CFNotificationCenterGetDistributedCenter(void) {
    init_centers();
    return distributed.center;
}
SCNotificationCenter CFNotificationCenterGetDarwinNotifyCenter(void) {
    init_centers();
    return darwin.center;
}
void CFNotificationCenterAddObserver(SCNotificationCenter center, const void *identity,
    SCNotificationCallback callback, CFStringRef name, const void *sender, CFIndex suspension) {
    (void)suspension; /* Local delivery is synchronous. */
    NSMutableArray *observers = observers_for(center);
    if (center == darwin.center) sender = NULL;
    if (!observers || !callback || !(name || sender)) return;
    SCFObserverRelay *entry = [[SCFObserverRelay alloc] init];
    entry->source = center;
    entry->identity = identity;
    entry->sender = sender;
    entry->event = [(NSString *)name copy];
    entry->callback = callback;
    __atomic_store_n(&entry->active, 1, __ATOMIC_RELEASE);
    @synchronized(center) {
        [observers addObject:entry];
        [center addObserver:entry selector:@selector(receive:) name:entry->event object:(id)sender];
    }
    [entry release];
}
void CFNotificationCenterRemoveObserver(SCNotificationCenter center, const void *identity,
    CFStringRef name, const void *sender) {
    NSMutableArray *observers = observers_for(center);
    if (!observers) return;
    if (center == darwin.center) sender = NULL;
    @synchronized(center) {
        for (NSUInteger i = [observers count]; i > 0; --i) {
            SCFObserverRelay *entry = [observers objectAtIndex:i - 1];
            if (entry->identity != identity || (sender && entry->sender != sender)) continue;
            if (name && ![entry->event isEqualToString:(NSString *)name]) continue;
            __atomic_store_n(&entry->active, 0, __ATOMIC_RELEASE);
            [center removeObserver:entry];
            [observers removeObjectAtIndex:i - 1];
        }
    }
}
void CFNotificationCenterRemoveEveryObserver(SCNotificationCenter center, const void *identity) {
    CFNotificationCenterRemoveObserver(center, identity, NULL, NULL);
}
void CFNotificationCenterPostNotification(SCNotificationCenter center, CFStringRef name, const void *sender,
    CFDictionaryRef info, Boolean deliverImmediately) {
    (void)deliverImmediately;
    if (!name || !observers_for(center)) return;
    if (center == darwin.center) { sender = NULL; info = NULL; }
    SCFLocalNotification *note = [[SCFLocalNotification alloc] initWithName:(NSString *)name
        object:nil userInfo:(NSDictionary *)info];
    note->sender = sender;
    [center postNotification:note];
    [note release];
}
void CFNotificationCenterPostNotificationWithOptions(SCNotificationCenter center, CFStringRef name,
    const void *sender, CFDictionaryRef info, CFOptionFlags options) {
    CFNotificationCenterPostNotification(center, name, sender, info, (Boolean)(options & 1));
}
