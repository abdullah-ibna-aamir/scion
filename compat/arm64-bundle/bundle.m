/* Bridge CF URLs and bundle symbol lookups to Scion's guest Foundation and dyld.
 * Retain counts follow the Core Foundation Create/Copy convention. */
#import <Foundation/Foundation.h>
// CF observers compare notification names by string value.
NSString * const kMACaptionAppearanceSettingsChangedNotification = @"MACaptionAppearanceSettingsChangedNotification";
// There is no Apple Open Directory daemon on this host. Expose an
// unavailable session and an error, without reading host account records.
@interface ODSession : NSObject
@end
@implementation ODSession
+ (id)defaultSession { return nil; }
- (id)nodeNamesAndReturnError:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:@"NSPOSIXErrorDomain" code:45 userInfo:nil];
    return nil;
}
@end
@interface ODNode : NSObject
@end
@implementation ODNode
+ (id)nodeWithSession:(id)session type:(unsigned)type error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:@"NSPOSIXErrorDomain" code:45 userInfo:nil];
    return nil;
}
@end

// CryptoTokenKit depends on a macOS token daemon. An unavailable watcher
// cannot return a token or claim to have registered a callback.
@interface TKTokenWatcher : NSObject
@end
@implementation TKTokenWatcher
- (id)init { [self release]; return nil; }
@end

// Apple-specific keys can appear in dictionaries even when the hardware
// service isn't present. Fail closed for these operations. Do not consult
// the user's Windows credentials, infer entitlements, or supply fake keys.
#define SEC_NAME(symbol) NSString * const symbol = @#symbol
SEC_NAME(kSecAttrTokenIDSecureEnclave);
SEC_NAME(kSecAttrTokenID);
SEC_NAME(kSecAttrAccessControl);
SEC_NAME(kSecAttrAccessGroup);
SEC_NAME(kSecAttrAccessible);
SEC_NAME(kSecAttrAccessibleAfterFirstUnlock);
SEC_NAME(kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly);
SEC_NAME(kSecAttrAccessibleWhenUnlockedThisDeviceOnly);
SEC_NAME(kSecAttrAccount);
SEC_NAME(kSecAttrApplicationLabel);
SEC_NAME(kSecAttrApplicationTag);
SEC_NAME(kSecAttrCanSign);
SEC_NAME(kSecAttrCreationDate);
SEC_NAME(kSecAttrIsPermanent);
SEC_NAME(kSecAttrKeySizeInBits);
SEC_NAME(kSecAttrKeyType);
SEC_NAME(kSecAttrKeyTypeECSECPrimeRandom);
SEC_NAME(kSecAttrLabel);
SEC_NAME(kSecAttrModificationDate);
SEC_NAME(kSecAttrService);
SEC_NAME(kSecAttrSynchronizable);
SEC_NAME(kSecAttrType);
SEC_NAME(kSecClass);
SEC_NAME(kSecClassKey);
SEC_NAME(kSecClassGenericPassword);
SEC_NAME(kSecClassIdentity);
SEC_NAME(kSecClassCertificate);
SEC_NAME(kSecMatchLimit);
SEC_NAME(kSecMatchLimitAll);
SEC_NAME(kSecMatchLimitOne);
SEC_NAME(kSecPrivateKeyAttrs);
SEC_NAME(kSecReturnAttributes);
SEC_NAME(kSecReturnData);
SEC_NAME(kSecReturnRef);
SEC_NAME(kSecUseAuthenticationContext);
SEC_NAME(kSecUseDataProtectionKeychain);
SEC_NAME(kSecValueData);
SEC_NAME(kSecValueRef);
SEC_NAME(kSecPolicyAppleSSL);
SEC_NAME(kSecPolicyOid);
#undef SEC_NAME
enum { sec_unavailable = -25291 };
// Code identity and requirements rely on the Darwin code signing
// service. Keys can be composed on Windows, but verification is unavailable.
NSString *const kSecGuestAttributePid = @"pid", *const kSecGuestAttributeAudit = @"audit";
NSString *const kSecGuestAttributeDynamicCode = @"dynamicCode";
NSString *const kSecGuestAttributeDynamicCodeInfoPlist = @"dynamicCodeInfoPlist";
NSString *const kSecCodeInfoCertificates = @"certificates", *const kSecCodeInfoMainExecutable = @"main-executable";
NSString *const kSecCodeInfoPList = @"info-plist", *const kSecCodeInfoUnique = @"unique";
int SecCodeCopyGuestWithAttributes(void *host,id attributes,unsigned flags,void **guest) {
    (void)host; (void)attributes; (void)flags;
    if (guest) *guest = NULL;
    return sec_unavailable;
}
int SecCodeCopySelf(unsigned flags,void **code) {
    return SecCodeCopyGuestWithAttributes(NULL,nil,flags,code);
}
int SecRequirementCreateWithString(id text,unsigned flags,void **requirement) {
    (void)text; (void)flags;
    if (requirement) *requirement = NULL;
    return sec_unavailable;
}
int SecCodeCheckValidity(void *code,unsigned flags,void *requirement) {
    (void)code; (void)flags; (void)requirement;
    return sec_unavailable;
}
int SecStaticCodeCheckValidity(void *code,unsigned flags,void *requirement) {
    return SecCodeCheckValidity(code,flags,requirement);
}
static void *missing_provider(NSError **error) {
    if (error) *error = [[NSError alloc] initWithDomain:@"NSOSStatusErrorDomain" code:sec_unavailable userInfo:nil];
    return NULL;
}
void *SecAccessControlCreateWithFlags(void *alloc,id protection,unsigned long flags,NSError **error) {
    (void)alloc; (void)protection; (void)flags;
    return missing_provider(error);
}
void *SecKeyCreateRandomKey(id options,NSError **error) { (void)options; return missing_provider(error); }
int SecItemCopyMatching(id query,void **result) {
    (void)query;
    if (result) *result = NULL;
    return sec_unavailable;
}
int SecItemAdd(id attrs,void **result) { return SecItemCopyMatching(attrs,result); }
int SecItemDelete(id query) { (void)query; return sec_unavailable; }
int SecItemUpdate(id query,id attrs) { (void)query; (void)attrs; return sec_unavailable; }
int SecKeychainCopyDefault(void **result) { return SecItemCopyMatching(nil,result); }
int SecKeychainAddCallback(void *cb,uint32_t mask,void *ctx) {
    (void)cb; (void)mask; (void)ctx;
    return sec_unavailable;
}
int SecKeychainGetStatus(void *keychain,uint32_t *flags) {
    (void)keychain;
    if (flags) *flags = 0;
    return sec_unavailable;
}
// Absence of a Mac trust store must never report successful verification.
int SecTrustSettingsCopyCertificates(unsigned domain,void **certificates) {
    (void)domain;
    return SecItemCopyMatching(nil,certificates);
}
int SecTrustSettingsCopyTrustSettings(void *cert,unsigned domain,void **settings) {
    (void)cert;
    return SecTrustSettingsCopyCertificates(domain,settings);
}
void *SecPolicyCopyProperties(void *policy) { (void)policy; return NULL; }
unsigned char CGPreflightScreenCaptureAccess(void) { return 0; }
extern int scion_current_session(void) __attribute__((weak_import));
id CGSessionCopyCurrentDictionary(void) {
    int state = scion_current_session ? scion_current_session() : -1;
    if (state < 0) return nil;
    return [@{@"CGSSessionScreenIsLocked": @((BOOL)!!(state & 1)),
              @"kCGSSessionOnConsoleKey": @((BOOL)!!(state & 2))} copy];
}
unsigned char CGRequestScreenCaptureAccess(void) { return 0; }
extern void *dlopen(const char *, int);
extern void *dlsym(void *, const char *);

// Darwin arm64 uses the 64-bit inode layout unconditionally. Run filter
// and comparator callbacks on the guest side of the ABI.
struct FileEntry {
    uint64_t inode, offset;
    uint16_t record_length, name_length;
    uint8_t type;
    char name[1024];
    uint8_t padding[3];
};
extern void *opendir(const char *);
extern int readdir_r(void *, struct FileEntry *, struct FileEntry **);
extern int closedir(void *);
extern int *__error(void);
extern void *malloc(size_t), *realloc(void *, size_t);
extern void free(void *);
extern void qsort(void *, size_t, size_t, int (*)(const void *,const void *));
int scandir(const char *path, struct FileEntry ***result, int (*filter)(const struct FileEntry *),
            int (*compare)(const struct FileEntry **,const struct FileEntry **)) {
    if (!result || !path) { *__error() = 22; return -1; }
    *result = NULL;
    void *dir = opendir(path);
    if (!dir) return -1;
    struct FileEntry **files = NULL, item, *found;
    int count = 0, err;
    size_t capacity = 0;
    while (!(err = readdir_r(dir,&item,&found)) && found) {
        if (filter && !filter(found)) continue;
        if (count == 0x7fffffff) { err = 84; break; }
        if ((size_t)count == capacity) {
            capacity = capacity ? 2*capacity : 16;
            void *p = realloc(files,capacity * sizeof(*files));
            if (!p) { err = 12; break; }
            files = p;
        }
        files[count] = malloc(sizeof item);
        if (!files[count]) { err = 12; break; }
        *files[count++] = item;
    }
    closedir(dir);
    if (err) {
        while (count) free(files[--count]);
        free(files);
        *__error() = err;
        return -1;
    }
    if (compare && count > 1)
        qsort(files,count,sizeof(*files),(int (*)(const void *,const void *))compare);
    *result = files;
    return count;
}
// Byte-oriented filename matching in the C locale. Keep only the last
// wildcard checkpoint, avoiding recursion for long data or many stars.
enum { NO_ESCAPE=1, PATH_NAME=2, PERIOD=4, LEADING_DIR=8, CASE_FOLD=16 };
static int fold(unsigned char c, int f) {
    return (f & CASE_FOLD) && c >= 'A' && c <= 'Z' ? c + 'a'-'A' : c;
}
static int match_set(const char **cursor, unsigned char c, int f) {
    const char *p = *cursor + 1;
    int invert = *p == '!' || *p == '^', hit = 0;
    if (invert) ++p;
    do {
        if (!*p) return -1;
        if (!(f & NO_ESCAPE) && *p == '\\' && p[1]) ++p;
        int lo = fold(*p++, f), hi = lo;
        if (*p == '-' && p[1] && p[1] != ']') {
            ++p;
            if (!(f & NO_ESCAPE) && *p == '\\' && p[1]) ++p;
            hi = fold(*p++, f);
        }
        if (fold(c, f) >= lo && fold(c, f) <= hi) hit = 1;
    } while (*p != ']');
    *cursor = p + 1;
    return hit != invert;
}
int fnmatch(const char *pattern, const char *name, int f) {
    const char *p = pattern, *s = name, *star = NULL, *retry = NULL;
    if (!p || !s) return 1;
    while (*s) {
        if (!*p && (f & LEADING_DIR) && *s == '/') return 0;
        int slash = (f & PATH_NAME) && *s == '/';
        int dot = (f & PERIOD) && *s == '.' && (s == name || ((f & PATH_NAME) && s[-1] == '/'));
        if (*p == '*' && !dot) {
            star = ++p;
            retry = s;
            continue;
        }
        int ok = -1;
        if (*p == '?') { ok = !dot && !slash; ++p; }
        else if (*p == '[') ok = dot || slash ? 0 : match_set(&p,*s,f);
        if (ok < 0) {
            if (!(f & NO_ESCAPE) && *p == '\\' && p[1]) ++p;
            ok = (*p && fold(*p,f) == fold(*s,f));
            if (ok) ++p;
        }
        if (ok) {
            if (slash) star = NULL;
            ++s;
        } else if (star && *retry && !((f & PATH_NAME) && *retry == '/')) {
            p = star; s = ++retry;
        } else return 1;
    }
    while (*p == '*') ++p;
    return *p ? 1 : 0;
}
NSURL *CFURLCreateWithFileSystemPath(const void *allocator, NSString *p, long style, unsigned char directory) {
    (void)allocator;
    if (!p || style == 1) return nil; // classic HFS not supported
    if (style == 2) p = [p stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    return [[NSURL fileURLWithPath:p isDirectory:directory != 0] retain];
}
NSURL *CFURLCreateWithString(const void *allocator, NSString *s, NSURL *base) {
    (void)allocator;
    return s ? [[NSURL alloc] initWithString:s relativeToURL:base] : nil;
}
NSString *CFURLGetString(NSURL *url) { return [url absoluteString]; }
NSString *CFURLCopyScheme(NSURL *url) { return [[url scheme] copy]; }
NSString *CFURLCopyFileSystemPath(NSURL *url, long style) {
    NSString *p = [url path];
    if (style == 1) return nil;
    if (style == 2) p = [p stringByReplacingOccurrencesOfString:@"/" withString:@"\\"];
    return [p copy];
}
NSURL *CFURLCopyAbsoluteURL(NSURL *url) { return [[url absoluteURL] retain]; }
long CFStringCompare(NSString *a, NSString *b, unsigned long options) {
    if (a == b) return 0;
    if (!a || !b) return a ? 1 : -1;
    return [a compare:b options:options];
}
void *CFBundleGetFunctionPointerForName(NSBundle *bundle, NSString *name) {
    if (!bundle || !name) return NULL;
    NSString *path = [bundle executablePath];
    if (!path) return NULL;
    void *h = dlopen([path fileSystemRepresentation], 1);
    return h ? dlsym(h, [name UTF8String]) : NULL;
}
unsigned char CFPreferencesAppValueIsForced(NSString *key, NSString *app) {
    (void)key; (void)app;
    // The guest preference store has no managed preference domain.
    return 0;
}
