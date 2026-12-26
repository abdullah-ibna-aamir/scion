/* Deterministic synthetic input only. Never read keys, change keyboards,
 * display a window, or assume the active layout maps a Latin letter. */
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #expr); return 1; } } while (0)

extern CFStringRef const kTISPropertyInputSourceID, kTISPropertyLocalizedName;
extern CFStringRef const kTISPropertyInputSourceLanguages, kTISPropertyUnicodeKeyLayoutData;
extern CFStringRef const kTISPropertyInputSourceIsASCIICapable, kTISPropertyInputSourceIsSelected;
extern CFStringRef const kTISPropertyInputSourceIsEnabled;
extern CFTypeRef TISCopyCurrentKeyboardLayoutInputSource(void);
extern CFTypeRef TISCopyCurrentKeyboardInputSource(void);
extern CFTypeRef TISCopyCurrentASCIICapableKeyboardLayoutInputSource(void);
extern CFTypeRef TISCopyCurrentASCIICapableKeyboardInputSource(void);
extern CFArrayRef TISCreateASCIICapableInputSourceList(void);
extern CFTypeRef TISGetInputSourceProperty(CFTypeRef source, CFStringRef key);
extern CFDataRef CFDataCreate(CFAllocatorRef, const uint8_t *, CFIndex);
extern CFIndex CFDataGetLength(CFDataRef);
extern const uint8_t *CFDataGetBytePtr(CFDataRef);
extern uint8_t LMGetKbdType(void), LMGetKbdLast(void);
extern uint32_t GetCurrentKeyModifiers(void);
extern int32_t UCKeyTranslate(const void *, uint16_t, uint16_t, uint32_t, uint32_t,
                             uint32_t, uint32_t *, unsigned long, unsigned long *, uint16_t *);

static int testKeyboard(void) {
    /* Query only the fixture's existing guest event state, not desktop input. */
    NSEventModifierFlags flags = [NSEvent modifierFlags];
    uint32_t expectedModifiers = (flags & NSEventModifierFlagCommand ? 0x0100 : 0) |
        (flags & NSEventModifierFlagShift ? 0x0200 : 0) |
        (flags & NSEventModifierFlagCapsLock ? 0x0400 : 0) |
        (flags & NSEventModifierFlagOption ? 0x0800 : 0) |
        (flags & NSEventModifierFlagControl ? 0x1000 : 0);
    CHECK(GetCurrentKeyModifiers() == expectedModifiers);
    CHECK(dlsym(RTLD_DEFAULT, "CFDataGetBytePtr") == (void *)CFDataGetBytePtr);
    CHECK(dlsym(RTLD_DEFAULT, "UCKeyTranslate") == (void *)UCKeyTranslate);
    CHECK(dlsym(RTLD_DEFAULT, "TISCopyCurrentASCIICapableKeyboardLayoutInputSource") ==
          (void *)TISCopyCurrentASCIICapableKeyboardLayoutInputSource);
    uint8_t sample[] = { 1, 0, 2, 3 };
    CFDataRef data = CFDataCreate(NULL, sample, sizeof(sample));
    CHECK(data && CFDataGetLength(data) == 4);
    sample[0] = 9;
    const uint8_t *copy = CFDataGetBytePtr(data);
    CHECK(copy && copy[0] == 1 && copy[1] == 0 && copy[2] == 2 && copy[3] == 3);
    CFRelease(data);
    CHECK(!CFDataCreate(NULL, NULL, 1) && !CFDataCreate(NULL, sample, -1));
    data = CFDataCreate(NULL, NULL, 0);
    CHECK(data && !CFDataGetLength(data));
    CFRelease(data);

    CFTypeRef source = TISCopyCurrentKeyboardLayoutInputSource();
    CFTypeRef input = TISCopyCurrentKeyboardInputSource();
    CHECK(source && input);
    for (id item in @[(__bridge id)source, (__bridge id)input]) {
        CFTypeRef current = (__bridge CFTypeRef)item;
        NSString *identifier = (__bridge NSString *)TISGetInputSourceProperty(current, kTISPropertyInputSourceID);
        NSString *name = (__bridge NSString *)TISGetInputSourceProperty(current, kTISPropertyLocalizedName);
        NSArray *languages = (__bridge NSArray *)TISGetInputSourceProperty(current, kTISPropertyInputSourceLanguages);
        CHECK([identifier isKindOfClass:[NSString class]] && identifier.length);
        CHECK([name isKindOfClass:[NSString class]] && name.length);
        CHECK([languages isKindOfClass:[NSArray class]] && languages.count);
        CHECK(TISGetInputSourceProperty(current, kTISPropertyInputSourceIsSelected) == kCFBooleanTrue);
        CHECK(TISGetInputSourceProperty(current, kTISPropertyInputSourceIsEnabled) == kCFBooleanTrue);
        for (NSString *language in languages)
            CHECK([language isKindOfClass:[NSString class]] && language.length);
        CHECK(!TISGetInputSourceProperty(current, (__bridge CFStringRef)@"fixture.unknown"));
    }
    CFDataRef layout = (CFDataRef)TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
    CHECK(layout && CFDataGetLength(layout) >= 16);
    const uint8_t *bytes = CFDataGetBytePtr(layout);
    CHECK(bytes && bytes == [(__bridge NSData *)layout bytes]);
    uint32_t type = LMGetKbdType();
    CHECK(type && LMGetKbdLast() == type);
    uint16_t output[] = { 0xcafe, 0xbeef };
    uint32_t dead = 0;
    unsigned long count = ~0UL;
    enum { space = 0x31, down = 0, display = 3, noDeadKeys = 1, paramErr = -50 };
    CHECK(!UCKeyTranslate(bytes, space, down, 0, type, noDeadKeys, &dead, 1, &count, output));
    CHECK(!dead && count == 1 && (output[0] == 0x20 || output[0] == 0x3000) && output[1] == 0xbeef);
    uint16_t expected = output[0];
    output[0] = 0xcafe;
    CHECK(!UCKeyTranslate(bytes, space, display, 0, type, noDeadKeys, NULL, 1, &count, output));
    CHECK(count == 1 && output[0] == expected && output[1] == 0xbeef);

    uint64_t invalid[2] = { 0, 0 };
    output[0] = 0xcafe;
    CHECK(UCKeyTranslate(invalid, space, down, 0, type, 0, &dead, 1, &count, output) == paramErr && !count);
    memcpy(invalid, bytes, sizeof invalid);
    invalid[1] ^= 1;
    CHECK(UCKeyTranslate(invalid, space, down, 0, type, 0, &dead, 1, &count, output) == paramErr && !count);
    CHECK(UCKeyTranslate(NULL, space, down, 0, type, 0, &dead, 1, &count, output) == paramErr);
    CHECK(UCKeyTranslate(bytes, 128, down, 0, type, 0, &dead, 1, &count, output) == paramErr);
    CHECK(UCKeyTranslate(bytes, space, 4, 0, type, 0, &dead, 1, &count, output) == paramErr);
    CHECK(UCKeyTranslate(bytes, space, down, 0, type, 0, &dead, 0, &count, output) == paramErr);
    CHECK(UCKeyTranslate(bytes, space, down, 0, type, 0, &dead, 1, NULL, output) == paramErr);
    CHECK(UCKeyTranslate(bytes, space, down, 0, type, 0, &dead, 1, &count, NULL) == paramErr);
    CHECK(!count && output[0] == 0xcafe && output[1] == 0xbeef);

    CFArrayRef layouts = TISCreateASCIICapableInputSourceList();
    CHECK(layouts && CFArrayGetCount(layouts) <= 64);
    CFTypeRef asciiLayout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
    CFTypeRef asciiInput = TISCopyCurrentASCIICapableKeyboardInputSource();
    NSMutableSet *identifiers = [NSMutableSet set];
    for (CFIndex i = 0; i < CFArrayGetCount(layouts); ++i) {
        CFTypeRef item = CFArrayGetValueAtIndex(layouts, i);
        CHECK(TISGetInputSourceProperty(item, kTISPropertyInputSourceIsASCIICapable) == kCFBooleanTrue);
        CHECK(TISGetInputSourceProperty(item, kTISPropertyInputSourceIsEnabled) == kCFBooleanTrue);
        NSString *identifier = (__bridge NSString *)TISGetInputSourceProperty(item, kTISPropertyInputSourceID);
        CHECK(identifier.length && ![identifiers containsObject:identifier]);
        [identifiers addObject:identifier];
        CFDataRef token = (CFDataRef)TISGetInputSourceProperty(item, kTISPropertyUnicodeKeyLayoutData);
        CHECK(token && CFDataGetLength(token) >= 16);
        CHECK(!UCKeyTranslate(CFDataGetBytePtr(token), space, down, 0, type, noDeadKeys,
                              &dead, 1, &count, output));
        CHECK(!dead && count == 1 && output[0] == ' ' && output[1] == 0xbeef);
    }
    if (CFArrayGetCount(layouts)) {
        CHECK(asciiLayout && asciiInput);
        for (id obj in @[(__bridge id)asciiLayout, (__bridge id)asciiInput]) {
            CFTypeRef identifier = TISGetInputSourceProperty((__bridge CFTypeRef)obj, kTISPropertyInputSourceID);
            CHECK([identifiers containsObject:(__bridge id)identifier]);
        }
        CFRelease(asciiLayout);
        CFRelease(asciiInput);
    } else CHECK(!asciiLayout && !asciiInput);
    CFRelease(layouts);
    CFRelease(input);
    CFRelease(source);
    return 0;
}

extern NSString *const NSTouchBarItemIdentifierOtherItemsProxy, *const NSTouchBarItemIdentifierFixedSpaceSmall;
extern NSString *const NSTouchBarItemIdentifierFixedSpaceLarge, *const NSTouchBarItemIdentifierFlexibleSpace;
extern NSString *const NSTouchBarItemIdentifierCandidateList, *const NSTouchBarItemIdentifierCharacterPicker;
@interface NSTouchBar : NSObject
@property(assign) id delegate;
@property(copy) NSArray *defaultItemIdentifiers, *customizationAllowedItemIdentifiers, *customizationRequiredItemIdentifiers;
@property(copy) NSString *principalItemIdentifier, *escapeKeyReplacementItemIdentifier, *customizationIdentifier;
@property(copy) NSSet *templateItems;
- (BOOL)isVisible;
- (NSArray *)itemIdentifiers;
- (id)itemForIdentifier:(NSString *)identifier;
@end
@interface NSResponder (FixtureTouchBar)
@property(strong) NSTouchBar *touchBar;
- (NSTouchBar *)makeTouchBar;
@end
@interface FixtureItem : NSObject
@property(copy) NSString *identifier;
@end
@implementation FixtureItem
@end

@interface FixtureResponder : NSResponder
@property NSUInteger created, requests;
@property(strong) FixtureItem *provided;
@end
@implementation FixtureResponder
- (NSTouchBar *)makeTouchBar {
    ++_created;
    return [NSTouchBar new];
}
- (id)touchBar:(NSTouchBar *)bar makeItemForIdentifier:(NSString *)identifier {
    ++_requests;
    return bar == self.touchBar && [identifier isEqual:_provided.identifier] ? _provided : nil;
}
@end

static int testTouchBar(void) {
    NSResponder *plain = [NSResponder new];
    CHECK(!plain.touchBar);
    FixtureResponder *owner = [FixtureResponder new];
    CHECK(owner.created == 0);
    NSTouchBar *bar = owner.touchBar;
    CHECK(bar && owner.touchBar == bar && owner.created == 1 && !bar.isVisible);
    CHECK(!bar.itemIdentifiers.count && ![bar itemForIdentifier:nil]);
    NSArray *builtins = @[NSTouchBarItemIdentifierOtherItemsProxy, NSTouchBarItemIdentifierFixedSpaceSmall,
                          NSTouchBarItemIdentifierFixedSpaceLarge, NSTouchBarItemIdentifierFlexibleSpace,
                          NSTouchBarItemIdentifierCandidateList, NSTouchBarItemIdentifierCharacterPicker];
    CHECK([NSSet setWithArray:builtins].count == 6);
    for (NSString *name in builtins) CHECK([name isKindOfClass:[NSString class]] && name.length);
    FixtureItem *preset = [FixtureItem new];
    preset.identifier = @"fixture.template";
    owner.provided = [FixtureItem new];
    owner.provided.identifier = @"fixture.delegate";
    NSArray *ids = @[preset.identifier, NSTouchBarItemIdentifierFlexibleSpace, owner.provided.identifier];
    NSMutableArray *edited = [ids mutableCopy];
    bar.defaultItemIdentifiers = edited;
    bar.customizationAllowedItemIdentifiers = edited;
    bar.customizationRequiredItemIdentifiers = @[preset.identifier];
    [edited removeAllObjects];
    CHECK([bar.defaultItemIdentifiers isEqualToArray:ids] && [bar.itemIdentifiers isEqualToArray:ids]);
    CHECK([bar.customizationAllowedItemIdentifiers isEqualToArray:ids]);
    CHECK([bar.customizationRequiredItemIdentifiers isEqualToArray:@[preset.identifier]]);
    bar.principalItemIdentifier = owner.provided.identifier;
    bar.escapeKeyReplacementItemIdentifier = preset.identifier;
    bar.customizationIdentifier = @"fixture.custom";
    CHECK([bar.principalItemIdentifier isEqual:owner.provided.identifier]);
    CHECK([bar.escapeKeyReplacementItemIdentifier isEqual:preset.identifier]);
    CHECK([bar.customizationIdentifier isEqual:@"fixture.custom"]);
    bar.templateItems = [NSSet setWithObject:preset];
    bar.delegate = owner;
    CHECK([bar itemForIdentifier:preset.identifier] == preset && !owner.requests);
    CHECK([bar itemForIdentifier:owner.provided.identifier] == owner.provided && owner.requests == 1);
    CHECK(![bar itemForIdentifier:@"fixture.unknown"] && owner.requests == 2);
    bar.delegate = nil;
    CHECK(![bar itemForIdentifier:owner.provided.identifier] && !bar.isVisible);
    NSTouchBar *replacement = [NSTouchBar new];
    owner.touchBar = replacement;
    CHECK(owner.touchBar == replacement && owner.created == 1 && !plain.touchBar);
    owner.touchBar = nil;
    NSTouchBar *fresh = owner.touchBar;
    CHECK(fresh && fresh != bar && fresh != replacement && owner.created == 2 && !fresh.isVisible);
    return 0;
}

int main(void) {
    @autoreleasepool {
        if (testKeyboard() || testTouchBar()) return 1;
        puts("KEYBOARD OK: layout list, synthetic space, errors and Touch Bar model");
    }
    return 0;
}
