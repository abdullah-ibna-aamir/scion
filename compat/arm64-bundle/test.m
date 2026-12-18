#import <Foundation/Foundation.h>
extern NSURL *CFURLCreateWithFileSystemPath(const void *,NSString *,long,unsigned char);
extern NSURL *CFURLCreateWithString(const void *,NSString *,NSURL *);
extern NSString *CFURLCopyFileSystemPath(NSURL *,long);
extern NSString *CFURLCopyScheme(NSURL *);
extern long CFStringCompare(NSString *,NSString *,unsigned long);
extern int puts(const char *);
extern NSDictionary *CGSessionCopyCurrentDictionary(void);
extern int SecCodeCopyGuestWithAttributes(void *,id,unsigned,void **);
extern int SecCodeCheckValidity(void *,unsigned,void *);
extern int SecRequirementCreateWithString(id,unsigned,void **);
extern unsigned char CGPreflightScreenCaptureAccess(void);
#define CHECK(x) do { if (!(x)) { puts("FAIL " #x); return __LINE__; } } while(0)

/* The freestanding build omits Darwin's system headers. Keep the public
 * 64-bit dirent layout here so the guest exercises the callback ABI. */
struct Entry {
    uint64_t d_ino, d_seekoff;
    uint16_t d_reclen, d_namlen;
    uint8_t d_type;
    char d_name[1024];
    uint8_t pad[3];
};
_Static_assert(sizeof(struct Entry) == 1048, "Darwin dirent size");
enum { DT_REG=8, FNM_NOESCAPE=1, FNM_PATHNAME=2, FNM_PERIOD=4, FNM_LEADING_DIR=8, FNM_CASEFOLD=16 };
extern int scandir(const char *, struct Entry ***, int (*)(const struct Entry *),
                   int (*)(const struct Entry **, const struct Entry **));
extern int fnmatch(const char *, const char *, int);
extern int getpid(void), mkdir(const char *, int), rmdir(const char *), unlink(const char *);
extern int snprintf(char *, size_t, const char *, ...), strcmp(const char *, const char *);
extern size_t strlen(const char *);
extern void *fopen(const char *, const char *);
extern int fclose(void *);
extern int *__error(void);
extern void free(void *);

static int match_test(void) {
    CHECK(fnmatch("*.pak", "en-US.PAK", 0) == 1);
    CHECK(fnmatch("*.pak", "en-US.PAK", FNM_CASEFOLD) == 0);
    CHECK(fnmatch("p?-[A-Z][A-Z].pak", "pt-BR.pak", 0) == 0);
    CHECK(fnmatch("[!a-d]*.pak", "de.pak", 0) == 1);
    CHECK(fnmatch("[!a-d]*.pak", "fr.pak", 0) == 0);
    CHECK(fnmatch("en-*GB*.pak", "en-x-GB-GB.pak", 0) == 0);
    CHECK(fnmatch("*.pak", "locales/fr.pak", FNM_PATHNAME) == 1);
    CHECK(fnmatch("locales/*.pak", "locales/fr.pak", FNM_PATHNAME) == 0);
    CHECK(fnmatch("locales/*", "locales/.cache", FNM_PATHNAME | FNM_PERIOD) == 1);
    CHECK(fnmatch("locales", "locales/fr.pak", FNM_LEADING_DIR) == 0);
    CHECK(fnmatch("locales", "locales-old/fr.pak", FNM_LEADING_DIR) == 1);
    CHECK(fnmatch("file\\?.pak", "file?.pak", 0) == 0);
    CHECK(fnmatch("file\\?.pak", "file?.pak", FNM_NOESCAPE) == 1);
    CHECK(fnmatch("file\\?.pak", "file\\1.pak", FNM_NOESCAPE) == 0);
    CHECK(fnmatch("***", "", 0) == 0);
    puts("PASS fnmatch");
    return 0;
}

static int filtered, compared;
static int locale_filter(const struct Entry *e) {
    ++filtered;
    return e->d_type == DT_REG && !fnmatch("*.pak", e->d_name, FNM_CASEFOLD | FNM_PERIOD);
}
static int no_match(const struct Entry *e) { return !fnmatch("*.zip", e->d_name, 0); }
static int descending(const struct Entry **a, const struct Entry **b) {
    ++compared;
    return strcmp((*b)->d_name, (*a)->d_name);
}
static void free_entries(struct Entry **entries, int count) {
    for (int i = 0; i < count; ++i) free(entries[i]);
    free(entries);
}

/* More than 16 matching files exercises growth of the result array. The
 * last two files and the directory named archive.pak must be filtered out. */
static const char *const files[] = {
    "ar.pak", "bg.pak", "ca.pak", "cs.pak", "da.pak", "de.pak", "en-GB.pak",
    "en-US.PAK", "es-419.pak", "es.pak", "fi.pak", "fr.pak", "it.pak", "ja.pak",
    "ko.pak", "pt-BR.pak", "ru.pak", "zh-CN.pak", "zh-TW.pak",
    ".hidden.pak", "icudtl.dat"
};
enum { file_count = sizeof(files)/sizeof(files[0]), locale_count = file_count - 2 };

static int scan_test(void) {
    char dir[64], path[128], archive[128];
    int made = 0, count = 0, result = 0;
    struct Entry **entries = NULL;
    snprintf(dir, sizeof dir, "Bundle Locales %d", getpid());
    snprintf(archive, sizeof archive, "%s/archive.pak", dir);
    CHECK(mkdir(dir, 0700) == 0);
    if (mkdir(archive, 0700)) { rmdir(dir); return __LINE__; }
#define VERIFY(x) do { if (!(x)) { puts("FAIL " #x); result = __LINE__; goto cleanup; } } while(0)
    while (made < file_count) {
        snprintf(path, sizeof path, "%s/%s", dir, files[made]);
        void *f = fopen(path, "wb");
        VERIFY(f);
        ++made;
        VERIFY(!fclose(f));
    }
    count = scandir(dir, &entries, locale_filter, descending);
    VERIFY(count == locale_count && entries && filtered >= file_count + 1 && compared > 0);
    for (int i = 0; i < count; ++i) {
        VERIFY(entries[i] && entries[i]->d_namlen == strlen(entries[i]->d_name));
        VERIFY(!strcmp(entries[i]->d_name, files[locale_count - i - 1]));
    }
    free_entries(entries, count);
    entries = NULL;
    count = scandir(dir, &entries, no_match, NULL);
    VERIFY(count == 0 && !entries);
    count = scandir(dir, &entries, NULL, NULL);
    VERIFY(count >= file_count + 1 && entries);
cleanup:
    free_entries(entries, count);
    while (made) {
        snprintf(path, sizeof path, "%s/%s", dir, files[--made]);
        if (unlink(path)) result = __LINE__;
    }
    if (rmdir(archive)) result = __LINE__;
    if (rmdir(dir)) result = __LINE__;
    if (result) return result;
#undef VERIFY
    entries = NULL;
    *__error() = 0;
    CHECK(scandir(dir, &entries, NULL, NULL) == -1 && !entries && *__error());
    puts("PASS scandir");
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSDictionary *session = CGSessionCopyCurrentDictionary();
        if (session) {
            CHECK(session[@"CGSSessionScreenIsLocked"] && session[@"kCGSSessionOnConsoleKey"]);
            [session release];
        }
        void *code=(void *)1, *requirement=(void *)1;
        CHECK(SecCodeCopyGuestWithAttributes(NULL,nil,0,&code) && !code);
        CHECK(SecRequirementCreateWithString(@"example",0,&requirement) && !requirement);
        CHECK(SecCodeCheckValidity(NULL,0,NULL) && !CGPreflightScreenCaptureAccess());
        CHECK(match_test() == 0);
        CHECK(scan_test() == 0);
        NSString *path = @"/tmp/App Test.app/Contents/Resources/icudtl.dat";
        NSURL *u = CFURLCreateWithFileSystemPath(NULL,path,0,0);
        CHECK(u);
        NSString *p = CFURLCopyFileSystemPath(u,0);
        CHECK([p isEqualToString:path]);
        CHECK(CFStringCompare(p,path,0) == 0);
        CHECK(CFStringCompare(@"b",@"a",0) > 0);
        [p release];
        [u release];
        NSURL *v = CFURLCreateWithString(NULL,@"https://example.org/index",nil);
        p = CFURLCopyScheme(v);
        CHECK([p isEqualToString:@"https"]);
        [p release];
        [v release];
        CHECK(!CFURLCreateWithFileSystemPath(NULL,nil,0,0));
    }
    puts("PASS bundle");
    return 0;
}
