/* cf.m — more of CoreFoundation, on the toll-free bridged Foundation objects: mutable arrays and dictionaries, preferences,
 * UUIDs, encodings, bundle info, Uniform Type Identifiers, and the CFString constants of the C frameworks stubbed in
 * libSystem (stubs.c). Callback structs are accepted and ignored: CF collections here always retain like NS ones. */
#include "internal.h"
#include "cfarrayquery.h"
#undef kCFAllocatorDefault
#undef CFSTR
#define CFSTR(s) ((CFStringRef)@s)

NSStringEncoding ns_encoding(CFStringEncoding e); /* swift.m */
const CFAllocatorRef kCFAllocatorDefault = 0;
const double kCFCoreFoundationVersionNumber = 1953.3; /* macOS 13-era */
const CFStringRef _kCFBundleNumericVersionKey = CFSTR("CFBundleNumericVersion");
const CFStringRef kCFBundleIdentifierKey = CFSTR("CFBundleIdentifier"), kCFBundleNameKey = CFSTR("CFBundleName"),
    kCFBundleVersionKey = CFSTR("CFBundleVersion"), kCFBundleExecutableKey = CFSTR("CFBundleExecutable"),
    kCFBundleInfoDictionaryVersionKey = CFSTR("CFBundleInfoDictionaryVersion"), kCFBundleDevelopmentRegionKey = CFSTR("CFBundleDevelopmentRegion");
const CFStringRef kCFPreferencesAnyApplication = CFSTR("kCFPreferencesAnyApplication"), kCFPreferencesCurrentApplication = CFSTR("kCFPreferencesCurrentApplication"),
    kCFPreferencesAnyHost = CFSTR("kCFPreferencesAnyHost"), kCFPreferencesCurrentHost = CFSTR("kCFPreferencesCurrentHost"),
    kCFPreferencesAnyUser = CFSTR("kCFPreferencesAnyUser"), kCFPreferencesCurrentUser = CFSTR("kCFPreferencesCurrentUser");
typedef struct { CFIndex version; const void *retain, *release, *copyDescription, *equal, *hash; } mw_cb;
const mw_cb kCFTypeDictionaryKeyCallBacks = {0, (void *)1, (void *)1, (void *)1, (void *)1, (void *)1},
    kCFCopyStringDictionaryKeyCallBacks = {0, (void *)1, (void *)1, (void *)1, (void *)1, (void *)1},
    kCFTypeDictionaryValueCallBacks = {0, (void *)1, (void *)1, (void *)1, (void *)1, 0},
    kCFTypeArrayCallBacks = {0, (void *)1, (void *)1, (void *)1, (void *)1, 0},
    kCFTypeSetCallBacks = {0, (void *)1, (void *)1, (void *)1, (void *)1, (void *)1};

/* ---------------- arrays ---------------- */
CFMutableArrayRef CFArrayCreateMutable(CFAllocatorRef a, CFIndex cap, const void *cb) { return (CFMutableArrayRef)[[NSMutableArray alloc] init]; }
CFArrayRef CFArrayCreate(CFAllocatorRef a, const void **v, CFIndex n, const void *cb) { return (CFArrayRef)[[NSArray alloc] initWithObjects:(id *)v count:(NSUInteger)n]; }
CFMutableArrayRef CFArrayCreateMutableCopy(CFAllocatorRef a, CFIndex cap, CFArrayRef s) { return (CFMutableArrayRef)[(NSArray *)s mutableCopy]; }
/* CoreText's table tags are pointer-sized integers, not retained CF objects. */
@interface _MWRawTagArray : NSArray @end
@implementation _MWRawTagArray
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
@end
CFArrayRef _mwCFArrayCreateRawTags(const uint32_t *tags, size_t n) {
    NSMutableArray *a=[NSMutableArray array];
    for(size_t i=0;i<n;i++) [a addObject:@(tags[i])];
    return (CFArrayRef)[[_MWRawTagArray alloc] initWithArray:a];
}
const void *CFArrayGetValueAtIndex(CFArrayRef a, CFIndex i) {
    id v=[(NSArray *)a objectAtIndex:(NSUInteger)i];
    return [(id)a isKindOfClass:[_MWRawTagArray class]] ? (const void *)(uintptr_t)[v unsignedLongLongValue] : (const void *)v;
}
void CFArrayGetValues(CFArrayRef a, CFRange r, const void **v) { if ([(id)a isKindOfClass:[_MWRawTagArray class]]) { for(CFIndex i=0;i<r.length;i++) v[i]=CFArrayGetValueAtIndex(a,r.location+i); return; } [(NSArray *)a getObjects:(id *)v range:NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length)]; }
void CFArrayAppendValue(CFMutableArrayRef a, const void *v) { [(NSMutableArray *)a addObject:(id)v]; }
void CFArrayInsertValueAtIndex(CFMutableArrayRef a, CFIndex i, const void *v) { [(NSMutableArray *)a insertObject:(id)v atIndex:(NSUInteger)i]; }
void CFArraySetValueAtIndex(CFMutableArrayRef a, CFIndex i, const void *v) {
    if ((NSUInteger)i == [(NSArray *)a count]) [(NSMutableArray *)a addObject:(id)v]; else [(NSMutableArray *)a replaceObjectAtIndex:(NSUInteger)i withObject:(id)v];
}
void CFArrayRemoveValueAtIndex(CFMutableArrayRef a, CFIndex i) { [(NSMutableArray *)a removeObjectAtIndex:(NSUInteger)i]; }
void CFArrayRemoveAllValues(CFMutableArrayRef a) { [(NSMutableArray *)a removeAllObjects]; }
void CFArrayAppendArray(CFMutableArrayRef a, CFArrayRef o, CFRange r) {
    [(NSMutableArray *)a addObjectsFromArray:[(NSArray *)o subarrayWithRange:NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length)]];
}
void CFArrayReplaceValues(CFMutableArrayRef a, CFRange r, const void **v, CFIndex n) {
    [(NSMutableArray *)a replaceObjectsInRange:NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length) withObjectsFromArray:[NSArray arrayWithObjects:(id *)v count:(NSUInteger)n]];
}
/* Normal bridged CFType arrays use object equality. Preserve the existing
 * special CoreText tag representation's pointer-value equality. Arbitrary
 * caller-supplied callback representations remain outside this bridge. */
typedef struct { CFArrayRef array; const void *value; BOOL rawTags; } MWCFArraySearch;
static bool cf_array_match(const void *context,size_t i) {
    const MWCFArraySearch *search=context;
    if(search->rawTags)return CFArrayGetValueAtIndex(search->array,(CFIndex)i)==search->value;
    id item=[(NSArray *)search->array objectAtIndex:i], value=(id)search->value;
    return item==value || [item isEqual:value];
}
static CFIndex cf_array_query(CFArrayRef array,CFRange range,const void *value,MWCFArrayQuery query) {
    NSUInteger n=[(NSArray *)array count];
    if(range.location<0 || range.length<0 || (NSUInteger)range.location>n ||
       (NSUInteger)range.length>n-(NSUInteger)range.location)
        mw_raise("NSRangeException","CFArray query range out of bounds");
    MWCFArraySearch context={array,value,[(id)array isKindOfClass:[_MWRawTagArray class]]};
    size_t result=mw_cfarray_query(&context,cf_array_match,(NSUInteger)range.location,(NSUInteger)range.length,query);
    return result==MW_CFARRAY_NOT_FOUND?kCFNotFound:(CFIndex)result;
}
Boolean CFArrayContainsValue(CFArrayRef a, CFRange r, const void *v) {
    return cf_array_query(a,r,v,MW_CFARRAY_FIRST)!=kCFNotFound;
}
CFIndex CFArrayGetFirstIndexOfValue(CFArrayRef a, CFRange r, const void *v) {
    return cf_array_query(a,r,v,MW_CFARRAY_FIRST);
}
CFIndex CFArrayGetLastIndexOfValue(CFArrayRef a, CFRange r, const void *v) {
    return cf_array_query(a,r,v,MW_CFARRAY_LAST);
}
CFIndex CFArrayGetCountOfValue(CFArrayRef a, CFRange r, const void *v) {
    return cf_array_query(a,r,v,MW_CFARRAY_COUNT);
}
typedef CFComparisonResult (*CFComparatorFunction)(const void *, const void *, void *);
/* where v would be inserted to keep the range sorted (CF's documented result) */
CFIndex CFArrayBSearchValues(CFArrayRef a, CFRange r, const void *v, CFComparatorFunction cmp, void *ctx) {
    CFIndex lo = r.location, hi = r.location + r.length;
    while (lo < hi) { CFIndex m = lo + (hi - lo) / 2; if (cmp([(NSArray *)a objectAtIndex:(NSUInteger)m], v, ctx) < 0) lo = m + 1; else hi = m; }
    return lo;
}
void CFArraySortValues(CFMutableArrayRef a, CFRange r, CFComparatorFunction cmp, void *ctx) {
    NSMutableArray *m = (NSMutableArray *)a;
    NSRange nr = NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length);
    NSArray *s = [[m subarrayWithRange:nr] sortedArrayUsingComparator:^NSComparisonResult(id x, id y) { return (NSComparisonResult)cmp(x, y, ctx); }];
    [m replaceObjectsInRange:nr withObjectsFromArray:s];
}

/* ---------------- data search ---------------- */
CFRange CFDataFind(CFDataRef data, CFDataRef needle, CFRange range, CFDataSearchFlags options) {
    NSData *receiver = (NSData *)data;
    NSUInteger length = [receiver length];
    if (range.location < 0 || range.length < 0 ||
        (NSUInteger)range.location > length ||
        (NSUInteger)range.length > length-(NSUInteger)range.location)
        mw_raise("NSRangeException", "CFDataFind range out of bounds");
    NSDataSearchOptions flags = 0;
    if (options & kCFDataSearchBackwards) flags |= NSDataSearchBackwards;
    if (options & kCFDataSearchAnchored) flags |= NSDataSearchAnchored;
    NSRange match = [receiver rangeOfData:(NSData *)needle options:flags
                                  range:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length)];
    return match.location == NSNotFound ? CFRangeMake(kCFNotFound, 0) :
           CFRangeMake((CFIndex)match.location, (CFIndex)match.length);
}

/* ---------------- dictionaries ---------------- */
@interface NSMutableDictionary (MWCFKeys)
- (void)_mwUseRetainedKeys;
@end
CFMutableDictionaryRef CFDictionaryCreateMutable(CFAllocatorRef a, CFIndex cap, const void *kcb, const void *vcb) {
    NSMutableDictionary *d = [[NSMutableDictionary alloc] init];
    if (kcb != &kCFCopyStringDictionaryKeyCallBacks) [d _mwUseRetainedKeys];
    return (CFMutableDictionaryRef)d;
}
CFDictionaryRef CFDictionaryCreate(CFAllocatorRef a, const void **k, const void **v, CFIndex n, const void *kcb, const void *vcb) {
    return (CFDictionaryRef)[[NSDictionary alloc] initWithObjects:(id *)v forKeys:(id *)k count:(NSUInteger)n];
}
CFMutableDictionaryRef CFDictionaryCreateMutableCopy(CFAllocatorRef a, CFIndex cap, CFDictionaryRef d) { return (CFMutableDictionaryRef)[(NSDictionary *)d mutableCopy]; }
const void *CFDictionaryGetValue(CFDictionaryRef d, const void *k) { return k ? [(NSDictionary *)d objectForKey:(id)k] : NULL; }
Boolean CFDictionaryGetValueIfPresent(CFDictionaryRef d, const void *k, const void **v) {
    id o = k ? [(NSDictionary *)d objectForKey:(id)k] : nil;
    if (o && v) *v = o;
    return o != nil;
}
Boolean CFDictionaryContainsKey(CFDictionaryRef d, const void *k) { return k && [(NSDictionary *)d objectForKey:(id)k] != nil; }
void CFDictionarySetValue(CFMutableDictionaryRef d, const void *k, const void *v) { if (k && v) [(NSMutableDictionary *)d setObject:(id)v forKey:(id)k]; else if (k) [(NSMutableDictionary *)d removeObjectForKey:(id)k]; }
void CFDictionaryAddValue(CFMutableDictionaryRef d, const void *k, const void *v) { if (k && v && ![(NSDictionary *)d objectForKey:(id)k]) [(NSMutableDictionary *)d setObject:(id)v forKey:(id)k]; }
void CFDictionaryReplaceValue(CFMutableDictionaryRef d, const void *k, const void *v) { if (k && v && [(NSDictionary *)d objectForKey:(id)k]) [(NSMutableDictionary *)d setObject:(id)v forKey:(id)k]; }
void CFDictionaryRemoveValue(CFMutableDictionaryRef d, const void *k) { if (k) [(NSMutableDictionary *)d removeObjectForKey:(id)k]; }
void CFDictionaryRemoveAllValues(CFMutableDictionaryRef d) { [(NSMutableDictionary *)d removeAllObjects]; }
void CFDictionaryGetKeysAndValues(CFDictionaryRef d, const void **k, const void **v) {
    NSUInteger i = 0;
    for (id key in (NSDictionary *)d) { if (k) k[i] = key; if (v) v[i] = [(NSDictionary *)d objectForKey:key]; i++; }
}

/* ---------------- strings, encodings, URLs, UUIDs ---------------- */
CFStringEncoding CFStringConvertNSStringEncodingToEncoding(NSStringEncoding e) {
    switch (e) {
    case NSASCIIStringEncoding: return kCFStringEncodingASCII;
    case NSUTF8StringEncoding: return kCFStringEncodingUTF8;
    case NSISOLatin1StringEncoding: return kCFStringEncodingISOLatin1;
    case NSWindowsCP1252StringEncoding: return kCFStringEncodingWindowsLatin1;
    case NSMacOSRomanStringEncoding: return kCFStringEncodingMacRoman;
    case NSNEXTSTEPStringEncoding: return kCFStringEncodingNextStepLatin;
    case NSNonLossyASCIIStringEncoding: return kCFStringEncodingNonLossyASCII;
    case NSUTF16StringEncoding: return kCFStringEncodingUTF16;
    case NSUTF16BigEndianStringEncoding: return kCFStringEncodingUTF16BE;
    case NSUTF16LittleEndianStringEncoding: return kCFStringEncodingUTF16LE;
    case NSUTF32StringEncoding: return kCFStringEncodingUTF32;
    case NSUTF32BigEndianStringEncoding: return kCFStringEncodingUTF32BE;
    case NSUTF32LittleEndianStringEncoding: return kCFStringEncodingUTF32LE;
    case NSISOLatin2StringEncoding: return 0x0202; case NSWindowsCP1250StringEncoding: return 0x0501; case NSWindowsCP1251StringEncoding: return 0x0502;
    case NSWindowsCP1253StringEncoding: return 0x0503; case NSWindowsCP1254StringEncoding: return 0x0504; case NSShiftJISStringEncoding: return 0x0A01;
    case NSJapaneseEUCStringEncoding: return 0x0920; case NSISO2022JPStringEncoding: return 0x0820; case NSSymbolStringEncoding: return 33;
    }
    return (e & 0x80000000u) ? (CFStringEncoding)(e & 0x7fffffffu) : 0xffffffffu; /* kCFStringEncodingInvalidId */
}
NSStringEncoding CFStringConvertEncodingToNSStringEncoding(CFStringEncoding e) {
    switch (e) {
    case kCFStringEncodingMacRoman: return NSMacOSRomanStringEncoding;
    case kCFStringEncodingWindowsLatin1: return NSWindowsCP1252StringEncoding;
    case kCFStringEncodingNextStepLatin: return NSNEXTSTEPStringEncoding;
    case kCFStringEncodingNonLossyASCII: return NSNonLossyASCIIStringEncoding;
    case kCFStringEncodingUTF16BE: return NSUTF16BigEndianStringEncoding;
    case kCFStringEncodingUTF32: return NSUTF32StringEncoding;
    case kCFStringEncodingUTF32BE: return NSUTF32BigEndianStringEncoding;
    case kCFStringEncodingUTF32LE: return NSUTF32LittleEndianStringEncoding;
    case 0x0202: return NSISOLatin2StringEncoding; case 0x0501: return NSWindowsCP1250StringEncoding; case 0x0502: return NSWindowsCP1251StringEncoding;
    case 0x0503: return NSWindowsCP1253StringEncoding; case 0x0504: return NSWindowsCP1254StringEncoding; case 0x0A01: return NSShiftJISStringEncoding;
    case 0x0920: return NSJapaneseEUCStringEncoding; case 0x0820: return NSISO2022JPStringEncoding; case 33: return NSSymbolStringEncoding;
    case kCFStringEncodingASCII: case kCFStringEncodingUTF8: case kCFStringEncodingISOLatin1: case kCFStringEncodingUTF16: case kCFStringEncodingUTF16LE:
        return ns_encoding(e);
    }
    return 0x80000000u | e;
}
CFStringRef CFStringGetNameOfEncoding(CFStringEncoding e) { return (CFStringRef)[NSString localizedNameOfStringEncoding:CFStringConvertEncodingToNSStringEncoding(e)]; }
/* CFString's documented indices and lengths are UTF-16 units, matching
 * the existing NSString model and its line/paragraph bounds. */
CFIndex CFStringGetLength(CFStringRef s) { return (CFIndex)[(NSString *)s length]; }
static BOOL cf_string_range(NSString *s, CFRange r, NSRange *out) {
    NSUInteger n = [s length];
    if (r.location < 0 || r.length < 0 || (NSUInteger)r.location > n ||
        (NSUInteger)r.length > n - (NSUInteger)r.location) {
        mw_raise("NSRangeException", "CFString range out of bounds");
        return NO;
    }
    *out = NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length);
    return YES;
}
UniChar CFStringGetCharacterAtIndex(CFStringRef s, CFIndex index) {
    if (index < 0 || (NSUInteger)index >= [(NSString *)s length]) {
        mw_raise("NSRangeException", "CFString index out of bounds");
        return 0;
    }
    return [(NSString *)s characterAtIndex:(NSUInteger)index];
}
void CFStringGetCharacters(CFStringRef s, CFRange r, UniChar *buffer) {
    NSRange range;
    if (!cf_string_range((NSString *)s, r, &range) || !range.length) return;
    if (!buffer) {
        mw_raise("NSInvalidArgumentException", "CFStringGetCharacters requires a destination");
        return;
    }
    [(NSString *)s getCharacters:buffer range:range];
}
CFStringRef CFStringCreateWithSubstring(CFAllocatorRef a, CFStringRef s, CFRange r) {
    (void)a;
    NSRange range;
    if (!cf_string_range((NSString *)s, r, &range)) return NULL;
    return (CFStringRef)[[(NSString *)s substringWithRange:range] copy];
}
static void cf_string_bounds(CFStringRef s, CFRange r, CFIndex *begin, CFIndex *end, CFIndex *contents, BOOL paragraph) {
    NSRange range;
    if (!cf_string_range((NSString *)s, r, &range)) return;
    NSUInteger startValue, endValue, contentsValue;
    if (paragraph)
        [(NSString *)s getParagraphStart:begin ? &startValue : NULL end:end ? &endValue : NULL
                             contentsEnd:contents ? &contentsValue : NULL forRange:range];
    else
        [(NSString *)s getLineStart:begin ? &startValue : NULL end:end ? &endValue : NULL
                        contentsEnd:contents ? &contentsValue : NULL forRange:range];
    if (begin) *begin = (CFIndex)startValue;
    if (end) *end = (CFIndex)endValue;
    if (contents) *contents = (CFIndex)contentsValue;
}
void CFStringGetLineBounds(CFStringRef s, CFRange r, CFIndex *begin, CFIndex *end, CFIndex *contents) {
    cf_string_bounds(s, r, begin, end, contents, NO);
}
void CFStringGetParagraphBounds(CFStringRef s, CFRange r, CFIndex *begin, CFIndex *end, CFIndex *contents) {
    cf_string_bounds(s, r, begin, end, contents, YES);
}
const char *CFStringGetCStringPtr(CFStringRef s, CFStringEncoding e) { return NULL; } /* allowed: callers fall back to CFStringGetCString */
Boolean CFStringGetCString(CFStringRef s, char *buf, CFIndex n, CFStringEncoding e) {
    return [(NSString *)s getCString:buf maxLength:(NSUInteger)n encoding:ns_encoding(e)];
}
Boolean CFStringGetFileSystemRepresentation(CFStringRef s, char *buf, CFIndex n) { return [(NSString *)s getFileSystemRepresentation:buf maxLength:(NSUInteger)n]; }
Boolean CFURLGetFileSystemRepresentation(CFURLRef u, Boolean resolve, UInt8 *buf, CFIndex n) {
    NSString *p = [(NSURL *)u path];
    return p && [p getFileSystemRepresentation:(char *)buf maxLength:(NSUInteger)n];
}
const void *CFUUIDCreate(CFAllocatorRef a) { return [[NSUUID alloc] init]; } /* CFUUIDRef: only CFUUIDCreateString reads it */
CFStringRef CFUUIDCreateString(CFAllocatorRef a, const void *u) { return (CFStringRef)[[(NSUUID *)u UUIDString] copy]; }

/* ---------------- bundles and preferences ---------------- */
CFDictionaryRef CFBundleCopyInfoDictionaryInDirectory(CFURLRef url) {
    NSString *d = [(NSURL *)url path];
    for (NSString *p in @[@"Contents/Info.plist", @"Resources/Info.plist", @"Info.plist"]) {
        NSDictionary *i = [NSDictionary dictionaryWithContentsOfFile:[d stringByAppendingPathComponent:p]];
        if (i) return (CFDictionaryRef)[i retain];
    }
    return NULL;
}
static NSUserDefaults *prefs_for(CFStringRef app) {
    if (!app || [(NSString *)app isEqualToString:(NSString *)kCFPreferencesCurrentApplication] || [(NSString *)app isEqualToString:[[NSBundle mainBundle] bundleIdentifier]])
        return [NSUserDefaults standardUserDefaults];
    return [[[NSUserDefaults alloc] initWithSuiteName:(NSString *)app] autorelease];
}
const void *CFPreferencesCopyAppValue(CFStringRef k, CFStringRef app) { return [[prefs_for(app) objectForKey:(NSString *)k] retain]; }
Boolean CFPreferencesGetAppBooleanValue(CFStringRef k, CFStringRef app, Boolean *ok) {
    id v = [prefs_for(app) objectForKey:(NSString *)k];
    if (ok) *ok = v != nil;
    return [v respondsToSelector:@selector(boolValue)] && [v boolValue];
}
CFIndex CFPreferencesGetAppIntegerValue(CFStringRef k, CFStringRef app, Boolean *ok) {
    id v = [prefs_for(app) objectForKey:(NSString *)k];
    if (ok) *ok = v != nil;
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
}
void CFPreferencesSetAppValue(CFStringRef k, const void *v, CFStringRef app) { [prefs_for(app) setObject:(id)v forKey:(NSString *)k]; }
void CFPreferencesSetValue(CFStringRef k, const void *v, CFStringRef app, CFStringRef user, CFStringRef host) { CFPreferencesSetAppValue(k, v, app); }
const void *CFPreferencesCopyValue(CFStringRef k, CFStringRef app, CFStringRef user, CFStringRef host) { return CFPreferencesCopyAppValue(k, app); }
Boolean CFPreferencesAppSynchronize(CFStringRef app) { return [prefs_for(app) synchronize]; }
Boolean CFPreferencesSynchronize(CFStringRef app, CFStringRef user, CFStringRef host) { return [prefs_for(app) synchronize]; }

/* seconds since 1904 (Carbon UTCDateTime seconds) to CFAbsoluteTime */
int32_t UCConvertSecondsToCFAbsoluteTime(uint32_t secs, CFAbsoluteTime *t) { if (t) *t = (double)secs - 3061152000.0; return 0; }

/* ---------------- Uniform Type Identifiers (the old CoreServices calls) ---------------- */
const CFStringRef kUTTagClassFilenameExtension = CFSTR("public.filename-extension"), kUTTagClassMIMEType = CFSTR("public.mime-type");
const CFStringRef kUTTypeItem = CFSTR("public.item"), kUTTypeData = CFSTR("public.data"), kUTTypeContent = CFSTR("public.content"),
    kUTTypeText = CFSTR("public.text"), kUTTypePlainText = CFSTR("public.plain-text"), kUTTypeUTF8PlainText = CFSTR("public.utf8-plain-text"),
    kUTTypeURL = CFSTR("public.url"), kUTTypeFileURL = CFSTR("public.file-url"), kUTTypeImage = CFSTR("public.image"),
    kUTTypePNG = CFSTR("public.png"), kUTTypeJPEG = CFSTR("public.jpeg"), kUTTypeTIFF = CFSTR("public.tiff"), kUTTypePDF = CFSTR("com.adobe.pdf"),
    kUTTypeFolder = CFSTR("public.folder"), kUTTypeDirectory = CFSTR("public.directory"), kUTTypeVolume = CFSTR("public.volume"),
    kUTTypePackage = CFSTR("com.apple.package"), kUTTypeBundle = CFSTR("com.apple.bundle"), kUTTypeApplication = CFSTR("com.apple.application"),
    kUTTypeApplicationBundle = CFSTR("com.apple.application-bundle"), kUTTypeExecutable = CFSTR("public.executable"),
    kUTTypeSymLink = CFSTR("public.symlink"), kUTTypeArchive = CFSTR("public.archive"), kUTTypeDiskImage = CFSTR("public.disk-image"),
    kUTTypeJSON = CFSTR("public.json"), kUTTypeXML = CFSTR("public.xml"), kUTTypeSourceCode = CFSTR("public.source-code");
Boolean UTTypeEqual(CFStringRef a, CFStringRef b) { return a && b && [(NSString *)a isEqualToString:(NSString *)b]; }
/* ponytail: a small built-in hierarchy (everything is public.item; files are public.data; texts and images are content) */
Boolean UTTypeConformsTo(CFStringRef a, CFStringRef b) {
    if (!a || !b) return false;
    NSString *t = (NSString *)a, *u = (NSString *)b;
    if ([t isEqualToString:u] || [u isEqualToString:@"public.item"]) return true;
    static NSDictionary *parent;
    if (!parent) parent = [@{@"public.plain-text": @"public.text", @"public.utf8-plain-text": @"public.plain-text", @"public.text": @"public.data",
        @"public.source-code": @"public.plain-text", @"public.json": @"public.text", @"public.xml": @"public.text", @"public.png": @"public.image",
        @"public.jpeg": @"public.image", @"public.tiff": @"public.image", @"public.image": @"public.data", @"com.adobe.pdf": @"public.data",
        @"public.folder": @"public.directory", @"com.apple.package": @"public.directory", @"com.apple.bundle": @"public.directory",
        @"com.apple.application-bundle": @"com.apple.application", @"com.apple.application": @"com.apple.bundle", @"public.archive": @"public.data",
        @"public.disk-image": @"public.archive", @"public.executable": @"public.data", @"public.file-url": @"public.url", @"public.url": @"public.data"} retain];
    for (NSString *p = parent[t]; p; p = parent[p]) if ([p isEqualToString:u]) return true;
    return false;
}
CFStringRef UTTypeCreatePreferredIdentifierForTag(CFStringRef tagClass, CFStringRef tag, CFStringRef conforming) {
    static NSDictionary *ext;
    if (!ext) ext = [@{@"txt": @"public.plain-text", @"text": @"public.plain-text", @"png": @"public.png", @"jpg": @"public.jpeg", @"jpeg": @"public.jpeg",
        @"tif": @"public.tiff", @"tiff": @"public.tiff", @"pdf": @"com.adobe.pdf", @"json": @"public.json", @"xml": @"public.xml", @"app": @"com.apple.application-bundle"} retain];
    NSString *u = ext[[(NSString *)tag lowercaseString]];
    return (CFStringRef)[(u ?: [@"dyn.ah62d4rv4ge8" stringByAppendingString:(NSString *)tag]) copy];
}

/* Property lists: use the existing Foundation serializer but validate the object graph
 * first. An ancestor chain distinguishes cycles from the valid sharing of a subtree.
 * The depth limit matches the Foundation property-list reader's bound. */
static BOOL cf_plist_valid(id obj, BOOL openStep, id *ancestors, unsigned depth) {
    if (!obj || depth > 512) return NO;
    if ([obj isKindOfClass:[NSString class]] || [obj isKindOfClass:[NSData class]]) return YES;
    if ([obj isKindOfClass:[NSNumber class]] || [obj isKindOfClass:[NSDate class]]) return !openStep;
    BOOL array = [obj isKindOfClass:[NSArray class]];
    if (!array && ![obj isKindOfClass:[NSDictionary class]]) return NO;
    for (unsigned i = 0; i < depth; i++) if (ancestors[i] == obj) return NO;
    /* Keep the ancestry storage local to the caller of this helper. */
    ancestors[depth] = obj;
    for (id item in obj) {
        if (!array && ![item isKindOfClass:[NSString class]]) return NO;
        if (!cf_plist_valid(array ? item : [obj objectForKey:item], openStep, ancestors, depth + 1)) return NO;
    }
    return YES;
}
Boolean CFPropertyListIsValid(CFPropertyListRef propertyList, CFPropertyListFormat format) {
    if (format != kCFPropertyListXMLFormat_v1_0 && format != kCFPropertyListBinaryFormat_v1_0 &&
        format != kCFPropertyListOpenStepFormat) return false;
    id ancestors[513];
    return cf_plist_valid((id)propertyList, format == kCFPropertyListOpenStepFormat, ancestors, 0);
}
static void cf_plist_write_error(CFErrorRef *out, NSError *error, NSString *message) {
    if (!out) return;
    if (!error) error = [NSError errorWithDomain:NSCocoaErrorDomain code:3852
                                       userInfo:@{NSLocalizedDescriptionKey: message}];
    *out = (CFErrorRef)[error retain];
}
CFDataRef CFPropertyListCreateData(CFAllocatorRef allocator, CFPropertyListRef propertyList,
                                  CFPropertyListFormat format, CFOptionFlags options, CFErrorRef *error) {
    (void)allocator; (void)options; /* reserved flags; use the bridged Foundation allocator */
    if (error) *error = NULL;
    if ((format != kCFPropertyListXMLFormat_v1_0 && format != kCFPropertyListBinaryFormat_v1_0) ||
        !CFPropertyListIsValid(propertyList, format)) {
        cf_plist_write_error(error, nil, @"Invalid property list or unsupported output format");
        return NULL;
    }
    NSError *problem = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:(id)propertyList
                                  format:(NSPropertyListFormat)format options:0 error:&problem];
    if (!data) cf_plist_write_error(error, problem, @"Could not serialize property list");
    return (CFDataRef)[data retain];
}
CFDataRef CFPropertyListCreateXMLData(CFAllocatorRef allocator, CFPropertyListRef propertyList) {
    return CFPropertyListCreateData(allocator, propertyList, kCFPropertyListXMLFormat_v1_0, 0, NULL);
}
/* Each container is rebuilt; keys are always copied as immutable strings, and
 * string/data leaves are copied with the requested mutability independently. */
static id cf_plist_deep_copy(id obj, CFOptionFlags mutability) {
    if ([obj isKindOfClass:[NSArray class]]) {
        NSMutableArray *array = [[NSMutableArray alloc] initWithCapacity:[obj count]];
        for (id item in obj) {
            id child = cf_plist_deep_copy(item, mutability);
            [array addObject:child]; [child release];
        }
        if (mutability) return array;
        id immutable = [array copy]; [array release]; return immutable;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *dict = [[NSMutableDictionary alloc] initWithCapacity:[obj count]];
        for (NSString *key in obj) {
            NSString *keyCopy = [key copy];
            id child = cf_plist_deep_copy([obj objectForKey:key], mutability);
            [dict setObject:child forKey:keyCopy]; [child release]; [keyCopy release];
        }
        if (mutability) return dict;
        id immutable = [dict copy]; [dict release]; return immutable;
    }
    if (mutability == kCFPropertyListMutableContainersAndLeaves &&
        ([obj isKindOfClass:[NSString class]] || [obj isKindOfClass:[NSData class]]))
        return [obj mutableCopy];
    return [obj copy];
}
CFPropertyListRef CFPropertyListCreateDeepCopy(CFAllocatorRef allocator, CFPropertyListRef propertyList,
                                              CFOptionFlags mutabilityOption) {
    (void)allocator;
    if (mutabilityOption > kCFPropertyListMutableContainersAndLeaves ||
        !CFPropertyListIsValid(propertyList, kCFPropertyListBinaryFormat_v1_0)) return NULL;
    return (CFPropertyListRef)cf_plist_deep_copy((id)propertyList, mutabilityOption);
}

/* ---------------- CFString constants of the C frameworks in stubs.c ---------------- */
const CFStringRef kDADiskDescriptionBusNameKey = CFSTR("DABusName"), kDADiskDescriptionMediaBSDNameKey = CFSTR("DAMediaBSDName"),
    kDADiskDescriptionMediaNameKey = CFSTR("DAMediaName"), kDADiskDescriptionMediaWholeKey = CFSTR("DAMediaWhole"),
    kDADiskDescriptionVolumeNameKey = CFSTR("DAVolumeName"), kDADiskDescriptionVolumeNetworkKey = CFSTR("DAVolumeNetwork"),
    kDADiskDescriptionMediaSizeKey = CFSTR("DAMediaSize");
const CFStringRef kSMDomainSystemLaunchd = CFSTR("kSMDomainSystemLaunchd"), kSMDomainUserLaunchd = CFSTR("kSMDomainUserLaunchd");
/* ServiceManagement: launchd has no jobs here (an empty array, owned by the caller, as apps force-unwrap it) */
CFArrayRef SMCopyAllJobDictionaries(CFStringRef domain) { return CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks); }
const CFStringRef kSecDigestSHA1 = CFSTR("SHA1"), kSecDigestSHA2 = CFSTR("SHA2"), kSecTransformInputAttributeName = CFSTR("INPUT"),
    kSecTransformOutputAttributeName = CFSTR("OUTPUT");

/* ---------------- attributed strings (NSAttributedString; CoreText lays them out) ---------------- */
#define AS(x) ((NSAttributedString *)(x))
#define MAS(x) ((NSMutableAttributedString *)(x))
static NSRange ns_range(CFRange r) { return NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length); }
static void out_range(CFRange *eff, NSRange r) { if (eff) *eff = (CFRange){(CFIndex)r.location, (CFIndex)r.length}; }
CFAttributedStringRef CFAttributedStringCreate(CFAllocatorRef a, CFStringRef s, CFDictionaryRef attrs) {
    return (CFAttributedStringRef)[[NSAttributedString alloc] initWithString:(NSString *)s attributes:(NSDictionary *)attrs];
}
CFAttributedStringRef CFAttributedStringCreateCopy(CFAllocatorRef a, CFAttributedStringRef s) { return (CFAttributedStringRef)[AS(s) copy]; }
CFAttributedStringRef CFAttributedStringCreateWithSubstring(CFAllocatorRef a, CFAttributedStringRef s, CFRange r) {
    return (CFAttributedStringRef)[[AS(s) attributedSubstringFromRange:ns_range(r)] copy];
}
CFMutableAttributedStringRef CFAttributedStringCreateMutable(CFAllocatorRef a, CFIndex max) { return (CFMutableAttributedStringRef)[[NSMutableAttributedString alloc] init]; }
CFMutableAttributedStringRef CFAttributedStringCreateMutableCopy(CFAllocatorRef a, CFIndex max, CFAttributedStringRef s) { return (CFMutableAttributedStringRef)[AS(s) mutableCopy]; }
CFIndex CFAttributedStringGetLength(CFAttributedStringRef s) { return (CFIndex)[AS(s) length]; }
CFStringRef CFAttributedStringGetString(CFAttributedStringRef s) { return (CFStringRef)[AS(s) string]; }
CFDictionaryRef CFAttributedStringGetAttributes(CFAttributedStringRef s, CFIndex i, CFRange *eff) {
    NSRange r; NSDictionary *d = [AS(s) attributesAtIndex:(NSUInteger)i effectiveRange:&r];
    out_range(eff, r);
    return (CFDictionaryRef)d;
}
CFTypeRef CFAttributedStringGetAttribute(CFAttributedStringRef s, CFIndex i, CFStringRef name, CFRange *eff) {
    NSRange r; id v = [AS(s) attribute:(NSString *)name atIndex:(NSUInteger)i effectiveRange:&r];
    out_range(eff, r);
    return v;
}
CFDictionaryRef CFAttributedStringGetAttributesAndLongestEffectiveRange(CFAttributedStringRef s, CFIndex i, CFRange in, CFRange *eff) {
    NSRange r; NSDictionary *d = [AS(s) attributesAtIndex:(NSUInteger)i longestEffectiveRange:eff?&r:NULL inRange:ns_range(in)];
    if (eff) out_range(eff, r);
    return (CFDictionaryRef)d;
}
CFTypeRef CFAttributedStringGetAttributeAndLongestEffectiveRange(CFAttributedStringRef s, CFIndex i, CFStringRef name, CFRange in, CFRange *eff) {
    NSRange r; id v=[AS(s) attribute:(NSString *)name atIndex:(NSUInteger)i longestEffectiveRange:eff?&r:NULL inRange:ns_range(in)];
    if (eff) out_range(eff,r);
    return (CFTypeRef)v;
}
void CFAttributedStringReplaceString(CFMutableAttributedStringRef s, CFRange r, CFStringRef str) { [MAS(s) replaceCharactersInRange:ns_range(r) withString:(NSString *)str]; }
CFMutableStringRef CFAttributedStringGetMutableString(CFMutableAttributedStringRef s) { return (CFMutableStringRef)[MAS(s) mutableString]; }
void CFAttributedStringSetAttributes(CFMutableAttributedStringRef s, CFRange r, CFDictionaryRef a, Boolean clear) {
    if (clear) [MAS(s) setAttributes:(NSDictionary *)a range:ns_range(r)]; else [MAS(s) addAttributes:(NSDictionary *)a range:ns_range(r)];
}
void CFAttributedStringSetAttribute(CFMutableAttributedStringRef s, CFRange r, CFStringRef name, CFTypeRef v) { [MAS(s) addAttribute:(NSString *)name value:(id)v range:ns_range(r)]; }
void CFAttributedStringRemoveAttribute(CFMutableAttributedStringRef s, CFRange r, CFStringRef name) { [MAS(s) removeAttribute:(NSString *)name range:ns_range(r)]; }
void CFAttributedStringReplaceAttributedString(CFMutableAttributedStringRef s, CFRange r, CFAttributedStringRef with) {
    [MAS(s) replaceCharactersInRange:ns_range(r) withAttributedString:AS(with)];
}
void CFAttributedStringBeginEditing(CFMutableAttributedStringRef s) { [MAS(s) beginEditing]; }
void CFAttributedStringEndEditing(CFMutableAttributedStringRef s) { [MAS(s) endEditing]; }
