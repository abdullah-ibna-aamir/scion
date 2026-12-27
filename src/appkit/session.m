/* session.m — what menu bar utilities ask of the Mac around them and has no counterpart here, answered as a Mac answers when
 * the permission is not given or the thing is not there: other apps' windows and accessibility tree (not trusted), event taps
 * (none), the keychain (nothing stored), input sources, the Touch Bar, power assertions of others. Also the small classes and
 * the names (constants) that come with them. An app that only looks starts; one that lives off these cannot do its work. */
#import "internal.h"

/* ======================================================================= accessibility and events of other apps */
#define KEY(n) NSString *const n = @#n;
KEY(kAXTrustedCheckOptionPrompt)
unsigned char AXIsProcessTrusted(void) { return 0; }
unsigned char AXIsProcessTrustedWithOptions(CFDictionaryRef o) { return 0; }
unsigned char AXAPIEnabled(void) { return 0; }
enum { AX_DISABLED = -25211 };   /* kAXErrorAPIDisabled */
/* an element of an app that cannot be looked into: every question about it fails the same way */
@interface _MWAXElement : NSObject { @public int pid; } @end
@implementation _MWAXElement @end
CFTypeRef AXUIElementCreateApplication(int pid) { _MWAXElement *e = [[_MWAXElement alloc] init]; e->pid = pid; return (CFTypeRef)e; }
CFTypeRef AXUIElementCreateSystemWide(void) { return AXUIElementCreateApplication(0); }
unsigned long AXUIElementGetTypeID(void) { return 0x4158; }
int AXUIElementGetPid(CFTypeRef e, int *pid) { if (e && pid) *pid = ((_MWAXElement *)e)->pid; return e ? 0 : AX_DISABLED; }
int AXUIElementCopyAttributeValue(CFTypeRef e, CFStringRef a, CFTypeRef *v) { if (v) *v = NULL; return AX_DISABLED; }
int AXUIElementCopyAttributeValues(CFTypeRef e, CFStringRef a, long i, long n, CFArrayRef *v) { if (v) *v = NULL; return AX_DISABLED; }
int AXUIElementCopyMultipleAttributeValues(CFTypeRef e, CFArrayRef a, unsigned o, CFArrayRef *v) { if (v) *v = NULL; return AX_DISABLED; }
int AXUIElementCopyElementAtPosition(CFTypeRef e, float x, float y, CFTypeRef *v) { if (v) *v = NULL; return AX_DISABLED; }
int AXUIElementIsAttributeSettable(CFTypeRef e, CFStringRef a, unsigned char *s) { if (s) *s = 0; return AX_DISABLED; }
int AXUIElementSetAttributeValue(CFTypeRef e, CFStringRef a, CFTypeRef v) { return AX_DISABLED; }
int AXUIElementPerformAction(CFTypeRef e, CFStringRef a) { return AX_DISABLED; }
int AXUIElementSetMessagingTimeout(CFTypeRef e, float t) { return 0; }
int AXObserverCreate(int pid, void *cb, CFTypeRef *o) { if (o) *o = NULL; return AX_DISABLED; }
int AXObserverAddNotification(CFTypeRef o, CFTypeRef e, CFStringRef n, void *ctx) { return AX_DISABLED; }
int AXObserverRemoveNotification(CFTypeRef o, CFTypeRef e, CFStringRef n) { return AX_DISABLED; }
CFTypeRef AXObserverGetRunLoopSource(CFTypeRef o) { return NULL; }
CFTypeRef CGEventTapCreate(int where, int place, int opts, uint64_t mask, void *cb, void *ctx) { return NULL; }
CFTypeRef CGEventTapCreateForPid(int pid, int place, int opts, uint64_t mask, void *cb, void *ctx) { return NULL; }
void CGEventTapEnable(CFTypeRef t, bool on) { }
CFTypeRef CGEventSourceCreate(int state) { return NULL; }
double CGEventSourceSecondsSinceLastEventType(int state, uint32_t type) { return 0; }   /* the user is there */
uint64_t CGEventSourceFlagsState(int state) { return [NSEvent modifierFlags]; }
/* Legacy Carbon flags are just the guest's delivered AppKit event state.
 * Never query desktop-wide input or infer unavailable right-hand modifiers. */
uint32_t GetCurrentKeyModifiers(void) {
    NSEventModifierFlags f = [NSEvent modifierFlags];
    return (f & NSEventModifierFlagCommand ? 0x0100 : 0) |
           (f & NSEventModifierFlagShift ? 0x0200 : 0) |
           (f & NSEventModifierFlagCapsLock ? 0x0400 : 0) |
           (f & NSEventModifierFlagOption ? 0x0800 : 0) |
           (f & NSEventModifierFlagControl ? 0x1000 : 0);
}
void CGEventSourceSetLocalEventsFilterDuringSuppressionState(CFTypeRef s, uint32_t f, uint32_t st) { }
CFTypeRef CGEventCreateKeyboardEvent(CFTypeRef s, uint16_t k, bool down) { return NULL; }
CFTypeRef CGEventCreateMouseEvent(CFTypeRef s, uint32_t t, CGPoint p, uint32_t b) { return NULL; }
void CGEventPost(uint32_t tap, CFTypeRef e) { }
void CGEventSetFlags(CFTypeRef e, uint64_t f) { }
void CGEventSetLocation(CFTypeRef e, CGPoint p) { }
uint64_t CGEventGetFlags(CFTypeRef e) { return 0; }
uint32_t CGEventGetType(CFTypeRef e) { return 0; }
uint64_t CGEventGetTimestamp(CFTypeRef e) { return 0; }
int64_t CGEventGetIntegerValueField(CFTypeRef e, uint32_t f) { return 0; }
CGPoint CGEventGetLocation(CFTypeRef e) { return CGPointZero; }
bool CGPreflightPostEventAccess(void) { return false; }
bool CGRequestPostEventAccess(void) { return false; }
bool CGPreflightScreenCaptureAccess(void) { return false; }

/* ======================================================================= other windows, the login session, displays */
KEY(kCGWindowNumber) KEY(kCGWindowBounds) KEY(kCGWindowAlpha) KEY(kCGWindowLayer) KEY(kCGWindowName) KEY(kCGWindowOwnerName) KEY(kCGWindowOwnerPID) KEY(kCGWindowIsOnscreen)
CFArrayRef CGWindowListCopyWindowInfo(uint32_t o, uint32_t rel) { return (CFArrayRef)[[NSArray alloc] init]; }
CFArrayRef CGWindowListCreateDescriptionFromArray(CFArrayRef a) { return (CFArrayRef)[[NSArray alloc] init]; }
CFStringRef SCDynamicStoreCopyConsoleUser(CFTypeRef store, uint32_t *uid, uint32_t *gid) {
    if (uid) *uid = 501; if (gid) *gid = 20;
    return (CFStringRef)[NSUserName() copy];
}
bool CGDisplayIsMain(uint32_t d) { return d == CGMainDisplayID(); }
bool CGDisplayIsBuiltin(uint32_t d) { return false; }
uint32_t CGDisplayVendorNumber(uint32_t d) { return 0; }
uint32_t CGDisplayModelNumber(uint32_t d) { return 0; }
uint32_t CGDisplaySerialNumber(uint32_t d) { return 0; }

/* ======================================================================= power assertions, authorization, the keychain */
int IOPMCopyAssertionsByProcess(CFDictionaryRef *d) { if (d) *d = (CFDictionaryRef)[[NSDictionary alloc] init]; return 0; }
int AuthorizationRightGet(const char *name, CFDictionaryRef *d) { if (d) *d = NULL; return -60005; }   /* errAuthorizationDenied */
int AuthorizationRightSet(void *a, const char *n, CFTypeRef def, CFStringRef desc, CFTypeRef b, CFStringRef t) { return -60005; }
KEY(kSecClass) KEY(kSecClassGenericPassword) KEY(kSecClassKey) KEY(kSecAttrService) KEY(kSecAttrAccount) KEY(kSecAttrAccessGroup) KEY(kSecAttrGeneric) KEY(kSecAttrAccessible)
KEY(kSecAttrAccessibleAfterFirstUnlock) KEY(kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) KEY(kSecAttrApplicationTag) KEY(kSecAttrKeyType) KEY(kSecAttrKeyTypeRSA)
KEY(kSecValueData) KEY(kSecValueRef) KEY(kSecReturnData) KEY(kSecReturnRef) KEY(kSecReturnAttributes) KEY(kSecMatchLimit) KEY(kSecMatchLimitOne)
/* nothing is found and nothing can be stored: an app must not believe that a password was kept.
 * ponytail: the host's credential store (Credential Manager, libsecret) if an app needs it */
int SecItemCopyMatching(CFDictionaryRef q, CFTypeRef *r) { if (r) *r = NULL; return -25300; }    /* errSecItemNotFound */
int SecItemAdd(CFDictionaryRef q, CFTypeRef *r) { if (r) *r = NULL; return -25291; }             /* errSecNotAvailable */
int SecItemUpdate(CFDictionaryRef q, CFDictionaryRef a) { return -25300; }
int SecItemDelete(CFDictionaryRef q) { return -25300; }

/* whether a bundle carries a signature, which is all that is known of it: SecStaticCodeCheckValidityWithErrors always fails */
int SecStaticCodeCreateWithPath(CFURLRef url, uint32_t f, CFTypeRef *code) {
    NSString *p = [(NSURL *)url path]; NSFileManager *m = [NSFileManager defaultManager];
    BOOL is = [m fileExistsAtPath:[p stringByAppendingPathComponent:@"Contents/_CodeSignature/CodeResources"]] || [m fileExistsAtPath:[p stringByAppendingPathComponent:@"_CodeSignature/CodeResources"]];
    if (code) *code = is ? (CFTypeRef)[[NSObject alloc] init] : NULL;
    return is ? 0 : -67062;   /* errSecCSUnsigned */
}
int SecCodeCopyDesignatedRequirement(CFTypeRef code, uint32_t f, CFTypeRef *req) { if (req) *req = code ? (CFTypeRef)[[NSObject alloc] init] : NULL; return code ? 0 : -67062; }

/* ======================================================================= keyboard input sources */
KEY(kTISNotifySelectedKeyboardInputSourceChanged) KEY(kTISNotifyEnabledKeyboardInputSourcesChanged) KEY(kTISPropertyInputSourceIsSelected) KEY(kTISPropertyInputSourceIsSelectCapable)
KEY(kTISPropertyInputSourceIsEnabled) KEY(kTISPropertyInputSourceIsEnableCapable) KEY(kTISPropertyInputSourceIsASCIICapable) KEY(kTISPropertyInputModeID)
KEY(kTISPropertyInputSourceID) KEY(kTISPropertyLocalizedName) KEY(kTISPropertyUnicodeKeyLayoutData) KEY(kTISPropertyInputSourceCategory) KEY(kTISPropertyInputSourceType)
KEY(kTISPropertyInputSourceLanguages) KEY(kTISCategoryKeyboardInputSource) KEY(kTISTypeKeyboardLayout)
/* one input source, the U.S. layout: apps use it to name keys and to find the key of a shortcut. What is typed comes from the
 * system's own layout (UI events). ponytail: the host's layout here too, if shortcuts are asked for by their printed letter */
@interface _MWInputSource : NSObject @end
@implementation _MWInputSource @end
static CFTypeRef input_source(void) { static id s; return (CFTypeRef)[(s ?: (s = [[_MWInputSource alloc] init])) retain]; }
CFTypeRef TISCopyCurrentKeyboardInputSource(void) { return input_source(); }
CFTypeRef TISCopyCurrentKeyboardLayoutInputSource(void) { return input_source(); }
CFTypeRef TISCopyCurrentASCIICapableKeyboardInputSource(void) { return input_source(); }
CFTypeRef TISCopyCurrentASCIICapableKeyboardLayoutInputSource(void) { return input_source(); }
CFTypeRef TISCopyInputSourceForLanguage(CFStringRef l) { return input_source(); }
int TISSelectInputSource(CFTypeRef s) { return 0; }
CFArrayRef TISCreateInputSourceList(CFDictionaryRef p, unsigned char all) { return (CFArrayRef)[[NSArray alloc] initWithObjects:[(id)input_source() autorelease], nil]; }
void *TISGetInputSourceProperty(CFTypeRef src, CFStringRef key) {
    static NSDictionary *d;
    if (!d) d = [@{kTISPropertyInputSourceID: @"com.apple.keylayout.US", kTISPropertyLocalizedName: @"U.S.", kTISPropertyUnicodeKeyLayoutData: [NSData dataWithBytes:"US layout" length:9],
        kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource, kTISPropertyInputSourceType: kTISTypeKeyboardLayout, kTISPropertyInputSourceLanguages: @[@"en"],
        kTISPropertyInputSourceIsASCIICapable: @YES, kTISPropertyInputSourceIsSelected: @YES, kTISPropertyInputSourceIsEnabled: @YES, kTISPropertyInputSourceIsSelectCapable: @YES, kTISPropertyInputSourceIsEnableCapable: @YES} retain];
    return src ? d[(NSString *)key] : nil;
}
/* the character of a key in that layout; mods: the Carbon modifiers >> 8 (2 is Shift, 4 Caps Lock) */
int UCKeyTranslate(const void *layout, uint16_t code, uint16_t action, uint32_t mods, uint32_t kbd, uint32_t opts, uint32_t *dead, unsigned long max, unsigned long *len, uint16_t *out) {
    static const char plain[] = "asdfhgzxcv\0bqweryt123465=97-80]ou[ip\rlj'k;\\,/nm.\t `", shift[] = "ASDFHGZXCV\0BQWERYT!@#$^%+(&_*)}OU{IP\rLJ\"K:|<?NM>\t ~";
    static const uint8_t more[][2] = {{51, 8}, {53, 27}, {65, '.'}, {67, '*'}, {69, '+'}, {71, 27}, {75, '/'}, {76, 3}, {78, '-'}, {81, '='}, {82, '0'}, {83, '1'}, {84, '2'}, {85, '3'}, {86, '4'}, {87, '5'},
        {88, '6'}, {89, '7'}, {91, '8'}, {92, '9'}, {114, 5}, {115, 1}, {116, 11}, {117, 127}, {119, 4}, {121, 12}, {123, 28}, {124, 29}, {125, 31}, {126, 30}};
    uint16_t c = 0;
    if (code < sizeof plain - 1) { c = (uint8_t)((mods & 2) ? shift : plain)[code]; if ((mods & 4) && c >= 'a' && c <= 'z') c -= 32; }
    else for (size_t i = 0; i < sizeof more / sizeof *more; i++) if (more[i][0] == code) c = more[i][1];
    if (dead) *dead = 0;
    if (len) *len = c && max ? 1 : 0;
    if (c && max && out) out[0] = c;
    return 0;
}

/* ======================================================================= Core Foundation: sources nobody signals */
CFTypeRef CFAutorelease(CFTypeRef x) { return (CFTypeRef)[(id)x autorelease]; }
void CFRunLoopAddSource(CFTypeRef rl, CFTypeRef s, CFStringRef mode) { }
void CFRunLoopRemoveSource(CFTypeRef rl, CFTypeRef s, CFStringRef mode) { }
void CFRunLoopSourceInvalidate(CFTypeRef s) { }
CFTypeRef CFMachPortCreateRunLoopSource(CFTypeRef a, CFTypeRef p, long order) { return NULL; }
void CFMachPortInvalidate(CFTypeRef p) { }
CFTypeRef IOPSNotificationCreateRunLoopSource(void *cb, void *ctx) { return NULL; }
uint32_t CFStringConvertIANACharSetNameToEncoding(CFStringRef n) {
    NSString *s = [(NSString *)n lowercaseString];
    return [s isEqualToString:@"utf-8"] ? 0x08000100 : [s isEqualToString:@"us-ascii"] ? 0x0600 : [s isEqualToString:@"iso-8859-1"] ? 0x0201 : [s isEqualToString:@"windows-1252"] ? 0x0500
         : [s isEqualToString:@"utf-16"] ? 0x0100 : 0xffffffff;   /* kCFStringEncodingInvalidId */
}

/* ======================================================================= names */
#define NAME(n, v) NSString *const n = v;
NAME(NSImageNameAdvanced, @"NSAdvanced") NAME(NSImageNameComputer, @"NSComputer") NAME(NSImageNameNetwork, @"NSNetwork") NAME(NSImageNamePreferencesGeneral, @"NSPreferencesGeneral")
NAME(NSImageNameSmartBadgeTemplate, @"NSSmartBadgeTemplate") NAME(NSImageNameTouchBarRemoveTemplate, @"NSTouchBarRemoveTemplate") NAME(NSImageNameTouchBarIconViewTemplate, @"NSTouchBarIconViewTemplate")
NAME(NSConditionallySetsEnabledBindingOption, @"NSConditionallySetsEnabled") NAME(NSRaisesForNotApplicableKeysBindingOption, @"NSRaisesForNotApplicableKeys")
NAME(NSContentObjectBinding, @"contentObject") NAME(NSMaxValueBinding, @"maxValue") NAME(NSControlTintDidChangeNotification, @"NSControlTintDidChangeNotification")
/* Session/space notifications are defined in app.m; retain only this unique key. */
KEY(NSWorkspaceDidRenameVolumeNotification)
KEY(NSWorkspaceDidLaunchApplicationNotification) KEY(NSWorkspaceDidTerminateApplicationNotification) KEY(NSWorkspaceDidHideApplicationNotification) KEY(NSWorkspaceDidUnhideApplicationNotification)
KEY(NSWorkspaceApplicationKey) NAME(NSFilenamesPboardType, @"NSFilenamesPboardType") NAME(kMDItemContentType, @"kMDItemContentType")
NAME(NSToolbarFlexibleSpaceItemIdentifier, @"NSToolbarFlexibleSpaceItem")
NAME(NSFileTypeSocket, @"NSFileTypeSocket") NAME(NSFileTypeCharacterSpecial, @"NSFileTypeCharacterSpecial") NAME(NSFileTypeBlockSpecial, @"NSFileTypeBlockSpecial")
NAME(NSAccessibilityLayoutChangedNotification, @"AXLayoutChanged") NAME(NSAccessibilityTitleChangedNotification, @"AXTitleChanged") NAME(NSAccessibilityValueChangedNotification, @"AXValueChanged")
NAME(NSAccessibilityUIElementsKey, @"AXUIElementsKey")
extern void NSAccessibilityPostNotificationWithUserInfo(id e, NSString *n, NSDictionary *info);
void NSAccessibilityPostNotification(id e, NSString *n) { NSAccessibilityPostNotificationWithUserInfo(e,n,nil); }
const CGFloat NSViewNoIntrinsicMetric = -1;
NAME(NSNoSelectionMarker, @"NSNoSelectionMarker")
BOOL NSIsControllerMarker(id o) { return o && o == (id)NSNoSelectionMarker; }
NSString *NSFileTypeForHFSTypeCode(uint32_t c) { char s[7] = {'\'', (char)(c >> 24), (char)(c >> 16), (char)(c >> 8), (char)c, '\'', 0}; return [NSString stringWithUTF8String:s]; }
int GetProcessForPID(int pid, void *psn) { if (psn) memset(psn, 0, 8); return -600; }   /* procNotFound */
int CopyProcessName(const void *psn, CFStringRef *n) { if (n) *n = NULL; return -600; }

/* ======================================================================= classes */
/* properties an object only carries: any setter is accepted and any getter answers nil or 0 */
static void inert_set(id self, SEL _cmd, void *v) { }
static uint64_t inert_get(id self, SEL _cmd) { return 0; }
@interface _MWInert : NSObject @end
@implementation _MWInert
+ (BOOL)resolveInstanceMethod:(SEL)s {
    const char *n = sel_getName(s); size_t l = strlen(n); const char *c = strchr(n, ':');
    if (!c) return class_addMethod(self, s, (IMP)inert_get, "Q@:");
    if (c == n + l - 1 && !strncmp(n, "set", 3)) return class_addMethod(self, s, (IMP)inert_set, "v@:@");
    return [super resolveInstanceMethod:s];
}
@end
#define INERT_OF(c, super_) @interface c : super_ @end @implementation c @end
#define INERT(c) @interface c : _MWInert @end @implementation c @end
/* The non-displaying Touch Bar model is implemented in misc.m. */
INERT(NSTouchBarItem)
@interface NSCustomTouchBarItem : NSTouchBarItem @end
@implementation NSCustomTouchBarItem - (instancetype)initWithIdentifier:(NSString *)i { return [self init]; } @end
@interface NSAppleEventManager : _MWInert @end
@implementation NSAppleEventManager
+ (instancetype)sharedAppleEventManager { static id m; return m ?: (m = [[self alloc] init]); }
/* ponytail: the only event there is: a link of the app's ('GURL') */
static id g_url_handler; static SEL g_url_sel;
- (void)setEventHandler:(id)h andSelector:(SEL)s forEventClass:(uint32_t)c andEventID:(uint32_t)i { if (c == 'GURL' && i == 'GURL') { g_url_handler = h; g_url_sel = s; } }
- (void)removeEventHandlerForEventClass:(uint32_t)c andEventID:(uint32_t)i { if (c == 'GURL' && i == 'GURL') g_url_handler = nil; }
@end
@interface NSAppleEventDescriptor : NSObject @end
@implementation NSAppleEventDescriptor { NSString *_s; }
+ (instancetype)descriptorWithString:(NSString *)s { NSAppleEventDescriptor *d = [[[self alloc] init] autorelease]; d->_s = [s copy]; return d; }
- (void)dealloc { [_s release]; [super dealloc]; }
- (NSString *)stringValue { return _s; }
- (uint32_t)eventClass { return 'GURL'; } - (uint32_t)eventID { return 'GURL'; } - (uint32_t)descriptorType { return 'utxt'; }
- (NSAppleEventDescriptor *)paramDescriptorForKeyword:(uint32_t)k { return k == '----' ? self : nil; }
- (NSAppleEventDescriptor *)descriptorForKeyword:(uint32_t)k { return [self paramDescriptorForKeyword:k]; }
- (NSAppleEventDescriptor *)attributeDescriptorForKeyword:(uint32_t)k { return nil; }
- (NSInteger)numberOfItems { return 0; }
@end
BOOL mw_apple_event_url(NSString *url) {
    if (!g_url_handler) return NO;
    NSAppleEventDescriptor *e = [NSAppleEventDescriptor descriptorWithString:url];
    ((void (*)(id, SEL, id, id))objc_msgSend)(g_url_handler, g_url_sel, e, [NSAppleEventDescriptor descriptorWithString:nil]); return YES;
}
@interface NSCache : NSObject @property (copy) NSString *name; @property NSUInteger countLimit, totalCostLimit; @property (assign) id delegate; @end
@implementation NSCache { NSMutableDictionary *_d; NSLock *_l; }   /* thread safe; past countLimit it starts over */
- (instancetype)init { if ((self = [super init])) { _d = [[NSMutableDictionary alloc] init]; _l = [[NSLock alloc] init]; } return self; }
- (void)dealloc { [_d release]; [_l release]; [_name release]; [super dealloc]; }
- (id)objectForKey:(id)k { [_l lock]; id o = k ? [[[_d objectForKey:k] retain] autorelease] : nil; [_l unlock]; return o; }
- (void)setObject:(id)o forKey:(id)k { if (!o || !k) return; [_l lock]; if (_countLimit && [_d count] >= _countLimit) [_d removeAllObjects]; [_d setObject:o forKey:k]; [_l unlock]; }
- (void)setObject:(id)o forKey:(id)k cost:(NSUInteger)c { [self setObject:o forKey:k]; }
- (void)removeObjectForKey:(id)k { [_l lock]; [_d removeObjectForKey:k]; [_l unlock]; }
- (void)removeAllObjects { [_l lock]; [_d removeAllObjects]; [_l unlock]; }
@end
/* Existing AppKit export provider retained for two-level guest bindings.
 * Public Foundation API is declared once in the public header. */
#include "durationformat_model.h"
static NSString *mw_duration_spell(uint64_t x) {
    static NSString *const small[]={@"zero",@"one",@"two",@"three",@"four",@"five",@"six",@"seven",@"eight",@"nine",@"ten",@"eleven",@"twelve",@"thirteen",@"fourteen",@"fifteen",@"sixteen",@"seventeen",@"eighteen",@"nineteen"};
    static NSString *const tens[]={@"",@"",@"twenty",@"thirty",@"forty",@"fifty",@"sixty",@"seventy",@"eighty",@"ninety"};
    if(x<20)return small[x];
    if(x<100)return x%10?[NSString stringWithFormat:@"%@-%@",tens[x/10],small[x%10]]:tens[x/10];
    return [NSString stringWithFormat:@"%llu",(unsigned long long)x];
}
@implementation NSDateComponentsFormatter
- (instancetype)init {
    if((self=[super init])) {
        _allowedUnits=NSCalendarUnitDay|NSCalendarUnitHour|NSCalendarUnitMinute|NSCalendarUnitSecond;
        _zeroFormattingBehavior=NSDateComponentsFormatterZeroFormattingBehaviorDefault;
    }
    return self;
}
- (void)dealloc { [_calendar release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)zone {
    NSDateComponentsFormatter *f=[[[self class] allocWithZone:zone] init];
    f.allowedUnits=_allowedUnits;f.unitsStyle=_unitsStyle;f.zeroFormattingBehavior=_zeroFormattingBehavior;
    f.maximumUnitCount=_maximumUnitCount;f.collapsesLargestUnit=_collapsesLargestUnit;
    f.allowsFractionalUnits=_allowsFractionalUnits;f.includesApproximationPhrase=_includesApproximationPhrase;
    f.includesTimeRemainingPhrase=_includesTimeRemainingPhrase;f.calendar=_calendar;
    return f;
}
- (NSString *)stringFromTimeInterval:(NSTimeInterval)t {
    static const NSUInteger units[]={NSCalendarUnitDay,NSCalendarUnitHour,NSCalendarUnitMinute,NSCalendarUnitSecond};
    static const char *full[]={"day","hour","minute","second"}, *shortNames[]={"day","hr","min","sec"}, *abbr[]={"d","h","m","s"};
    unsigned mask=0;for(unsigned i=0;i<4;++i)if(_allowedUnits&units[i])mask|=1u<<i;
    if(!mask&&_allowedUnits==0)mask=15; // original default four fixed units
    BOOL positional=_unitsStyle==NSDateComponentsFormatterUnitsStylePositional;
    MWDuration d;
    unsigned limit=_maximumUnitCount>0&&_maximumUnitCount<4?(unsigned)_maximumUnitCount:0;
    if(!mw_duration_parts(t,mask,(unsigned)_zeroFormattingBehavior,positional,limit,&d))return nil;
    NSMutableString *s=[NSMutableString string];
    if(_includesApproximationPhrase)[s appendString:@"About "];
    if(d.negative)[s appendString:@"-"];
    for(unsigned i=0;i<d.count;++i) {
        MWDurationPart p=d.parts[i];unsigned k=p.unit;unsigned long long n=p.amount;
        if(i) {
            BOOL daysBefore=positional&&d.parts[i-1].unit==0;
            [s appendString:positional?(daysBefore?@" ":@":"):
              (_unitsStyle==NSDateComponentsFormatterUnitsStyleAbbreviated||_unitsStyle==NSDateComponentsFormatterUnitsStyleBrief?@" ":@", ")];
        }
        if(positional) {
            if(k==0)[s appendFormat:@"%llud",n];
            else {
                BOOL afterTime=i&&d.parts[i-1].unit!=0;
                BOOL padding=_zeroFormattingBehavior!=NSDateComponentsFormatterZeroFormattingBehaviorNone;
                [s appendFormat:afterTime&&padding?@"%02llu":@"%llu",n];
            }
        } else if(_unitsStyle==NSDateComponentsFormatterUnitsStyleAbbreviated) [s appendFormat:@"%llu%s",n,abbr[k]];
        else if(_unitsStyle==NSDateComponentsFormatterUnitsStyleBrief) [s appendFormat:@"%llu%s",n,shortNames[k]];
        else if(_unitsStyle==NSDateComponentsFormatterUnitsStyleShort) [s appendFormat:@"%llu %s",n,shortNames[k]];
        else if(_unitsStyle==NSDateComponentsFormatterUnitsStyleSpellOut) [s appendFormat:@"%@ %s%s",mw_duration_spell(n),full[k],n==1?"":"s"];
        else [s appendFormat:@"%llu %s%s",n,full[k],n==1?"":"s"];
    }
    if(_includesTimeRemainingPhrase)[s appendString:@" remaining"];
    return [[s copy] autorelease];
}
- (NSString *)stringFromDate:(NSDate *)a toDate:(NSDate *)b {
    if(!a||!b)return nil;
    return [self stringFromTimeInterval:[b timeIntervalSinceDate:a]];
}
- (NSString *)stringFromDateComponents:(NSDateComponents *)c {
    if(!c)return nil;
    double t=0;NSInteger v[]={c.day,c.hour,c.minute,c.second};
    for(unsigned i=0;i<4;++i)if(v[i]!=NSDateComponentUndefined)t+=(double)v[i]*mw_duration_seconds[i];
    return [self stringFromTimeInterval:t];
}
- (NSString *)stringForObjectValue:(id)o {
    if([o isKindOfClass:[NSDateComponents class]])return [self stringFromDateComponents:o];
    return [o isKindOfClass:[NSNumber class]]?[self stringFromTimeInterval:[o doubleValue]]:nil;
}
+ (NSString *)localizedStringFromDateComponents:(NSDateComponents *)c unitsStyle:(NSDateComponentsFormatterUnitsStyle)s {
    NSDateComponentsFormatter *f=[[[self alloc]init]autorelease];f.unitsStyle=s;return [f stringFromDateComponents:c];
}
@end
/* the tabs of a settings window: a row of buttons over the chosen controller's view */
@interface NSTabViewController : NSViewController
@property (copy) NSArray *tabViewItems;
@property NSInteger selectedTabViewItemIndex, tabStyle, transitionOptions;
@property BOOL canPropagateSelectedChildViewControllerTitle;
- (void)addTabViewItem:(NSTabViewItem *)i;
- (void)insertTabViewItem:(NSTabViewItem *)i atIndex:(NSInteger)n;
- (void)removeTabViewItem:(NSTabViewItem *)i;
@end
@implementation NSTabViewController {
    NSMutableArray *_items; NSInteger _sel; NSArray *_tabChildren;
    NSSegmentedControl *_bar; NSView *_shownPage;
}
- (NSMutableArray *)_list { return _items ?: (_items = [[NSMutableArray alloc] init]); }
- (void)dealloc {
    // Clear child back-references through the existing containment API
    // before releasing the tab items and view controllers.
    for (NSInteger n = (NSInteger)self.childViewControllers.count; n > 0; --n)
        [super removeChildViewControllerAtIndex:n - 1];
    _bar.target = nil;
    [_shownPage release]; [_items release]; [_tabChildren release]; [_bar release]; [super dealloc];
}
- (void)loadView { self.view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 480, 300)] autorelease]; }
- (void)viewDidLoad { [super viewDidLoad]; [self _show]; }
- (NSArray *)tabViewItems { return [[[self _list] copy] autorelease]; }
- (NSInteger)selectedTabViewItemIndex {
    return _items.count && _sel >= 0 && (NSUInteger)_sel < _items.count ? _sel : -1;
}
- (void)_mwCheckTabItems:(NSArray *)items {
    NSMutableArray *controllers = [NSMutableArray array];
    for (NSTabViewItem *item in items) {
        if (![item isKindOfClass:[NSTabViewItem class]] ||
            ![item.viewController isKindOfClass:[NSViewController class]] ||
            item.viewController == self)
            [NSException raise:NSInvalidArgumentException format:@"A tab item needs its own view controller"];
        if ([controllers indexOfObjectIdenticalTo:item.viewController] != NSNotFound)
            [NSException raise:NSInvalidArgumentException format:@"A child view controller can appear in only one tab"];
        [controllers addObject:item.viewController];
    }
}
- (void)_mwSyncTabChildren {
    NSMutableArray *desired = [NSMutableArray array];
    for (NSTabViewItem *item in _items) [desired addObject:item.viewController];
    // Remove only the children owned by deleted tab items. Do not disturb
    // unrelated child-controller objects installed by a custom subclass.
    for (NSViewController *c in _tabChildren) {
        if ([desired indexOfObjectIdenticalTo:c] != NSNotFound) continue;
        NSUInteger i = [self.childViewControllers indexOfObjectIdenticalTo:c];
        if (i != NSNotFound) [super removeChildViewControllerAtIndex:(NSInteger)i];
    }
    // Match tab order without rebuilding the unchanged child relationships.
    for (NSUInteger i = 0; i < desired.count; ++i) {
        NSViewController *c = [desired objectAtIndex:i];
        NSArray *now = self.childViewControllers;
        if (i < now.count && [now objectAtIndex:i] == c) continue;
        NSUInteger old = [now indexOfObjectIdenticalTo:c];
        if (old != NSNotFound) [super removeChildViewControllerAtIndex:(NSInteger)old];
        [super insertChildViewController:c atIndex:(NSInteger)i];
    }
    NSArray *updated = [desired copy]; [_tabChildren release]; _tabChildren = updated;
}
- (void)_mwReplaceTabItems:(NSArray *)items {
    NSArray *next = [[(items ?: @[]) copy] autorelease];
    [self _mwCheckTabItems:next]; // validate everything before changing selection
    NSArray *previous = self.tabViewItems;
    NSInteger oldIndex = self.selectedTabViewItemIndex;
    NSTabViewItem *old = oldIndex >= 0 ? [previous objectAtIndex:(NSUInteger)oldIndex] : nil;
    NSUInteger idx = old ? [next indexOfObjectIdenticalTo:old] : NSNotFound;
    if (idx == NSNotFound && old.viewController) {
        // Replacement descriptors may still represent precisely the same page.
        for (NSUInteger i = 0; i < next.count; ++i)
            if ([(NSTabViewItem *)[next objectAtIndex:i] viewController] == old.viewController) { idx = i; break; }
    }
    // If the selected tab disappeared, choose its next neighbor, or its
    // previous neighbor if it was last. Empty controllers have no selection.
    NSInteger newIndex = next.count ? (idx != NSNotFound ? (NSInteger)idx :
        oldIndex < 0 ? 0 : MIN(oldIndex, (NSInteger)next.count - 1)) : -1;
    if (oldIndex != newIndex) [self willChangeValueForKey:@"selectedTabViewItemIndex"];
    [[self _list] setArray:next]; _sel = newIndex;
    [self _mwSyncTabChildren];
    [self _show];
    if (oldIndex != newIndex) [self didChangeValueForKey:@"selectedTabViewItemIndex"];
}
- (void)setTabViewItems:(NSArray *)a { [self _mwReplaceTabItems:a]; }
- (void)addTabViewItem:(NSTabViewItem *)i {
    [self insertTabViewItem:i atIndex:(NSInteger)[self _list].count];
}
- (void)insertTabViewItem:(NSTabViewItem *)i atIndex:(NSInteger)n {
    if (!i) [NSException raise:NSInvalidArgumentException format:@"Cannot insert a nil tab item"];
    if (n < 0 || (NSUInteger)n > [self _list].count)
        [NSException raise:NSRangeException format:@"Tab insertion index %ld out of range", (long)n];
    NSMutableArray *next = [NSMutableArray arrayWithArray:[self _list]];
    [next insertObject:i atIndex:(NSUInteger)n];
    [self _mwReplaceTabItems:next];
}
- (void)removeTabViewItem:(NSTabViewItem *)i {
    NSUInteger n = i ? [[self _list] indexOfObjectIdenticalTo:i] : NSNotFound;
    if (n == NSNotFound)
        [NSException raise:NSInvalidArgumentException format:@"The tab item does not belong to this controller"];
    NSMutableArray *next = [NSMutableArray arrayWithArray:[self _list]];
    [next removeObjectAtIndex:n];
    [self _mwReplaceTabItems:next];
}
- (void)setSelectedTabViewItemIndex:(NSInteger)n {
    // A request outside the available tabs must not index the item array.
    // Keep the current choice (or no selection in an empty controller).
    if (n < 0 || (NSUInteger)n >= _items.count) return;
    _sel = n; [self _show];
}
- (void)_pick:(NSSegmentedControl *)s { self.selectedTabViewItemIndex = s.selectedSegment; }
- (void)_show {
    if (!self.isViewLoaded) return;
    NSInteger selected = self.selectedTabViewItemIndex;
    // Remove only the bar and the previous managed page. If a surviving
    // selected page is still attached, keep its view hierarchy intact.
    _bar.target = nil; [_bar removeFromSuperview]; [_bar release]; _bar = nil;
    if (selected < 0) {
        [_shownPage removeFromSuperview]; [_shownPage release]; _shownPage = nil;
        return;
    }
    NSMutableArray *names = [NSMutableArray array];
    for (NSTabViewItem *item in _items) {
        NSString *l = item.label;
        [names addObject:l.length ? l : item.viewController.title ?: @""];
    }
    NSViewController *c = [(NSTabViewItem *)[_items objectAtIndex:(NSUInteger)selected] viewController];
    NSView *v = c.view;
    if (_shownPage != v) {
        [v retain]; [_shownPage removeFromSuperview]; [_shownPage release]; _shownPage = v;
    }
    NSSize s = c.preferredContentSize; if (s.width <= 0 || s.height <= 0) s = v.fittingSize; if (s.width <= 0 || s.height <= 0) s = v.frame.size;
    _bar = [[NSSegmentedControl segmentedControlWithLabels:names trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(_pick:)] retain];
    _bar.selectedSegment = selected;
    CGFloat bh = names.count > 1 ? 40 : 0, w = fmax(s.width, bh ? _bar.frame.size.width + 20 : 0);
    [self.view setFrameSize:NSMakeSize(w, s.height + bh)]; self.preferredContentSize = NSMakeSize(w, s.height + bh);
    if (v) {
        v.frame = NSMakeRect((w - s.width) / 2, 0, s.width, s.height);
        if (v.superview != self.view) [self.view addSubview:v];
    }
    if (bh) { [_bar setFrameOrigin:NSMakePoint(floor((w - _bar.frame.size.width) / 2), s.height + 8)]; [self.view addSubview:_bar]; }
    if (self.view.window && self.view.window.contentView == self.view) [self.view.window setContentSize:NSMakeSize(w, s.height + bh)];
}
@end
@interface NSHost : NSObject @end
@implementation NSHost   /* this computer; nothing is looked up on the network */
+ (instancetype)currentHost { static id h; return h ?: (h = [[self alloc] init]); }
+ (instancetype)hostWithName:(NSString *)n { return nil; }
+ (instancetype)hostWithAddress:(NSString *)a { return nil; }
- (NSString *)name { return [[NSProcessInfo processInfo] hostName]; }
- (NSString *)localizedName { return [self name]; }
- (NSArray *)names { NSString *n = [self name]; return n ? @[n] : @[]; }
- (NSString *)address { return @"127.0.0.1"; }
- (NSArray *)addresses { return @[@"127.0.0.1"]; }
@end
/* Ordinary path control model. Keep its textual rendering backend, but
 * represent each lexical path component and its URL independently. No
 * file lookup/opening or remote resource access is needed to do this. */
static NSString *const MWPathItemChanged=@"_MWPathControlItemChanged";
@interface NSPathControlItem ()
@property(nullable, readwrite, copy) NSURL *URL;
@end
@implementation NSPathControlItem
- (instancetype)init {
    if ((self=[super init])) _attributedTitle=[[NSAttributedString alloc] initWithString:@""];
    return self;
}
- (void)dealloc { [_attributedTitle release]; [_image release]; [_URL release]; [super dealloc]; }
- (NSString *)title { return _attributedTitle.string; }
- (void)setTitle:(NSString *)s {
    self.attributedTitle=[[[NSAttributedString alloc] initWithString:s?:@""] autorelease];
}
- (void)setAttributedTitle:(NSAttributedString *)s {
    NSAttributedString *copy=s?[s copy]:[[NSAttributedString alloc] initWithString:@""];
    [_attributedTitle release]; _attributedTitle=copy;
    [[NSNotificationCenter defaultCenter] postNotificationName:MWPathItemChanged object:self];
}
- (void)setImage:(NSImage *)i {
    if (i==_image) return;
    [i retain]; [_image release]; _image=i;
    [[NSNotificationCenter defaultCenter] postNotificationName:MWPathItemChanged object:self];
}
@end
static NSPathControlItem *mw_path_item(NSString *title,NSURL *url) {
    NSPathControlItem *item=[[[NSPathControlItem alloc] init] autorelease];
    item.title=title?:@"";item.URL=url;return item;
}
static NSURL *mw_path_parent_url(NSURLComponents *components,NSString *prefix) {
    NSURLComponents *copy=[components copy];
    copy.percentEncodedPath=prefix;
    copy.query=nil; copy.fragment=nil;
    NSURL *url=[[copy.URL retain] autorelease];
    [copy release]; return url;
}
static NSArray *mw_path_items(NSURL *url) {
    if (!url) return @[];
    NSURLComponents *parts=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES];
    if (!parts) return @[mw_path_item(url.absoluteString,url)];
    NSString *path=parts.percentEncodedPath?:@"";
    NSMutableArray *segments=[NSMutableArray array];
    for (NSString *seg in [path componentsSeparatedByString:@"/"]) if (seg.length) [segments addObject:seg];
    NSMutableArray *items=[NSMutableArray array];
    BOOL anchored=[path hasPrefix:@"/"] || parts.host.length>0 || url.isFileURL;
    NSString *prefix=anchored?@"/":@"";
    if (anchored) {
        /* Without filesystem access '/' represents the file root; for a
         * hierarchical virtual URL, the host names the virtual root. */
        NSString *name=url.isFileURL?@"/":(parts.host.length?parts.host:@"/");
        [items addObject:mw_path_item(name,segments.count?mw_path_parent_url(parts,prefix):url)];
    }
    for (NSUInteger k=0;k<segments.count;k++) {
        NSString *seg=segments[k];
        prefix=[prefix stringByAppendingString:seg];
        BOOL last=k+1==segments.count;
        NSURL *itemURL=last?url:mw_path_parent_url(parts,[prefix stringByAppendingString:@"/"]);
        [items addObject:mw_path_item(seg.stringByRemovingPercentEncoding?:seg,itemURL)];
        prefix=[prefix stringByAppendingString:@"/"];
    }
    if (!items.count) [items addObject:mw_path_item(url.absoluteString,url)];
    return items;
}
@implementation NSPathControl
@synthesize pathItems=_pathItems;
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:MWPathItemChanged object:nil];
    [_URL release]; [_pathItems release]; [_allowedTypes release]; [super dealloc];
}
- (NSArray<NSPathControlItem *> *)pathItems { return _pathItems?:@[]; }
- (NSString *)_mwPathLabel {
    if (_pathStyle==NSPathStylePopUp) return _pathItems.lastObject.title?:@"";
    NSMutableArray *titles=[NSMutableArray array];
    for (NSPathControlItem *item in _pathItems) [titles addObject:item.title?:@""];
    return [titles componentsJoinedByString:@" › "];
}
- (NSString *)stringValue { return [self _mwPathLabel]; }
- (void)_mwSyncPathText {
    [super setStringValue:[self _mwPathLabel]];
    [self invalidateIntrinsicContentSize]; self.needsDisplay=YES;
}
- (void)_mwPathItemChanged:(NSNotification *)n { [self _mwSyncPathText]; }
- (void)_mwReplacePathItems:(NSArray *)items URL:(NSURL *)url {
    NSArray *next=[items copy]; NSURL *newURL=[url copy];
    NSNotificationCenter *center=[NSNotificationCenter defaultCenter];
    [center removeObserver:self name:MWPathItemChanged object:nil];
    [_pathItems release]; _pathItems=next; [_URL release]; _URL=newURL;
    NSMutableArray *observed=[NSMutableArray array];
    for (NSPathControlItem *item in next) if ([observed indexOfObjectIdenticalTo:item]==NSNotFound) {
        [observed addObject:item];
        [center addObserver:self selector:@selector(_mwPathItemChanged:) name:MWPathItemChanged object:item];
    }
    [self _mwSyncPathText];
}
- (void)setURL:(NSURL *)u {
    if (u && ![u isKindOfClass:[NSURL class]]) {
        [NSException raise:NSInvalidArgumentException format:@"Path control URL must be an NSURL"];return;
    }
    [self _mwReplacePathItems:mw_path_items(u) URL:u];
}
- (void)setPathItems:(NSArray<NSPathControlItem *> *)items {
    if (!items || ![items isKindOfClass:[NSArray class]]) {
        [NSException raise:NSInvalidArgumentException format:@"Path items require an array; use an empty array to clear"];return;
    }
    for (id item in items) if (![item isKindOfClass:[NSPathControlItem class]]) {
        [NSException raise:NSInvalidArgumentException format:@"Path items must be NSPathControlItem objects"];return;
    }
    [self _mwReplacePathItems:items URL:items.lastObject.URL];
}
- (id)objectValue { return _URL; }
- (void)setObjectValue:(id)o {
    if (!o || [o isKindOfClass:[NSURL class]]) { self.URL=o; return; }
    if ([o isKindOfClass:[NSString class]]) { self.stringValue=o; return; }
    [NSException raise:NSInvalidArgumentException format:@"Path control value must be a URL or path string"];
}
- (void)setStringValue:(NSString *)s {
    if (!s.length) { self.URL=nil; return; }
    NSURL *u=[s hasPrefix:@"/"]?[NSURL fileURLWithPath:s isDirectory:[s hasSuffix:@"/"]]:[NSURL URLWithString:s];
    self.URL=u;
}
- (void)setPathStyle:(NSPathStyle)s {
    if (_pathStyle==s) return;
    _pathStyle=s; [self _mwSyncPathText];
}
- (NSPathControlItem *)clickedPathItem { return nil; } /* no action in progress */
@end
@interface NSCountedSet : NSMutableSet @end
@implementation NSCountedSet { NSMutableDictionary *_c; }
- (instancetype)init { if ((self = [super init])) _c = [[NSMutableDictionary alloc] init]; return self; }
- (instancetype)initWithCapacity:(NSUInteger)n { return [self init]; }
- (instancetype)initWithArray:(NSArray *)a { if ((self = [self init])) for (id o in a) [self addObject:o]; return self; }
- (instancetype)initWithSet:(NSSet *)a { return [self initWithArray:a.allObjects]; }
- (void)dealloc { [_c release]; [super dealloc]; }
- (NSUInteger)countForObject:(id)o { return [_c[o] unsignedIntegerValue]; }
- (void)addObject:(id)o { if (o) _c[o] = @([self countForObject:o] + 1); }
- (void)removeObject:(id)o { NSUInteger n = [self countForObject:o]; if (n > 1) _c[o] = @(n - 1); else if (n) [_c removeObjectForKey:o]; }
- (void)removeAllObjects { [_c removeAllObjects]; }
- (NSUInteger)count { return _c.count; }
- (id)member:(id)o { return _c[o] ? o : nil; }
- (NSEnumerator *)objectEnumerator { return [_c keyEnumerator]; }
- (NSArray *)allObjects { return _c.allKeys; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n { return [_c countByEnumeratingWithState:s objects:b count:n]; }
@end
/* an animation jumps to its end: the last value is what stays */
@interface NSAnimation : _MWInert @property (assign) id delegate; @property float currentProgress; @property NSTimeInterval duration; @end
@implementation NSAnimation
- (instancetype)initWithDuration:(NSTimeInterval)d animationCurve:(NSUInteger)c { if ((self = [self init])) _duration = d; return self; }
- (void)startAnimation { self.currentProgress = 1; if ([_delegate respondsToSelector:@selector(animationDidEnd:)]) [_delegate animationDidEnd:self]; }
- (void)stopAnimation { }
- (float)currentValue { return self.currentProgress; }
- (BOOL)isAnimating { return NO; }
- (void)addProgressMark:(float)p { }
@end
@interface CABasicAnimation : _MWInert @end
@implementation CABasicAnimation + (instancetype)animationWithKeyPath:(NSString *)k { return [[[self alloc] init] autorelease]; } + (instancetype)animation { return [self animationWithKeyPath:nil]; } @end
@interface NSDataAsset : NSObject @end
@implementation NSDataAsset - (instancetype)initWithName:(NSString *)n { [self release]; return nil; } - (instancetype)initWithName:(NSString *)n bundle:(NSBundle *)b { return [self initWithName:n]; } @end
@implementation NSColor (MWIgnoresAlpha) + (void)setIgnoresAlpha:(BOOL)i { } + (BOOL)ignoresAlpha { return NO; } + (NSUInteger)currentControlTint { return 1; } @end
int TransformProcessType(const void *psn, uint32_t type) { [NSApp setActivationPolicy:type == 1 ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyAccessory]; return 0; }
CFTypeRef CFNotificationCenterGetDistributedCenter(void) { static id c; return (CFTypeRef)(c ?: (c = [[NSObject alloc] init])); }   /* nobody posts to it */
void CFNotificationCenterAddObserver(CFTypeRef c, const void *o, void *cb, CFStringRef n, const void *obj, long b) { }
void CFNotificationCenterRemoveObserver(CFTypeRef c, const void *o, CFStringRef n, const void *obj) { }
@implementation NSString (MWUserNotifications)
+ (NSString *)localizedUserNotificationStringForKey:(NSString *)k arguments:(NSArray *)a {   /* each %@ in turn */
    NSArray *parts = [[[NSBundle mainBundle] localizedStringForKey:k value:nil table:nil] componentsSeparatedByString:@"%@"];
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 0; i < parts.count; i++) { [s appendString:parts[i]]; if (i + 1 < parts.count) [s appendString:i < a.count ? [a[i] description] : @"%@"]; }
    return s;
}
@end

/* ======================================================================= iCloud, text recognition, and what else apps name */
@interface NSUbiquitousKeyValueStore : NSObject @end
@implementation NSUbiquitousKeyValueStore   /* no iCloud: what is set stays here, and nothing arrives */
+ (instancetype)defaultStore { static id s; return s ?: (s = [[self alloc] init]); }
static NSMutableDictionary *cloud(void) { static NSMutableDictionary *d; return d ?: (d = [[NSMutableDictionary alloc] init]); }
- (id)objectForKey:(NSString *)k { return cloud()[k]; } - (void)setObject:(id)o forKey:(NSString *)k { if (o) cloud()[k] = o; else [cloud() removeObjectForKey:k]; }
- (void)removeObjectForKey:(NSString *)k { [cloud() removeObjectForKey:k]; } - (NSDictionary *)dictionaryRepresentation { return [[cloud() copy] autorelease]; }
- (NSString *)stringForKey:(NSString *)k { return cloud()[k]; } - (void)setString:(NSString *)s forKey:(NSString *)k { [self setObject:s forKey:k]; }
- (BOOL)boolForKey:(NSString *)k { return [cloud()[k] boolValue]; } - (void)setBool:(BOOL)b forKey:(NSString *)k { cloud()[k] = @(b); }
- (BOOL)synchronize { return NO; }
@end
KEY(NSUbiquitousKeyValueStoreDidChangeExternallyNotification) KEY(NSUbiquitousKeyValueStoreChangedKeysKey) KEY(NSUbiquitousKeyValueStoreChangeReasonKey)
/* Vision's text recognition: every request fails, saying so. ponytail: the host's OCR (Windows.Media.Ocr) if an app needs it */
@interface VNRequest : _MWInert @end
@implementation VNRequest - (instancetype)initWithCompletionHandler:(id)h { return [self init]; } - (NSArray *)results { return nil; } @end
INERT_OF(VNRecognizeTextRequest, VNRequest) INERT(VNRecognizedText) INERT(VNRecognizedTextObservation)
@interface VNImageRequestHandler : NSObject @end
@implementation VNImageRequestHandler
- (instancetype)initWithCGImage:(CGImageRef)i options:(NSDictionary *)o { return [self init]; } - (instancetype)initWithData:(NSData *)d options:(NSDictionary *)o { return [self init]; }
- (instancetype)initWithURL:(NSURL *)u options:(NSDictionary *)o { return [self init]; }
- (BOOL)performRequests:(NSArray *)r error:(NSError **)e { if (e) *e = [NSError errorWithDomain:@"com.apple.vis" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Text recognition is not available"}]; return NO; }
@end
INERT(NSDraggingItem) INERT(NSTextContentStorage) INERT(NSTextLayoutManager) INERT(WKContentRuleListStore)
@implementation NSToolbarItem (MWMenuForm) - (void)setMenuFormRepresentation:(id)m { } - (id)menuFormRepresentation { return nil; } @end
@interface CAMediaTimingFunction : NSObject @end
@implementation CAMediaTimingFunction
+ (instancetype)functionWithName:(NSString *)n { return [[[self alloc] init] autorelease]; }
+ (instancetype)functionWithControlPoints:(float)a :(float)b :(float)c :(float)d { return [[[self alloc] init] autorelease]; }
@end
NAME(kCAMediaTimingFunctionLinear, @"linear") NAME(kCAMediaTimingFunctionEaseIn, @"easeIn") NAME(kCAMediaTimingFunctionEaseOut, @"easeOut") NAME(kCAMediaTimingFunctionEaseInEaseOut, @"easeInEaseOut") NAME(kCAMediaTimingFunctionDefault, @"default")
NAME(kCACornerCurveContinuous, @"continuous") NAME(kCACornerCurveCircular, @"circular")
/* HTML/RTF/TIFF constants live with the pasteboard in widgets.m. */
NAME(NSPasteboardTypePDF, @"com.adobe.pdf")
NAME(NSAboutPanelOptionCredits, @"Credits") KEY(NSPresentationIntentAttributeName)
const int64_t NSURLSessionTransferSizeUnknown = -1;
/* cg.m owns the color space representation and its copy/get APIs. */

/* ======================================================================= members that recent apps set or ask for */
#define ASSOC(cls, type, get, set) @implementation cls (MW_##get) \
- (type)get { return objc_getAssociatedObject(self, @selector(get)); } - (void)set:(type)v { objc_setAssociatedObject(self, @selector(get), v, OBJC_ASSOCIATION_RETAIN); } @end
ASSOC(NSWindow, NSString *, identifier, setIdentifier)
ASSOC(NSSearchFieldCell, id, cancelButtonCell, setCancelButtonCell)
ASSOC(NSSearchFieldCell, id, searchButtonCell, setSearchButtonCell)
@implementation NSWindow (MWRecent) - (void)setTitlebarSeparatorStyle:(NSInteger)s { } - (NSInteger)titlebarSeparatorStyle { return 0; } - (void)toggleToolbarShown:(id)s { } - (void)runToolbarCustomizationPalette:(id)s { } @end
@implementation NSView (MWDragOut) - (id)beginDraggingSessionWithItems:(NSArray *)i event:(NSEvent *)e source:(id)s { return nil; } @end   /* ponytail: nothing can be dragged out of an app yet */
@implementation NSWorkspace (MWBundles) - (NSURL *)URLForApplicationWithBundleIdentifier:(NSString *)b { return [b isEqualToString:[[NSBundle mainBundle] bundleIdentifier]] ? [[NSBundle mainBundle] bundleURL] : nil; } @end
@implementation NSCursor (MWRecent) + (NSCursor *)columnResizeCursor { return [self resizeLeftRightCursor]; } + (NSCursor *)rowResizeCursor { return [self resizeUpDownCursor]; } @end
@implementation NSMenuItem (MWRecent) - (void)setAllowsAutomaticKeyEquivalentLocalization:(BOOL)f { } - (BOOL)allowsAutomaticKeyEquivalentLocalization { return NO; } - (void)setAllowsAutomaticKeyEquivalentMirroring:(BOOL)f { } - (NSString *)userKeyEquivalent { return @""; } @end
@implementation CALayer (MWRecent) - (void)setCornerCurve:(NSString *)c { } - (NSString *)cornerCurve { return kCACornerCurveCircular; } @end
@implementation NSColor (MWFills)
- (void)drawSwatchInRect:(NSRect)r { [self set]; NSRectFillUsingOperation(r, NSCompositingOperationSourceOver); }
+ (NSColor *)systemFillColor { return [[self labelColor] colorWithAlphaComponent:0.2]; } + (NSColor *)secondarySystemFillColor { return [[self labelColor] colorWithAlphaComponent:0.15]; }
+ (NSColor *)tertiarySystemFillColor { return [[self labelColor] colorWithAlphaComponent:0.1]; } + (NSColor *)quaternarySystemFillColor { return [[self labelColor] colorWithAlphaComponent:0.06]; }
@end
@implementation NSAppleEventManager (MWCurrent) - (id)currentAppleEvent { return nil; } - (id)currentReplyAppleEvent { return nil; } @end
@implementation NSAttributedString (MWDocuments)   /* ponytail: no RTF or HTML reader: nil, as for data that cannot be read */
- (instancetype)initWithRTF:(NSData *)d documentAttributes:(NSDictionary **)a { [self release]; return nil; }
- (instancetype)initWithHTML:(NSData *)d documentAttributes:(NSDictionary **)a { [self release]; return nil; }
@end
@implementation NSTextView (MWTextKit2) - (instancetype)initUsingTextLayoutManager:(BOOL)f { return [self initWithFrame:NSZeroRect]; } @end
@implementation NSApplication (MWTargets) - (id)supplementalTargetForAction:(SEL)a sender:(id)s { return nil; } @end
@implementation NSNumberFormatter (MWRange) - (void)setMinimum:(NSNumber *)n { objc_setAssociatedObject(self, @selector(minimum), n, OBJC_ASSOCIATION_RETAIN); } - (NSNumber *)minimum { return objc_getAssociatedObject(self, @selector(minimum)); }
- (void)setMaximum:(NSNumber *)n { objc_setAssociatedObject(self, @selector(maximum), n, OBJC_ASSOCIATION_RETAIN); } - (NSNumber *)maximum { return objc_getAssociatedObject(self, @selector(maximum)); } @end
@implementation NSObject (MWClassName) - (NSString *)className { return NSStringFromClass([self class]); } @end

/* ======================================================================= Carbon events: only global hot keys are ever sent
 * (RegisterEventHotKey, which shortcut libraries still use) */
typedef struct { uint32_t cls, kind; uint64_t key; } _MWCarbonEvent;
typedef struct { int (*fn)(void *, void *, void *); void *user; uint32_t kinds; } _MWCarbonHandler;   /* kinds: a bit for each keyboard event */
enum { HOTKEYS = 64, HANDLERS = 32 };
static uint64_t g_hot[HOTKEYS]; static BOOL g_hot_on[HOTKEYS];   /* the app's EventHotKeyID of each host id - 1 */
static _MWCarbonHandler g_handlers[HANDLERS];
static char g_event_target[16];
void *GetEventDispatcherTarget(void) { return g_event_target; }
void *GetApplicationEventTarget(void) { return g_event_target; }
static uint32_t kinds_of(unsigned long n, const uint32_t *t) { uint32_t k = 0; for (unsigned long i = 0; i < n; i++) if (t[2 * i] == 'keyb' && t[2 * i + 1] < 32) k |= 1u << t[2 * i + 1]; return k; }
int InstallEventHandler(void *target, void *handler, unsigned long n, const uint32_t *types, void *user, void **out) {
    for (int i = 0; i < HANDLERS; i++) if (!g_handlers[i].fn) {
        g_handlers[i] = (_MWCarbonHandler){handler, user, kinds_of(n, types)};
        if (out) *out = &g_handlers[i];
        return 0;
    }
    return -108;   /* memFullErr */
}
int RemoveEventHandler(_MWCarbonHandler *h) { if (h) h->fn = NULL; return 0; }
int AddEventTypesToHandler(_MWCarbonHandler *h, unsigned long n, const uint32_t *types) { if (h) h->kinds |= kinds_of(n, types); return 0; }
int RemoveEventTypesFromHandler(_MWCarbonHandler *h, unsigned long n, const uint32_t *types) { if (h) h->kinds &= ~kinds_of(n, types); return 0; }
int RegisterEventHotKey(uint32_t key, uint32_t mods, uint64_t id, void *target, uint32_t opts, void **out) {
    if (out) *out = NULL;
    uint64_t m = (mods & 0x100 ? UI_MOD_COMMAND : 0) | (mods & 0x200 ? UI_MOD_SHIFT : 0) | (mods & 0x800 ? UI_MOD_OPTION : 0) | (mods & 0x1000 ? UI_MOD_CONTROL : 0);
    for (int i = 0; i < HOTKEYS; i++) if (!g_hot_on[i]) {
        if (ui(UI_HOTKEY, (uint64_t)i + 1, key, m, 0, 0) != 1) return -9878;   /* eventHotKeyExistsErr */
        g_hot_on[i] = YES; g_hot[i] = id;
        if (out) *out = &g_hot[i];
        return 0;
    }
    return -9879;   /* eventHotKeyInvalidErr */
}
int UnregisterEventHotKey(void *ref) {
    long i = ref ? (uint64_t *)ref - g_hot : -1;
    if (i < 0 || i >= HOTKEYS || !g_hot_on[i]) return -9879;
    g_hot_on[i] = NO; ui(UI_HOTKEY, (uint64_t)i + 1, ~0ull, 0, 0, 0);
    return 0;
}
void mw_hotkey_event(uint32_t id, BOOL down) {
    if (!id || id > HOTKEYS || !g_hot_on[id - 1]) return;
    _MWCarbonEvent e = {'keyb', down ? 5 : 6, g_hot[id - 1]};   /* kEventHotKeyPressed, kEventHotKeyReleased */
    for (int i = HANDLERS - 1; i >= 0; i--) if (g_handlers[i].fn && (g_handlers[i].kinds >> e.kind & 1) && g_handlers[i].fn(NULL, &e, g_handlers[i].user) == 0) return;   /* the newest first, until one handles it */
}
uint32_t GetEventClass(const _MWCarbonEvent *e) { return e ? e->cls : 0; }
uint32_t GetEventKind(const _MWCarbonEvent *e) { return e ? e->kind : 0; }
int GetEventParameter(const _MWCarbonEvent *e, uint32_t name, uint32_t type, uint32_t *outType, unsigned long size, unsigned long *outSize, void *out) {
    if (!e || name != '----' || type != 'hkid') return -9870;   /* eventParameterNotFoundErr */
    if (outType) *outType = type;
    if (outSize) *outSize = 8;
    if (out) { if (size < 8) return -9873; memcpy(out, &e->key, 8); }
    return 0;
}
