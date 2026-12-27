/* extra.m — scion Foundation: NSScanner, NSMutableCharacterSet, NSUUID, NSFileHandle, NSBundle. MRC. */
#import "internal.h"
#include "attributedsplice.h"
#include "attributeenum.h"
#include "attributerange.h"
long lseek(int, long, int); int fsync(int);
int getentropy(void *, size_t);
char ***_NSGetArgv(void);

NSString *const NSLocalizedFailureReasonErrorKey = @"NSLocalizedFailureReason";
NSString *const NSLocalizedRecoverySuggestionErrorKey = @"NSLocalizedRecoverySuggestion";
NSString *const NSUnderlyingErrorKey = @"NSUnderlyingError";

/* Explicit Unicode sets are sparse per-plane bitmaps; the legacy predefined
 * character classifiers live in NSString.m. Allow true immutable snapshots. */
#include "charsetbitmap.h"
@interface NSCharacterSet (MWPlaneAccess)
- (const MWCPSet *)_mwPlaneBits;
@end
@interface _MWBitmapCharSet : NSCharacterSet { @public MWCPSet bits; }
@end
@implementation _MWBitmapCharSet
- (void)dealloc { mw_cp_free(&bits); [super dealloc]; }
- (const MWCPSet *)_mwPlaneBits { return &bits; }
- (BOOL)characterIsMember:(unichar)c { return mw_cp_has(&bits,c); }
- (BOOL)longCharacterIsMember:(uint32_t)c { return mw_cp_has(&bits,c); }
- (BOOL)hasMemberInPlane:(uint8_t)p { return mw_cp_plane(&bits,p); }
- (NSData *)bitmapRepresentation { return mw_cp_data(&bits); }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSCharacterSet *)invertedSet {
    _MWBitmapCharSet *r=[[[_MWBitmapCharSet alloc] init] autorelease];
    mw_cp_copy(&r->bits,&bits);r->bits.inverted=!r->bits.inverted;return r;
}
@end
@implementation NSMutableCharacterSet { MWCPSet _bits; }
- (void)dealloc { mw_cp_free(&_bits); [super dealloc]; }
- (const MWCPSet *)_mwPlaneBits { return &_bits; }
- (BOOL)characterIsMember:(unichar)c { return mw_cp_has(&_bits,c); }
- (BOOL)longCharacterIsMember:(uint32_t)c { return mw_cp_has(&_bits,c); }
- (BOOL)hasMemberInPlane:(uint8_t)p { return mw_cp_plane(&_bits,p); }
- (NSData *)bitmapRepresentation { return mw_cp_data(&_bits); }
- (void)_mwCombine:(NSCharacterSet *)other intersection:(BOOL)intersection {
    const MWCPSet *fast=[other respondsToSelector:@selector(_mwPlaneBits)] ? [other _mwPlaneBits] : NULL;
    if(fast){mw_cp_combine(&_bits,fast,intersection);return;}
    MWCPSet tmp={0}; mw_cp_import(&tmp,[other bitmapRepresentation]);
    mw_cp_combine(&_bits,&tmp,intersection); mw_cp_free(&tmp);
}
- (void)formUnionWithCharacterSet:(NSCharacterSet *)o { [self _mwCombine:o intersection:NO]; }
- (void)formIntersectionWithCharacterSet:(NSCharacterSet *)o { [self _mwCombine:o intersection:YES]; }
- (void)addCharactersInRange:(NSRange)r { mw_cp_range(&_bits,r.location,r.length,1); }
- (void)removeCharactersInRange:(NSRange)r { mw_cp_range(&_bits,r.location,r.length,0); }
- (void)_mwChangeString:(NSString *)str add:(BOOL)add {
    NSUInteger n=[str length];
    for(NSUInteger i=0;i<n;i++)mw_cp_range(&_bits,mw_cp_string_scalar(str,&i,n),1,add);
}
- (void)addCharactersInString:(NSString *)s { [self _mwChangeString:s add:YES]; }
- (void)removeCharactersInString:(NSString *)s { [self _mwChangeString:s add:NO]; }
+ (instancetype)characterSetWithCharactersInString:(NSString *)str {
    NSMutableCharacterSet *s=[[[self alloc] init] autorelease];[s addCharactersInString:str];return s;
}
+ (instancetype)characterSetWithRange:(NSRange)r {
    NSMutableCharacterSet *s=[[[self alloc] init] autorelease];[s addCharactersInRange:r];return s;
}
+ (instancetype)characterSetWithBitmapRepresentation:(NSData *)d {
    NSMutableCharacterSet *s=[[[self alloc] init] autorelease];mw_cp_import(&s->_bits,d);return s;
}
- (void)invert { _bits.inverted=!_bits.inverted; }
- (NSCharacterSet *)invertedSet {
    _MWBitmapCharSet *r=[[self copy] autorelease];r->bits.inverted=!r->bits.inverted;return r;
}
- (id)copyWithZone:(NSZone *)z {
    _MWBitmapCharSet *s=[[_MWBitmapCharSet alloc] init];mw_cp_copy(&s->bits,&_bits);return s;
}
- (id)mutableCopyWithZone:(NSZone *)z {
    NSMutableCharacterSet *s=[[NSMutableCharacterSet alloc] init];mw_cp_copy(&s->_bits,&_bits);return s;
}
@end
@implementation NSCharacterSet (MutableCopy)
- (id)mutableCopyWithZone:(NSZone *)z { NSMutableCharacterSet *s = [[NSMutableCharacterSet alloc] init]; [s formUnionWithCharacterSet:self]; return s; }
- (id)mutableCopy { return [self mutableCopyWithZone:0]; }
@end

/* ================================================================ NSScanner */
@implementation NSScanner { NSString *_s; unichar *_u; NSUInteger _n, _pos; NSCharacterSet *_skip; BOOL _case; }
+ (instancetype)scannerWithString:(NSString *)s { return [[[self alloc] initWithString:s] autorelease]; }
- (instancetype)initWithString:(NSString *)s {
    _s = [s copy]; _u = mw_chars(_s, &_n);
    _skip = [[NSCharacterSet whitespaceAndNewlineCharacterSet] retain];
    return self;
}
- (void)dealloc { [_s release]; free(_u); [_skip release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { NSScanner *c = [[NSScanner alloc] initWithString:_s]; c->_pos = _pos; [c setCharactersToBeSkipped:_skip]; c->_case = _case; return c; }
- (NSString *)string { return _s; }
- (NSUInteger)scanLocation { return _pos; }
- (void)setScanLocation:(NSUInteger)p { if (p > _n) mw_raise("NSRangeException", "-[NSScanner setScanLocation:] index beyond bounds"); _pos = p; }
- (NSCharacterSet *)charactersToBeSkipped { return _skip; }
- (void)setCharactersToBeSkipped:(NSCharacterSet *)c { [_skip release]; _skip = [c copy]; }
- (BOOL)caseSensitive { return _case; }
- (void)setCaseSensitive:(BOOL)c { _case = c; }
static NSUInteger skipped(NSScanner *s) { NSUInteger p = s->_pos; if (s->_skip) while (p < s->_n && [s->_skip characterIsMember:s->_u[p]]) p++; return p; }
- (BOOL)isAtEnd { return skipped(self) >= _n; }
static BOOL eqc(unichar a, unichar b, BOOL cs) { return a == b || (!cs && a < 128 && b < 128 && tolower(a) == tolower(b)); }
static BOOL match_at(NSScanner *s, NSUInteger p, const unichar *w, NSUInteger m) {
    if (p + m > s->_n) return NO;
    for (NSUInteger i = 0; i < m; i++) if (!eqc(s->_u[p + i], w[i], s->_case)) return NO;
    return YES;
}
static NSString *sub(NSScanner *s, NSUInteger a, NSUInteger b) { return [NSString stringWithCharacters:s->_u + a length:b - a]; }
- (BOOL)scanString:(NSString *)w intoString:(NSString **)out {
    NSUInteger p = skipped(self), m; unichar *wu = mw_chars(w, &m);
    BOOL ok = m && match_at(self, p, wu, m);
    free(wu);
    if (!ok) return NO;
    if (out) *out = sub(self, p, p + m);
    _pos = p + m; return YES;
}
- (BOOL)scanUpToString:(NSString *)w intoString:(NSString **)out {
    NSUInteger p = skipped(self), q = p, m; unichar *wu = mw_chars(w, &m);
    while (q < _n && !(m && match_at(self, q, wu, m))) q++;
    free(wu);
    if (q == p) return NO;
    if (out) *out = sub(self, p, q);
    _pos = q; return YES;
}
- (BOOL)scanCharactersFromSet:(NSCharacterSet *)set intoString:(NSString **)out {
    NSUInteger p = skipped(self), q = p;
    while (q < _n && [set characterIsMember:_u[q]]) q++;
    if (q == p) return NO;
    if (out) *out = sub(self, p, q);
    _pos = q; return YES;
}
- (BOOL)scanUpToCharactersFromSet:(NSCharacterSet *)set intoString:(NSString **)out {
    NSUInteger p = skipped(self), q = p;
    while (q < _n && ![set characterIsMember:_u[q]]) q++;
    if (q == p) return NO;
    if (out) *out = sub(self, p, q);
    _pos = q; return YES;
}
static BOOL scan_signed(NSScanner *s, long long *v) {
    NSUInteger p = skipped(s); BOOL neg = NO;
    if (p < s->_n && (s->_u[p] == '-' || s->_u[p] == '+')) neg = s->_u[p++] == '-';
    NSUInteger d = p; unsigned long long x = 0; BOOL over = NO;
    while (p < s->_n && s->_u[p] >= '0' && s->_u[p] <= '9') { unsigned long long nx = x * 10 + (s->_u[p] - '0'); if (nx < x) over = YES; x = nx; p++; }
    if (p == d) return NO;
    if (over || x > 0x7FFFFFFFFFFFFFFFull) x = neg ? 0x8000000000000000ull : 0x7FFFFFFFFFFFFFFFull, neg = NO;
    if (v) *v = neg ? -(long long)x : (long long)x;
    s->_pos = p; return YES;
}
- (BOOL)scanLongLong:(long long *)v { return scan_signed(self, v); }
- (BOOL)scanInteger:(NSInteger *)v { long long x; if (!scan_signed(self, &x)) return NO; if (v) *v = (NSInteger)x; return YES; }
- (BOOL)scanInt:(int *)v {
    long long x; if (!scan_signed(self, &x)) return NO;
    if (v) *v = x > 2147483647LL ? 2147483647 : x < -2147483648LL ? (int)-2147483648LL : (int)x;
    return YES;
}
- (BOOL)scanUnsignedLongLong:(unsigned long long *)v { long long x; if (!scan_signed(self, &x)) return NO; if (v) *v = (unsigned long long)x; return YES; }
- (BOOL)scanHexLongLong:(unsigned long long *)v {
    NSUInteger p = skipped(self);
    if (p + 1 < _n && _u[p] == '0' && (_u[p + 1] == 'x' || _u[p + 1] == 'X')) p += 2;
    NSUInteger d = p; unsigned long long x = 0;
    for (; p < _n; p++) {
        unichar c = _u[p]; int k = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
        if (k < 0) break;
        x = x << 4 | (unsigned)k;
    }
    if (p == d) return NO;
    if (v) *v = x;
    _pos = p; return YES;
}
- (BOOL)scanHexInt:(unsigned *)v { unsigned long long x; if (![self scanHexLongLong:&x]) return NO; if (v) *v = x > 0xFFFFFFFFull ? 0xFFFFFFFFu : (unsigned)x; return YES; }
- (BOOL)scanDouble:(double *)v {
    NSUInteger p = skipped(self), q = p;
    while (q < _n && q - p < 255 && _u[q] < 128 && strchr("+-.0123456789eE", (int)_u[q])) q++;
    char b[256]; for (NSUInteger i = p; i < q; i++) b[i - p] = (char)_u[i]; b[q - p] = 0;
    char *end; double d = strtod(b, &end);
    if (end == b) return NO;
    if (v) *v = d;
    _pos = p + (NSUInteger)(end - b); return YES;
}
- (BOOL)scanFloat:(float *)v { double d; if (![self scanDouble:&d]) return NO; if (v) *v = (float)d; return YES; }
@end

/* ================================================================ NSUUID */
@implementation NSUUID { unsigned char _b[16]; }
+ (instancetype)UUID { return [[[self alloc] init] autorelease]; }
- (instancetype)init { getentropy(_b, 16); _b[6] = (_b[6] & 0x0F) | 0x40; _b[8] = (_b[8] & 0x3F) | 0x80; return self; }
- (instancetype)initWithUUIDBytes:(const unsigned char *)b { memcpy(_b, b, 16); return self; }
- (instancetype)initWithUUIDString:(NSString *)s {
    const char *c = [s UTF8String]; int k = 0;
    for (; *c && k < 32; c++) {
        if (*c == '-') continue;
        int v = *c >= '0' && *c <= '9' ? *c - '0' : (*c | 32) >= 'a' && (*c | 32) <= 'f' ? (*c | 32) - 'a' + 10 : -1;
        if (v < 0) { [self release]; return nil; }
        _b[k / 2] = (unsigned char)(k & 1 ? _b[k / 2] | v : v << 4); k++;
    }
    if (k != 32 || *c || [s length] != 36) { [self release]; return nil; }
    return self;
}
- (void)getUUIDBytes:(unsigned char *)b { memcpy(b, _b, 16); }
- (NSString *)UUIDString {
    return [NSString stringWithFormat:@"%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
            _b[0], _b[1], _b[2], _b[3], _b[4], _b[5], _b[6], _b[7], _b[8], _b[9], _b[10], _b[11], _b[12], _b[13], _b[14], _b[15]];
}
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSUUID class]] && !memcmp(_b, ((NSUUID *)o)->_b, 16)); }
- (NSUInteger)hash { NSUInteger h; memcpy(&h, _b, sizeof h); return h; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSString *)description { return [NSString stringWithFormat:@"<__NSConcreteUUID %p> %@", self, [self UUIDString]]; }
@end

/* ================================================================ NSFileHandle (blocking; a readability handler is
 * called from a thread that reads ahead; ponytail: no notifications) */
NSString *const NSFileHandleDataAvailableNotification = @"NSFileHandleDataAvailableNotification";
NSString *const NSFileHandleReadCompletionNotification = @"NSFileHandleReadCompletionNotification";
NSString *const NSFileHandleReadToEndOfFileCompletionNotification = @"NSFileHandleReadToEndOfFileCompletionNotification";
NSString *const NSFileHandleNotificationDataItem = @"NSFileHandleNotificationDataItem";
@implementation NSFileHandle { int _fd; BOOL _close, _eof, _watching; NSMutableData *_pending; id _rh; }
static NSFileHandle *std_handle(int fd) { static NSFileHandle *h[3]; if (!h[fd]) h[fd] = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:NO]; return h[fd]; }
+ (NSFileHandle *)fileHandleWithStandardInput { return std_handle(0); }
+ (NSFileHandle *)fileHandleWithStandardOutput { return std_handle(1); }
+ (NSFileHandle *)fileHandleWithStandardError { return std_handle(2); }
+ (instancetype)fileHandleForReadingAtPath:(NSString *)p { int fd = open([p fileSystemRepresentation], 0); return fd < 0 ? nil : [[[self alloc] initWithFileDescriptor:fd closeOnDealloc:YES] autorelease]; }
+ (instancetype)fileHandleForUpdatingAtPath:(NSString *)p { int fd = open([p fileSystemRepresentation], 2); return fd < 0 ? nil : [[[self alloc] initWithFileDescriptor:fd closeOnDealloc:YES] autorelease]; }
+ (instancetype)fileHandleForWritingAtPath:(NSString *)p { int fd = open([p fileSystemRepresentation], 1); return fd < 0 ? nil : [[[self alloc] initWithFileDescriptor:fd closeOnDealloc:YES] autorelease]; }
- (instancetype)initWithFileDescriptor:(int)fd closeOnDealloc:(BOOL)c { _fd = fd; _close = c; return self; }
- (instancetype)initWithFileDescriptor:(int)fd { return [self initWithFileDescriptor:fd closeOnDealloc:NO]; }
- (void)dealloc { if (_close && _fd >= 0) close(_fd); [_pending release]; [_rh release]; [super dealloc]; }
- (int)fileDescriptor { return _fd; }
/* the handler runs on a thread of its own each time data (or the end) arrives; -availableData hands that data out */
- (void)setReadabilityHandler:(void (^)(NSFileHandle *))h {
    BOOL start = NO;
    @synchronized(self) {
        id old = _rh; _rh = [h copy]; [old release];
        if (h && !_watching && _fd >= 0) start = _watching = YES;
    }
    if (start) [NSThread detachNewThreadSelector:@selector(_watch) toTarget:self withObject:nil];
}
- (void (^)(NSFileHandle *))readabilityHandler { @synchronized(self) { return [[_rh retain] autorelease]; } }
- (void)setWriteabilityHandler:(void (^)(NSFileHandle *))h {}   /* ponytail: writes do not wait here */
- (void (^)(NSFileHandle *))writeabilityHandler { return nil; }
- (void)_watch {
    char *buf = malloc(65536);
    for (BOOL more = YES; more;) {
        long r = read(_fd, buf, 65536);
        void (^h)(NSFileHandle *);
        @synchronized(self) {
            if (r > 0) { if (!_pending) _pending = [[NSMutableData alloc] init]; [_pending appendBytes:buf length:(NSUInteger)r]; }
            else _eof = YES;
            h = [_rh copy];
            more = r > 0 && h;
            if (!more) _watching = NO;
        }
        if (h) { void *pool = objc_autoreleasePoolPush(); h(self); objc_autoreleasePoolPop(pool); [h release]; }
    }
    free(buf);
}
/* the notifying reads: a thread of their own reads, the notification is posted on the main thread. With a
   readability handler watching, that handler already gets the data: waiting for it adds nothing */
typedef struct dqueue *mw_dq; extern struct dqueue _dispatch_main_q;
void dispatch_async(mw_dq, void (^)(void)); mw_dq dispatch_get_global_queue(long, unsigned long);
- (void)_mwBackground:(int)kind modes:(NSArray *)m {   /* 0: data available, 1: read, 2: read to the end */
    @synchronized(self) { if (kind == 0 && _watching) return; }
    [self retain];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSData *d = nil;
        if (kind == 2) d = [[self readDataToEndOfFile] retain];
        else {
            BOOL have; @synchronized(self) { have = [_pending length] || _eof; }
            if (!have) {   /* waits for data, kept for -availableData */
                char buf[65536]; long r = read(_fd, buf, sizeof buf);
                @synchronized(self) {
                    if (r > 0) { if (!_pending) _pending = [[NSMutableData alloc] init]; [_pending appendBytes:buf length:(NSUInteger)r]; }
                    else _eof = YES;
                }
            }
            if (kind == 1) d = [[self availableData] retain];
        }
        NSString *name = kind == 2 ? NSFileHandleReadToEndOfFileCompletionNotification : kind == 1 ? NSFileHandleReadCompletionNotification : NSFileHandleDataAvailableNotification;
        dispatch_async(&_dispatch_main_q, ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:name object:self userInfo:d ? @{NSFileHandleNotificationDataItem: d} : nil];
            [d release]; [self release];
        });
    });
}
- (void)waitForDataInBackgroundAndNotify { [self _mwBackground:0 modes:nil]; }
- (void)waitForDataInBackgroundAndNotifyForModes:(NSArray *)m { [self _mwBackground:0 modes:m]; }
- (void)readInBackgroundAndNotify { [self _mwBackground:1 modes:nil]; }
- (void)readInBackgroundAndNotifyForModes:(NSArray *)m { [self _mwBackground:1 modes:m]; }
- (void)readToEndOfFileInBackgroundAndNotify { [self _mwBackground:2 modes:nil]; }
- (void)readToEndOfFileInBackgroundAndNotifyForModes:(NSArray *)m { [self _mwBackground:2 modes:m]; }
- (void)writeData:(NSData *)d {
    const char *b = [d bytes]; NSUInteger n = [d length];
    while (n) { long w = write(_fd, b, n); if (w <= 0) mw_raise("NSFileHandleOperationException", "writeData: failed"); b += w; n -= (NSUInteger)w; }
}
- (NSData *)readDataOfLength:(NSUInteger)n {
    NSMutableData *d = [NSMutableData dataWithLength:n]; NSUInteger got = 0;
    while (got < n) { long r = read(_fd, (char *)[d mutableBytes] + got, n - got); if (r <= 0) break; got += (NSUInteger)r; }
    [d setLength:got]; return d;
}
- (NSData *)readDataToEndOfFile { NSMutableData *d = [NSMutableData data]; NSData *c; while ([(c = [self readDataOfLength:65536]) length]) [d appendData:c]; return d; }
- (NSData *)availableData {
    @synchronized(self) {
        if ([_pending length] || _eof) { NSData *d = _pending ? [_pending autorelease] : [NSData data]; _pending = nil; return d; }
    }
    NSMutableData *d = [NSMutableData dataWithLength:65536]; long r = read(_fd, [d mutableBytes], 65536); [d setLength:r > 0 ? (NSUInteger)r : 0]; return d; }
- (unsigned long long)seekToEndOfFile { return (unsigned long long)lseek(_fd, 0, 2); }
- (void)seekToFileOffset:(unsigned long long)o { lseek(_fd, (long)o, 0); }
- (unsigned long long)offsetInFile { return (unsigned long long)lseek(_fd, 0, 1); }
- (void)synchronizeFile { fsync(_fd); }
- (void)closeFile { if (_fd >= 0) close(_fd); _fd = -1; }
- (void)truncateFileAtOffset:(unsigned long long)o { ftruncate(_fd, (long)o); lseek(_fd, (long)o, 0); }
/* the throwing forms (macOS 10.15; Swift's close(), readToEnd(), write(contentsOf:)...): errors from errno */
int ftruncate(int, long);
static BOOL fh_ok(BOOL ok, NSError **e) { if (!ok && e) *e = mw_posix_error(errno, nil); return ok; }
- (BOOL)closeAndReturnError:(NSError **)e { BOOL ok = _fd < 0 || close(_fd) == 0; _fd = -1; return fh_ok(ok, e); }
- (NSData *)readDataToEndOfFileAndReturnError:(NSError **)e { errno = 0; NSData *d = [self readDataToEndOfFile]; return fh_ok(errno == 0 || [d length], e) ? d : nil; }
- (NSData *)readDataUpToLength:(NSUInteger)n error:(NSError **)e { errno = 0; NSData *d = [self readDataOfLength:n]; return fh_ok(errno == 0 || [d length], e) ? d : nil; }
- (BOOL)writeData:(NSData *)d error:(NSError **)e {
    const char *b = [d bytes]; NSUInteger n = [d length];
    while (n) { long w = write(_fd, b, n); if (w <= 0) return fh_ok(NO, e); b += w; n -= (NSUInteger)w; }
    return YES;
}
- (BOOL)getOffset:(unsigned long long *)o error:(NSError **)e { long r = lseek(_fd, 0, 1); if (r >= 0 && o) *o = (unsigned long long)r; return fh_ok(r >= 0, e); }
- (BOOL)seekToEndReturningOffset:(unsigned long long *)o error:(NSError **)e { long r = lseek(_fd, 0, 2); if (r >= 0 && o) *o = (unsigned long long)r; return fh_ok(r >= 0, e); }
- (BOOL)seekToOffset:(unsigned long long)o error:(NSError **)e { return fh_ok(lseek(_fd, (long)o, 0) >= 0, e); }
- (BOOL)truncateAtOffset:(unsigned long long)o error:(NSError **)e { return fh_ok(ftruncate(_fd, (long)o) == 0 && lseek(_fd, (long)o, 0) >= 0, e); }
- (BOOL)synchronizeAndReturnError:(NSError **)e { return fh_ok(fsync(_fd) == 0, e); }
@end


/* ================================================================ small API gaps found with class-dump */
char *realpath(const char *, char *);
@implementation NSObject (KeyPath)
- (id)valueForKeyPath:(NSString *)p {
    id v = self;
    for (NSString *k in [p componentsSeparatedByString:@"."]) {
        if ([v isKindOfClass:[NSArray class]]) {
            if ([k isEqualToString:@"@count"]) { v = [NSNumber numberWithUnsignedInteger:[v count]]; continue; }
            NSMutableArray *r = [NSMutableArray array];
            for (id o in v) { id x = [o valueForKey:k]; [r addObject:x ? x : [NSNull null]]; }
            v = r;
        } else v = [v valueForKey:k];
    }
    return v;
}
@end
@implementation NSError (Reason)
- (NSString *)localizedFailureReason { return [[self userInfo] objectForKey:NSLocalizedFailureReasonErrorKey]; }
- (NSString *)localizedRecoverySuggestion { return [[self userInfo] objectForKey:NSLocalizedRecoverySuggestionErrorKey]; }
@end
int access(const char *, int);
@implementation NSFileManager (Access)
- (BOOL)isWritableFileAtPath:(NSString *)p { return access([p fileSystemRepresentation], 2) == 0; }
- (BOOL)isExecutableFileAtPath:(NSString *)p { return access([p fileSystemRepresentation], 1) == 0; }
@end
@implementation NSString (Paths2)
- (NSString *)stringByResolvingSymlinksInPath {
    char b[1024]; NSString *e = [self stringByExpandingTildeInPath];
    return realpath([e fileSystemRepresentation], b) ? [NSString stringWithUTF8String:b] : [e stringByStandardizingPath];
}
- (NSString *)decomposedStringWithCanonicalMapping { return [[self copy] autorelease]; }   /* ponytail: no Unicode normalization tables yet */
- (NSString *)precomposedStringWithCanonicalMapping { return [[self copy] autorelease]; }
@end
@implementation NSData (Mapped)
+ (instancetype)dataWithContentsOfMappedFile:(NSString *)p { return [self dataWithContentsOfFile:p]; }
@end

NSData *_scion_url_data(NSURL *, NSError **); NSString *_scion_url_string(NSURL *, NSStringEncoding, NSError **);
@implementation NSData (URL)
+ (instancetype)dataWithContentsOfURL:(NSURL *)u { return [u isFileURL] ? [self dataWithContentsOfFile:[u path]] : _scion_url_data(u, NULL); }
@end
@implementation NSString (URL)
+ (instancetype)stringWithContentsOfURL:(NSURL *)u encoding:(NSStringEncoding)e error:(NSError **)err { return [u isFileURL] ? [self stringWithContentsOfFile:[u path] encoding:e error:err] : _scion_url_string(u, e, err); }
@end

/* ================================================================ NSGeometry */
double floor(double); double ceil(double); double fmin(double, double); double fmax(double, double); double strtod(const char *, char **);
const NSPoint NSZeroPoint = {0, 0}; const NSSize NSZeroSize = {0, 0}; const NSRect NSZeroRect = {{0, 0}, {0, 0}};
const NSEdgeInsets NSEdgeInsetsZero = {0, 0, 0, 0};
BOOL NSEqualPoints(NSPoint a, NSPoint b) { return a.x == b.x && a.y == b.y; }
BOOL NSEqualSizes(NSSize a, NSSize b) { return a.width == b.width && a.height == b.height; }
BOOL NSEqualRects(NSRect a, NSRect b) { return NSEqualPoints(a.origin, b.origin) && NSEqualSizes(a.size, b.size); }
BOOL NSEdgeInsetsEqual(NSEdgeInsets a, NSEdgeInsets b) { return a.top == b.top && a.left == b.left && a.bottom == b.bottom && a.right == b.right; }
BOOL NSIsEmptyRect(NSRect r) { return !(r.size.width > 0 && r.size.height > 0); }
BOOL NSPointInRect(NSPoint p, NSRect r) { return p.x >= NSMinX(r) && p.y >= NSMinY(r) && p.x < NSMaxX(r) && p.y < NSMaxY(r); }
BOOL NSMouseInRect(NSPoint p, NSRect r, BOOL flipped) {
    return p.x >= NSMinX(r) && p.x < NSMaxX(r) && (flipped ? p.y >= NSMinY(r) && p.y < NSMaxY(r) : p.y > NSMinY(r) && p.y <= NSMaxY(r));
}
BOOL NSContainsRect(NSRect a, NSRect b) {
    return !NSIsEmptyRect(b) && NSMinX(a) <= NSMinX(b) && NSMinY(a) <= NSMinY(b) && NSMaxX(a) >= NSMaxX(b) && NSMaxY(a) >= NSMaxY(b);
}
NSRect NSIntersectionRect(NSRect a, NSRect b) {
    CGFloat x0 = fmax(NSMinX(a), NSMinX(b)), y0 = fmax(NSMinY(a), NSMinY(b)), x1 = fmin(NSMaxX(a), NSMaxX(b)), y1 = fmin(NSMaxY(a), NSMaxY(b));
    return x1 > x0 && y1 > y0 ? NSMakeRect(x0, y0, x1 - x0, y1 - y0) : NSZeroRect;
}
BOOL NSIntersectsRect(NSRect a, NSRect b) { return !NSIsEmptyRect(NSIntersectionRect(a, b)); }
NSRect NSUnionRect(NSRect a, NSRect b) {
    if (NSIsEmptyRect(a)) return b;
    if (NSIsEmptyRect(b)) return a;
    CGFloat x0 = fmin(NSMinX(a), NSMinX(b)), y0 = fmin(NSMinY(a), NSMinY(b));
    return NSMakeRect(x0, y0, fmax(NSMaxX(a), NSMaxX(b)) - x0, fmax(NSMaxY(a), NSMaxY(b)) - y0);
}
NSRect NSInsetRect(NSRect r, CGFloat dx, CGFloat dy) { return NSMakeRect(r.origin.x + dx, r.origin.y + dy, r.size.width - 2 * dx, r.size.height - 2 * dy); }
NSRect NSOffsetRect(NSRect r, CGFloat dx, CGFloat dy) { r.origin.x += dx; r.origin.y += dy; return r; }
NSRect NSIntegralRect(NSRect r) {
    if (NSIsEmptyRect(r)) return NSZeroRect;
    CGFloat x0 = floor(NSMinX(r)), y0 = floor(NSMinY(r));
    return NSMakeRect(x0, y0, ceil(NSMaxX(r)) - x0, ceil(NSMaxY(r)) - y0);
}
void NSDivideRect(NSRect r, NSRect *slice, NSRect *rem, CGFloat amount, NSRectEdge edge) {
    NSRect s = r, m = r;
    if (edge == NSMinXEdge || edge == NSMaxXEdge) {
        amount = fmin(amount, r.size.width); s.size.width = amount; m.size.width -= amount;
        if (edge == NSMinXEdge) m.origin.x += amount; else s.origin.x = NSMaxX(r) - amount;
    } else {
        amount = fmin(amount, r.size.height); s.size.height = amount; m.size.height -= amount;
        if (edge == NSMinYEdge) m.origin.y += amount; else s.origin.y = NSMaxY(r) - amount;
    }
    if (slice) *slice = s;
    if (rem) *rem = m;
}
NSString *NSStringFromPoint(NSPoint p) { return [NSString stringWithFormat:@"{%g, %g}", p.x, p.y]; }
NSString *NSStringFromSize(NSSize s) { return [NSString stringWithFormat:@"{%g, %g}", s.width, s.height]; }
NSString *NSStringFromRect(NSRect r) { return [NSString stringWithFormat:@"{{%g, %g}, {%g, %g}}", r.origin.x, r.origin.y, r.size.width, r.size.height]; }
static int geo_nums(NSString *s, double *v, int n) {
    const char *p = [s UTF8String]; int k = 0;
    while (p && *p && k < n) { char *e; double d = strtod(p, &e); if (e != p) { v[k++] = d; p = e; } else p++; }
    return k;
}
NSPoint NSPointFromString(NSString *s) { double v[2] = {0}; geo_nums(s, v, 2); return NSMakePoint(v[0], v[1]); }
NSSize NSSizeFromString(NSString *s) { double v[2] = {0}; geo_nums(s, v, 2); return NSMakeSize(v[0], v[1]); }
NSRect NSRectFromString(NSString *s) { double v[4] = {0}; geo_nums(s, v, 4); return NSMakeRect(v[0], v[1], v[2], v[3]); }

/* ================================================================ NSAttributedString: the characters, and runs of attributes
 * (each a length and an immutable dictionary; neighbours with equal attributes are merged, so a run is the longest range) */
typedef struct { NSUInteger len; NSDictionary *a; } MWRun;
static size_t mw_run_length(const void *source, size_t k) {
    return ((const MWRun *)source)[k].len;
}
@implementation NSAttributedString { @protected NSMutableString *_s; MWRun *_r; NSUInteger _nr, _cap; }
static NSDictionary *empty_attrs(void) { static NSDictionary *e; if (!e) e = [[NSDictionary alloc] init]; return e; }
- (instancetype)init { return [self initWithString:@"" attributes:nil]; }
- (instancetype)initWithString:(NSString *)s { return [self initWithString:s attributes:nil]; }
- (instancetype)initWithString:(NSString *)s attributes:(NSDictionary *)a {
    if ((self = [super init])) {
        _s = [[NSMutableString alloc] initWithString:s ? s : @""];
        if ([_s length]) { _cap = 4; _r = malloc(_cap * sizeof *_r); _r[0].len = [_s length]; _r[0].a = [a ? a : empty_attrs() copy]; _nr = 1; }
    }
    return self;
}
- (instancetype)initWithAttributedString:(NSAttributedString *)o {
    if (!(self = [self initWithString:@"" attributes:nil])) return nil;
    [_s setString:o ? o.string : @""];
    [o enumerateAttributesInRange:NSMakeRange(0, [o length]) options:0 usingBlock:^(NSDictionary *a, NSRange r, BOOL *stop) {
        [self _mwInsertRun:a length:r.length at:self->_nr];
    }];
    return self;
}
- (void)dealloc { for (NSUInteger i = 0; i < _nr; i++) [_r[i].a release]; free(_r); [_s release]; [super dealloc]; }
- (NSString *)string { return [[_s copy] autorelease]; }
- (NSUInteger)length { return [_s length]; }
/* Legacy run synchronization safeguard; public mutableString edits now use
 * the ordinary attributed replacement primitive instead. */
- (void)_mwSync {
    NSUInteger total = 0, n = [_s length];
    for (NSUInteger k = 0; k < _nr; k++) total += _r[k].len;
    if (total < n) { if (_nr) _r[_nr - 1].len += n - total; else [self _mwInsertRun:nil length:n at:0]; }
    for (NSUInteger k = _nr; total > n && k-- > 0;) { NSUInteger cut = MIN(_r[k].len, total - n); _r[k].len -= cut; total -= cut; }
    if (total != n || (_nr && !_r[_nr - 1].len)) { NSUInteger w = 0; for (NSUInteger k = 0; k < _nr; k++) { if (_r[k].len) _r[w++] = _r[k]; else [_r[k].a release]; } _nr = w; }
}
/* run k and where it starts, for character i (i < length) */
- (NSUInteger)_mwRunAt:(NSUInteger)i start:(NSUInteger *)start {
    [self _mwSync];
    NSUInteger p = 0;
    for (NSUInteger k = 0; k < _nr; k++) { if (i < p + _r[k].len) { if (start) *start = p; return k; } p += _r[k].len; }
    [NSException raise:NSRangeException format:@"index %lu out of bounds (%lu)", (unsigned long)i, (unsigned long)[_s length]];
    return 0;
}
- (void)_mwInsertRun:(NSDictionary *)a length:(NSUInteger)n at:(NSUInteger)k {
    if (!n) return;
    if (_nr == _cap) { _cap = _cap ? 2 * _cap : 4; _r = realloc(_r, _cap * sizeof *_r); }
    memmove(_r + k + 1, _r + k, (_nr - k) * sizeof *_r);
    _r[k].len = n; _r[k].a = [a ? a : empty_attrs() copy];
    _nr++;
}
/* a run boundary at character i: the index of the run that starts there (_nr at the end) */
- (NSUInteger)_mwSplitAt:(NSUInteger)i {
    [self _mwSync];
    NSUInteger p = 0;
    for (NSUInteger k = 0; k < _nr; k++) {
        if (i == p) return k;
        if (i < p + _r[k].len) {
            NSUInteger first = i - p;
            [self _mwInsertRun:_r[k].a length:_r[k].len - first at:k + 1];
            _r[k].len = first;
            return k + 1;
        }
        p += _r[k].len;
    }
    return _nr;
}
- (void)_mwCoalesce {
    NSUInteger w = 0;
    for (NSUInteger k = 0; k < _nr; k++) {
        if (!_r[k].len) { [_r[k].a release]; continue; }
        if (w && (_r[w - 1].a == _r[k].a || [_r[w - 1].a isEqualToDictionary:_r[k].a])) { _r[w - 1].len += _r[k].len; [_r[k].a release]; continue; }
        _r[w++] = _r[k];
    }
    _nr = w;
}
- (NSDictionary *)attributesAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)r {
    NSUInteger start, k = [self _mwRunAt:i start:&start];
    if (r) *r = NSMakeRange(start, _r[k].len);
    return _r[k].a;
}
/* An overridden attributesAtIndex:effectiveRange: may expose adjacent
 * equal primitive runs.  Both longest-range selectors use only that primitive
 * and public length, and do not walk beyond the caller's range unnecessarily. */
typedef struct { NSAttributedString *text; NSString *key; id value; BOOL single; } MWAttrComparison;
static bool mw_attr_matches(void *ctx, size_t index, MWAttrRange *span) {
    MWAttrComparison *c=ctx;
    NSRange r=NSMakeRange(0,0);
    NSDictionary *attrs=[c->text attributesAtIndex:index effectiveRange:&r];
    id candidate=c->single ? [attrs objectForKey:c->key] : attrs;
    *span=(MWAttrRange){r.location,r.length};
    return candidate==c->value || [candidate isEqual:c->value];
}
static id mw_attr_value(NSAttributedString *text, NSString *key, BOOL single,
                        NSUInteger i, NSRangePointer out, NSRange limit) {
    NSUInteger length=[text length];
    MWAttrRange clipped={limit.location,limit.length};
    if (!mw_attr_range_valid(length,i,clipped)) {
        [NSException raise:NSRangeException format:@"attribute query outside string"];
        return nil;
    }
    if (single && !key) {
        [NSException raise:NSInvalidArgumentException format:@"missing attribute name"];
        return nil;
    }
    NSRange initial=NSMakeRange(0,0);
    NSDictionary *a=[text attributesAtIndex:i effectiveRange:out?&initial:NULL];
    id v=single?[a objectForKey:key]:a;
    if (out) {
        MWAttrComparison context={text,key,v,single};
        MWAttrRange answer;
        if (!mw_attr_bounded(length,i,clipped,(MWAttrRange){initial.location,initial.length},
                             mw_attr_matches,&context,&answer)) {
            [NSException raise:NSInternalInconsistencyException format:@"invalid attributed-string run"];
            return nil;
        }
        *out=NSMakeRange(answer.location,answer.length);
    }
    return v;
}
- (NSDictionary *)attributesAtIndex:(NSUInteger)i longestEffectiveRange:(NSRangePointer)r inRange:(NSRange)in {
    return mw_attr_value(self,nil,NO,i,r,in);
}
- (id)attribute:(NSString *)n atIndex:(NSUInteger)i effectiveRange:(NSRangePointer)r {
    return mw_attr_value(self,n,YES,i,r,NSMakeRange(0,[self length]));
}
- (id)attribute:(NSString *)n atIndex:(NSUInteger)i longestEffectiveRange:(NSRangePointer)r inRange:(NSRange)in {
    return mw_attr_value(self,n,YES,i,r,in);
}
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)r {
    if (NSMaxRange(r) > [_s length]) [NSException raise:NSRangeException format:@"range out of bounds"];
    NSAttributedString *m = [[[NSAttributedString alloc] initWithString:@"" attributes:nil] autorelease];
    [m->_s setString:[_s substringWithRange:r]];
    [self enumerateAttributesInRange:r options:0 usingBlock:^(NSDictionary *a, NSRange q, BOOL *stop) { [m _mwInsertRun:a length:q.length at:m->_nr]; }];
    return m;
}
/* Work against a live window rather than snapshotting old run ranges.
 * Mutations inside the callback's delivered range are permitted; continue
 * after the edited range, clipping any newly coalesced runs. */
static void mw_enumerate_attributes(NSAttributedString *s, NSString *name, BOOL single,
                                    NSRange r, NSAttributedStringEnumerationOptions options,
                                    void (^block)(id, NSRange, BOOL *)) {
    NSUInteger n = [s length];
    if (r.location > n || r.length > n - r.location) {
        [NSException raise:NSRangeException format:@"range out of bounds"];
        return;
    }
    if (!block || (single && !name)) {
        [NSException raise:NSInvalidArgumentException format:@"missing attribute name or enumeration block"];
        return;
    }
    BOOL stop = NO, reverse = (options & NSAttributedStringEnumerationReverse) != 0;
    BOOL longest = !(options & NSAttributedStringEnumerationLongestEffectiveRangeNotRequired);
    MWAttributeWindow window = {r.location, NSMaxRange(r)};
    while (window.low < window.high) {
        NSRange remaining = NSMakeRange(window.low, window.high - window.low), effective;
        NSUInteger index = reverse ? window.high - 1 : window.low;
        id value;
        if (single && longest)
            value = [s attribute:name atIndex:index longestEffectiveRange:&effective inRange:remaining];
        else if (single)
            value = [[s attributesAtIndex:index effectiveRange:&effective] objectForKey:name];
        else if (longest)
            value = [s attributesAtIndex:index longestEffectiveRange:&effective inRange:remaining];
        else
            value = [s attributesAtIndex:index effectiveRange:&effective];
        effective = NSIntersectionRange(effective, remaining);
        if (!effective.length || (reverse ? NSMaxRange(effective) != window.high : effective.location != window.low)) {
            [NSException raise:NSInternalInconsistencyException format:@"attribute enumeration returned invalid run"];
            return;
        }
        // Keep the original value alive if the callback deletes or restyles
        // the run. A missing attribute is delivered as nil, not NSNull.
        block([[value retain] autorelease], effective, &stop);
        if (stop) break;
        NSUInteger now = [s length];
        MWAttributeWindow next;
        if (!mw_attribute_advance(window, effective.location, NSMaxRange(effective), n, now, reverse, &next)) {
            [NSException raise:NSInvalidArgumentException format:@"attribute enumeration edited outside the delivered range"];
            return;
        }
        window = next;
        n = now;
    }
}
- (void)enumerateAttributesInRange:(NSRange)r options:(NSAttributedStringEnumerationOptions)o usingBlock:(void (^)(NSDictionary *, NSRange, BOOL *))b {
    if (!b) { [NSException raise:NSInvalidArgumentException format:@"missing enumeration block"]; return; }
    mw_enumerate_attributes(self, nil, NO, r, o, ^(id value, NSRange range, BOOL *stop) { b(value, range, stop); });
}
- (void)enumerateAttribute:(NSString *)name inRange:(NSRange)r options:(NSAttributedStringEnumerationOptions)o usingBlock:(void (^)(id, NSRange, BOOL *))b {
    mw_enumerate_attributes(self, name, YES, r, o, b);
}
- (BOOL)containsAttachmentsInRange:(NSRange)r { __block BOOL has = NO; [self enumerateAttribute:@"NSAttachment" inRange:r options:0 usingBlock:^(id v, NSRange q, BOOL *s) { if (v) *s = has = YES; }]; return has; }
- (id)copyWithZone:(NSZone *)z { return [[NSAttributedString alloc] initWithAttributedString:self]; }
- (id)mutableCopyWithZone:(NSZone *)z { return [[NSMutableAttributedString alloc] initWithAttributedString:self]; }
- (BOOL)isEqualToAttributedString:(NSAttributedString *)o {
    if (![o isKindOfClass:[NSAttributedString class]] || ![_s isEqualToString:o.string]) return NO;
    __block BOOL same = YES;
    [self enumerateAttributesInRange:NSMakeRange(0, [_s length]) options:0 usingBlock:^(NSDictionary *a, NSRange r, BOOL *stop) {
        NSRange e; NSDictionary *b = [o attributesAtIndex:r.location longestEffectiveRange:&e inRange:r];
        if (!NSEqualRanges(e, r) || ![a isEqualToDictionary:b]) *stop = !(same = NO);
    }];
    return same;
}
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSAttributedString class]] && [self isEqualToAttributedString:o]); }
- (NSUInteger)hash { return [_s hash]; }
- (NSString *)description {
    NSMutableString *d = [NSMutableString string];
    [self enumerateAttributesInRange:NSMakeRange(0, [_s length]) options:0 usingBlock:^(NSDictionary *a, NSRange r, BOOL *stop) {
        [d appendFormat:@"%@%@", [_s substringWithRange:r], a];
    }];
    return d;
}
@end
/* Owner-retained, stable mutable view. Retain the character backing, not
 * the owner, and explicitly detach during the owner's ordinary deallocation.
 * This avoids a cycle and keeps a caller-retained view usable after its
 * attributed model is gone. CF's borrowed GetMutableString result remains
 * valid while the owning model is alive. */
@interface _MWAttributedTextView : NSMutableString {
    __unsafe_unretained NSMutableAttributedString *_owner;
    NSMutableString *_backing;
}
- (instancetype)initWithOwner:(NSMutableAttributedString *)owner backing:(NSMutableString *)backing;
- (void)detachOwner;
@end
@implementation _MWAttributedTextView
- (instancetype)initWithOwner:(NSMutableAttributedString *)owner backing:(NSMutableString *)backing {
    if ((self = [super initWithCapacity:0])) {
        _owner = owner;
        _backing = [backing retain];
    }
    return self;
}
- (void)detachOwner { _owner = nil; }
- (void)dealloc { [_backing release]; [super dealloc]; }
- (NSUInteger)length { return [_backing length]; }
- (unichar)characterAtIndex:(NSUInteger)i {
    if (i >= [self length]) {
        [NSException raise:NSRangeException format:@"mutableString index out of bounds"];
        return 0;
    }
    return [_backing characterAtIndex:i];
}
- (void)getCharacters:(unichar *)buffer range:(NSRange)r {
    NSUInteger n = [self length];
    if (r.location > n || r.length > n - r.location) {
        [NSException raise:NSRangeException format:@"mutableString range out of bounds"];
        return;
    }
    [_backing getCharacters:buffer range:r];
}
- (const char *)UTF8String { return [_backing UTF8String]; }
- (id)copyWithZone:(NSZone *)zone { return [_backing copyWithZone:zone]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [_backing mutableCopyWithZone:zone]; }
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    NSUInteger n = [self length];
    if (r.location > n || r.length > n - r.location) {
        [NSException raise:NSRangeException format:@"mutableString range out of bounds"];
        return;
    }
    if (_owner) [_owner replaceCharactersInRange:r withString:s];
    else [_backing replaceCharactersInRange:r withString:s];
}
/* The concrete NSMutableString convenience implementations use their own
 * storage length. Route these two through the view's live length instead.
 * Its other editing conveniences already dispatch to the replace primitive. */
- (void)appendString:(NSString *)s { [self replaceCharactersInRange:NSMakeRange([self length], 0) withString:s]; }
- (void)setString:(NSString *)s { [self replaceCharactersInRange:NSMakeRange(0, [self length]) withString:s]; }
@end

@implementation NSMutableAttributedString { _MWAttributedTextView *_textView; }
- (void)dealloc {
    [_textView detachOwner];
    [_textView release];
    [super dealloc];
}
/* Plan the edit against the complete original runs. Do not call _mwSync
 * while the backing string and run lengths are temporarily different. */
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    NSUInteger n = [_s length];
    if (r.location > n || r.length > n - r.location) {
        [NSException raise:NSRangeException format:@"range out of bounds"];
        return;
    }
    NSUInteger inserted = [s length];
    if (!r.length && !inserted) return;
    [self _mwSync];
    MWAttributedSplice plan;
    if (!mw_attr_splice(_r, mw_run_length, _nr, n, r.location, r.length, &plan)) {
        [NSException raise:NSInternalInconsistencyException format:@"attributed string run layout does not cover the string"];
        return;
    }
    /* Retain boundary attributes before dropping the affected runs, even
     * when the inherited attributes belong to a run being erased. */
    NSDictionary *prefix = plan.prefix ? [_r[plan.first].a retain] : nil;
    NSDictionary *suffix = plan.suffix ? [_r[plan.after - 1].a retain] : nil;
    NSDictionary *attrs = inserted ? [(plan.inherit == MW_ATTR_NO_RUN ? empty_attrs() : _r[plan.inherit].a) retain] : nil;
    if (plan.after > plan.first) {
        for (NSUInteger k = plan.first; k < plan.after; ++k) [_r[k].a release];
        memmove(_r + plan.first, _r + plan.after, (_nr - plan.after) * sizeof *_r);
        _nr -= plan.after - plan.first;
    }
    NSUInteger at = plan.first;
    if (plan.prefix) [self _mwInsertRun:prefix length:plan.prefix at:at++];
    if (inserted) [self _mwInsertRun:attrs length:inserted at:at++];
    if (plan.suffix) [self _mwInsertRun:suffix length:plan.suffix at:at];
    [prefix release]; [attrs release]; [suffix release];
    [_s replaceCharactersInRange:r withString:s ? s : @""];
    [self _mwCoalesce];
}
- (void)replaceCharactersInRange:(NSRange)r withAttributedString:(NSAttributedString *)s {
    NSUInteger n = [_s length];
    if (r.location > n || r.length > n - r.location) {
        [NSException raise:NSRangeException format:@"range out of bounds"];
        return;
    }
    // Capture a self-aliased source before changing the receiver's runs.
    if (s == self) s = [[[NSAttributedString alloc] initWithAttributedString:s] autorelease];
    // Establish both boundaries while the old characters still match their runs.
    NSUInteger a = [self _mwSplitAt:r.location];
    NSUInteger b = [self _mwSplitAt:NSMaxRange(r)];
    if (b > a) {
        for (NSUInteger j = a; j < b; j++) [_r[j].a release];
        memmove(_r + a, _r + b, (_nr - b) * sizeof *_r);
        _nr -= b - a;
    }
    // Physically erase old runs, insert the new attributed runs, then change
    // the backing string once. No _mwSync while the two lengths differ.
    __block NSUInteger at = a;
    [s enumerateAttributesInRange:NSMakeRange(0,[s length]) options:0 usingBlock:^(NSDictionary *attrs, NSRange q, BOOL *stop) {
        [self _mwInsertRun:attrs length:q.length at:at++];
    }];
    [_s replaceCharactersInRange:r withString:s.string];
    [self _mwCoalesce];
}
- (void)_mwChange:(NSRange)r with:(NSDictionary *(^)(NSDictionary *))f {
    if (NSMaxRange(r) > [_s length]) [NSException raise:NSRangeException format:@"range out of bounds"];
    if (!r.length) return;
    NSUInteger a = [self _mwSplitAt:r.location], b = [self _mwSplitAt:NSMaxRange(r)];
    for (NSUInteger k = a; k < b; k++) { NSDictionary *n = [f(_r[k].a) copy]; [_r[k].a release]; _r[k].a = n; }
    [self _mwCoalesce];
}
- (void)setAttributes:(NSDictionary *)a range:(NSRange)r { [self _mwChange:r with:^(NSDictionary *o) { return a ? a : empty_attrs(); }]; }
- (void)addAttributes:(NSDictionary *)a range:(NSRange)r {
    [self _mwChange:r with:^(NSDictionary *o) { NSMutableDictionary *m = [[o mutableCopy] autorelease]; [m addEntriesFromDictionary:a]; return (NSDictionary *)m; }];
}
- (void)addAttribute:(NSString *)n value:(id)v range:(NSRange)r {
    if (!v) [NSException raise:NSInvalidArgumentException format:@"nil value for attribute %@", n];
    [self addAttributes:@{n: v} range:r];
}
- (void)removeAttribute:(NSString *)n range:(NSRange)r {
    [self _mwChange:r with:^(NSDictionary *o) { NSMutableDictionary *m = [[o mutableCopy] autorelease]; [m removeObjectForKey:n]; return (NSDictionary *)m; }];
}
- (void)appendAttributedString:(NSAttributedString *)s { [self replaceCharactersInRange:NSMakeRange([_s length], 0) withAttributedString:s]; }
- (void)insertAttributedString:(NSAttributedString *)s atIndex:(NSUInteger)i { [self replaceCharactersInRange:NSMakeRange(i, 0) withAttributedString:s]; }
- (void)deleteCharactersInRange:(NSRange)r { [self replaceCharactersInRange:r withString:@""]; }
- (void)setAttributedString:(NSAttributedString *)s { [self replaceCharactersInRange:NSMakeRange(0, [_s length]) withAttributedString:s]; }
- (void)beginEditing { } - (void)endEditing { }
- (NSMutableString *)mutableString {
    if (!_textView) _textView = [[_MWAttributedTextView alloc] initWithOwner:self backing:_s];
    return _textView;
}
@end

/* ================================================================ NSTask, on posix_spawn: a thread per task waits for it to
 * end, then sets its status and calls the termination handler (and posts NSTaskDidTerminateNotification) there */
int posix_spawn(int *, const char *, void *const *, void *const *, char *const[], char *const[]);
int posix_spawn_file_actions_init(void **); int posix_spawn_file_actions_destroy(void **);
int posix_spawn_file_actions_adddup2(void **, int, int); int posix_spawn_file_actions_addchdir_np(void **, const char *);
int posix_spawnattr_init(void **); int posix_spawnattr_destroy(void **); int posix_spawnattr_setflags(void **, short);
int waitpid(int, int *, int); int kill(int, int); int usleep(unsigned);
NSNotificationName const NSTaskDidTerminateNotification = @"NSTaskDidTerminateNotification";
@implementation NSTask {
    int _pid, _status; NSTaskTerminationReason _reason; BOOL _launched; volatile BOOL _running;
}
@synthesize executableURL, launchPath, arguments, environment, currentDirectoryURL, currentDirectoryPath, standardInput, standardOutput,
    standardError, terminationHandler;
- (void)dealloc {
    [executableURL release]; [launchPath release]; [arguments release]; [environment release]; [currentDirectoryURL release];
    [currentDirectoryPath release]; [standardInput release]; [standardOutput release]; [standardError release]; [terminationHandler release];
    [super dealloc];
}
- (int)processIdentifier { return _pid; }
- (int)terminationStatus {
    if (!_launched || _running) mw_raise("NSInvalidArgumentException", "task not launched or still running");
    return _status;
}
- (NSTaskTerminationReason)terminationReason { return _reason; }
- (BOOL)isRunning { return __atomic_load_n(&_running, __ATOMIC_ACQUIRE); }
static int task_fd(id io, BOOL input) {   /* the descriptor a standardInput/Output/Error stands for, -1: this process's */
    if ([io isKindOfClass:[NSPipe class]]) return [(input ? [io fileHandleForReading] : [io fileHandleForWriting]) fileDescriptor];
    if ([io isKindOfClass:[NSFileHandle class]]) return [io fileDescriptor];
    return -1;
}
- (BOOL)launchAndReturnError:(NSError **)error {
    if (_launched) mw_raise("NSInvalidArgumentException", "task already launched");
    NSString *path = executableURL ? [executableURL path] : launchPath;
    if (!path) mw_raise("NSInvalidArgumentException", "must provide launch path");
    NSUInteger n = [arguments count];
    char **argv = calloc(n + 2, sizeof *argv);
    argv[0] = (char *)[path fileSystemRepresentation];
    for (NSUInteger i = 0; i < n; i++) argv[i + 1] = (char *)[[[arguments objectAtIndex:i] description] UTF8String];
    char **envp = 0;
    if (environment) {
        envp = calloc([environment count] + 1, sizeof *envp);
        NSUInteger k = 0;
        for (NSString *key in environment) envp[k++] = (char *)[[NSString stringWithFormat:@"%@=%@", key, [environment objectForKey:key]] UTF8String];
    }
    void *fa, *at;
    posix_spawn_file_actions_init(&fa);
    id io[3] = {standardInput, standardOutput, standardError};
    for (int i = 0; i < 3; i++) { int fd = task_fd(io[i], i == 0); if (fd >= 0) posix_spawn_file_actions_adddup2(&fa, fd, i); }
    NSString *cwd = currentDirectoryURL ? [currentDirectoryURL path] : currentDirectoryPath;
    if (cwd) posix_spawn_file_actions_addchdir_np(&fa, [cwd fileSystemRepresentation]);
    posix_spawnattr_init(&at);
    posix_spawnattr_setflags(&at, 0x4000 /* POSIX_SPAWN_CLOEXEC_DEFAULT, as Foundation */);
    int r = posix_spawn(&_pid, argv[0], &fa, &at, argv, envp);
    posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&at);
    free(argv); free(envp);
    if (r) {
        if (error) *error = r == 2 ? [NSError errorWithDomain:NSCocoaErrorDomain code:4 /* NSFileNoSuchFileError */ userInfo:@{NSFilePathErrorKey: path}]
                                   : mw_posix_error(r, path);
        return NO;
    }
    /* the child's ends of pipes close here, so reading the other end sees the end when the child is done */
    if ([standardInput isKindOfClass:[NSPipe class]]) [[standardInput fileHandleForReading] closeFile];
    if ([standardOutput isKindOfClass:[NSPipe class]]) [[standardOutput fileHandleForWriting] closeFile];
    if ([standardError isKindOfClass:[NSPipe class]]) [[standardError fileHandleForWriting] closeFile];
    _launched = YES; _running = YES;
    [NSThread detachNewThreadSelector:@selector(_reap) toTarget:self withObject:nil];   /* (the thread keeps the task) */
    return YES;
}
- (void)_reap {
    int st = 0;
    while (waitpid(_pid, &st, 0) < 0 && errno == 4 /* EINTR */) {}
    if (st & 0x7f) { _reason = NSTaskTerminationReasonUncaughtSignal; _status = st & 0x7f; }
    else { _reason = NSTaskTerminationReasonExit; _status = (st >> 8) & 0xff; }
    __atomic_store_n(&_running, NO, __ATOMIC_RELEASE);
    void *pool = objc_autoreleasePoolPush();
    void (^h)(NSTask *) = [[terminationHandler retain] autorelease];
    if (h) h(self);
    [[NSNotificationCenter defaultCenter] postNotificationName:NSTaskDidTerminateNotification object:self];
    objc_autoreleasePoolPop(pool);
}
- (void)launch {
    NSError *e = nil;
    if (![self launchAndReturnError:&e]) mw_raise("NSInvalidArgumentException", "launch path not accessible");
}
/* the main thread's run loop keeps running meanwhile, as in Foundation */
- (void)waitUntilExit {
    while ([self isRunning]) {
        if ([NSThread isMainThread]) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        else usleep(1000);
    }
}
- (void)terminate { if ([self isRunning]) kill(_pid, 15); }
- (void)interrupt { if ([self isRunning]) kill(_pid, 2); }
- (BOOL)suspend { return [self isRunning] && kill(_pid, 17) == 0; }
- (BOOL)resume { return [self isRunning] && kill(_pid, 19) == 0; }
@end
