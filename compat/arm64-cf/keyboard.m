/* Carbon Text Input Sources. Each copy snapshots a layout handle and
 * metadata. The data property is an opaque token for Scion UCKeyTranslate,
 * not a serialized Apple 'uchr' table. No keyboard events are captured.
 *
 * Up to 64 loaded Windows layouts are considered for ASCII input. The
 * alphabet/digits/space test allows regional key positions and modifiers.
 * Selection prefers the current layout, then the most recent qualifying
 * layout seen by this process. Windows IME composition, Apple input-method
 * sources and per-user layout history are outside this bridge. */
#import <Foundation/Foundation.h>
#include "../../src/uibridge.h"
extern int64_t _scion_ui(int, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);
extern int scion_list_keyboards(MwKeyLayout *, unsigned);
extern void *calloc(size_t, size_t);
extern void free(void *);

NSString *const kTISPropertyInputSourceID = @"TISPropertyInputSourceID";
NSString *const kTISPropertyInputSourceLanguages = @"TISPropertyInputSourceLanguages";
NSString *const kTISPropertyInputSourceIsASCIICapable = @"TISPropertyInputSourceIsASCIICapable";
NSString *const kTISPropertyInputSourceIsSelected = @"TISPropertyInputSourceIsSelected";
NSString *const kTISPropertyInputSourceIsEnabled = @"TISPropertyInputSourceIsEnabled";
NSString *const kTISPropertyLocalizedName = @"TISPropertyLocalizedName";
NSString *const kTISPropertyUnicodeKeyLayoutData = @"TISPropertyUnicodeKeyLayoutData";
NSString *const kTISNotifySelectedKeyboardInputSourceChanged = @"com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged";
typedef struct { uint64_t magic, hkl; } LayoutToken;
#define LAYOUT_ID 0x5343494f4e4b4244ULL

static id snapshot(const MwKeyLayout *layout, BOOL selected, BOOL ascii) {
    if (!layout->id_value || !*layout->locale) return nil;
    NSString *locale = [NSString stringWithUTF8String:layout->locale];
    unsigned length = 0;
    while (length < 128 && layout->label[length]) ++length;
    NSString *title = length ? [NSString stringWithCharacters:layout->label length:length] : locale;
    NSString *identifier = [NSString stringWithFormat:@"org.scion.keyboard.%08x", (unsigned)layout->id_value];
    LayoutToken token = {LAYOUT_ID ^ layout->id_value, layout->id_value};
    NSData *data = [NSData dataWithBytes:&token length:sizeof(token)];
    if (!locale || !identifier || !data) return nil;
    return @{ kTISPropertyInputSourceID: identifier, kTISPropertyLocalizedName: title ?: locale,
              kTISPropertyInputSourceIsASCIICapable: [NSNumber numberWithBool:ascii],
              kTISPropertyInputSourceIsSelected: [NSNumber numberWithBool:selected],
              kTISPropertyInputSourceIsEnabled: [NSNumber numberWithBool:YES],
              kTISPropertyInputSourceLanguages: @[locale], kTISPropertyUnicodeKeyLayoutData: data };
}

id TISCopyCurrentKeyboardLayoutInputSource(void) {
    MwKeyLayout current = {0}, preferred = {0};
    if (!_scion_ui(UI_KEY_LAYOUT,(uintptr_t)&current,0,0,0,0)) return nil;
    BOOL ascii = scion_list_keyboards(&preferred, 1) > 0 && current.id_value == preferred.id_value;
    return [snapshot(&current, YES, ascii) retain];
}
id TISCopyCurrentKeyboardInputSource(void) { return TISCopyCurrentKeyboardLayoutInputSource(); }
id TISCopyCurrentASCIICapableKeyboardLayoutInputSource(void) {
    MwKeyLayout current = {0}, preferred = {0};
    if (scion_list_keyboards(&preferred, 1) != 1) return nil;
    _scion_ui(UI_KEY_LAYOUT,(uintptr_t)&current,0,0,0,0);
    return [snapshot(&preferred, current.id_value == preferred.id_value, YES) retain];
}
id TISCopyCurrentASCIICapableKeyboardInputSource(void) {
    return TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
}
CFArrayRef TISCreateASCIICapableInputSourceList(void) {
    enum { maxLayouts = 64 };
    MwKeyLayout *layouts = calloc(maxLayouts, sizeof(*layouts));
    if (!layouts) return NULL;
    int count = scion_list_keyboards(layouts, maxLayouts);
    if (count < 0 || count > maxLayouts) { free(layouts); return NULL; }
    MwKeyLayout current = {0};
    _scion_ui(UI_KEY_LAYOUT,(uintptr_t)&current,0,0,0,0);
    NSMutableArray *list = [NSMutableArray array];
    for (int i = 0; i < count; ++i) {
        id source = snapshot(&layouts[i], current.id_value == layouts[i].id_value, YES);
        if (source) [list addObject:source];
    }
    free(layouts);
    return (CFArrayRef)[list copy];
}
id TISGetInputSourceProperty(id source, id key) { return key ? [source objectForKey:key] : nil; }
/* ANSI virtual geometry. A Windows keyboard has no ADB device ID. */
uint8_t LMGetKbdType(void) { return 40; }
uint8_t LMGetKbdLast(void) { return LMGetKbdType(); }

int UCKeyTranslate(const void *layout, uint16_t code, uint16_t action, uint32_t mods,
                   uint32_t kbd, uint32_t opts, uint32_t *dead, unsigned long cap,
                   unsigned long *length, uint16_t *out) {
    (void)kbd;
    if (!length) return -50;
    *length = 0;
    if (!layout || !out || !cap || action > 3 || code > 127) return -50;
    LayoutToken token;
    __builtin_memcpy(&token,layout,sizeof token);
    if (!token.hkl || (token.magic ^ token.hkl) != LAYOUT_ID) return -50;
    uint16_t text[8] = {0};
    int n = (int)_scion_ui(UI_KEY_TRANSLATE, token.hkl, code, mods, (uintptr_t)text, 0);
    uint32_t previous = dead ? *dead : 0;
    if (dead) *dead = 0;
    if (n < 0) {
        if (!(opts & 1) && dead) { *dead = text[0]; return 0; }
        n = 1;
    }
    if (n > 8) return -50;
    if (previous && previous <= 0xffff) {
        if (n == 1 && text[0] == ' ') n = 0;
        if ((unsigned long)n + 1 > cap) return -25340;
        *out++ = (uint16_t)previous;
        ++*length;
    }
    if (*length + (unsigned long)n > cap) return -25340;
    for (int i = 0; i < n; ++i) out[i] = text[i];
    *length += (unsigned long)n;
    return 0;
}
