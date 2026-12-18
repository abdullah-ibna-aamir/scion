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
