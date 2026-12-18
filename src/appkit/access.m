/* access.m — what a screen reader is told of the app's windows (UI_AX): every control and text there is, with its name, value and
 * state, as a list the host turns into UI Automation (Windows) or AT-SPI (Linux). Nothing is gathered until one asks.
 * ponytail: only what is in view, and an app's own accessibility elements (NSAccessibilityElement) that are not views are not seen */
#import "internal.h"
#import <objc/runtime.h>

@interface NSObject (MWAX)
- (NSArray *)_mwAX;                       /* SwiftUI's host view (Access.swift) */
- (void)_mwAXDo:(NSInteger)what to:(NSInteger)i;
- (NSInteger)_mwButtonType; - (NSString *)accessibilityRole; - (BOOL)accessibilityPerformPress; - (NSString *)placeholderString; - (NSString *)_mwText:(id)v cell:(id)c; - (BOOL)_mwViewBased;
@end
static BOOL g_ax;
static char k_id, k_sent;
static uint32_t view_id(NSView *v) {
    static uint32_t next; NSNumber *n = objc_getAssociatedObject(v, &k_id);
    if (!n) { n = @(++next); objc_setAssociatedObject(v, &k_id, n, OBJC_ASSOCIATION_RETAIN); }
    return n.unsignedIntValue;
}
typedef struct { NSMutableString *s; NSWindow *w; CGFloat scale, height; } Out;
static NSString *clean(id x) {
    NSString *s = [x isKindOfClass:[NSAttributedString class]] ? [x string] : [x isKindOfClass:[NSString class]] ? x : [x respondsToSelector:@selector(stringValue)] ? [x stringValue] : @"";
    return [[s stringByReplacingOccurrencesOfString:@"\x1f" withString:@" "] stringByReplacingOccurrencesOfString:@"\n" withString:@"\x1e"];   /* (\x1e: a new line) */
}
/* r: window coordinates */
static void emit(Out *o, uint64_t nid, int level, int role, int flags, NSRect r, id name, id value, id help, double lo, double hi, NSRange sel) {
    [o->s appendFormat:@"%llu\x1f%d\x1f%d\x1f%d\x1f%d\x1f%d\x1f%d\x1f%d\x1f%@\x1f%@\x1f%@\x1f%g\x1f%g\x1f%lu\x1f%lu\n", (unsigned long long)nid, level, role, flags, (int)lround(r.origin.x * o->scale),
        (int)lround((o->height - NSMaxY(r)) * o->scale), (int)lround(r.size.width * o->scale), (int)lround(r.size.height * o->scale), clean(name), clean(value), clean(help), lo, hi,
        (unsigned long)sel.location, (unsigned long)sel.length];
}
static int role_named(NSString *r) {
    static NSDictionary *d; if (!d) d = [@{@"AXButton": @(UI_AXR_BUTTON), @"AXStaticText": @(UI_AXR_TEXT), @"AXCheckBox": @(UI_AXR_CHECK), @"AXRadioButton": @(UI_AXR_RADIO), @"AXTextField": @(UI_AXR_EDIT),
        @"AXTextArea": @(UI_AXR_EDIT), @"AXSlider": @(UI_AXR_SLIDER), @"AXImage": @(UI_AXR_IMAGE), @"AXPopUpButton": @(UI_AXR_POPUP), @"AXLink": @(UI_AXR_LINK), @"AXList": @(UI_AXR_LIST), @"AXTable": @(UI_AXR_LIST),
        @"AXOutline": @(UI_AXR_LIST), @"AXRow": @(UI_AXR_ROW), @"AXProgressIndicator": @(UI_AXR_PROGRESS), @"AXGroup": @(UI_AXR_GROUP)} retain];
    NSNumber *n = r ? d[r] : nil; return n ? n.intValue : -1;
}
static void walk(Out *o, NSView *v, int level) {
    if (v.isHidden || v.alphaValue <= 0) return;
    NSRect seen = v.visibleRect; if (seen.size.width <= 0 || seen.size.height <= 0) return;
    NSRect r = [v convertRect:v.bounds toView:nil]; uint64_t nid = (uint64_t)view_id(v) << 16;
    id name = v.accessibilityLabel.length ? v.accessibilityLabel : v.accessibilityTitle, value = v.accessibilityValue, help = v.accessibilityHelp.length ? v.accessibilityHelp : v.toolTip;
    NSResponder *fr = o->w.firstResponder; BOOL focused = fr == v; int f = 0, role = -1; double lo = 0, hi = 0; NSRange sel = {0, 0}; BOOL leaf = YES;
    if ([v isKindOfClass:[NSControl class]] && !((NSControl *)v).isEnabled) f |= UI_AXF_DISABLED;
    if ([v isKindOfClass:[NSPopUpButton class]]) { role = UI_AXR_POPUP; f |= UI_AXF_PRESS; if (!value) value = ((NSPopUpButton *)v).titleOfSelectedItem; }
    else if ([v isKindOfClass:[NSSwitch class]]) { role = UI_AXR_SWITCH; f |= UI_AXF_PRESS | (((NSSwitch *)v).state ? UI_AXF_ON : 0); }
    else if ([v isKindOfClass:[NSButton class]]) {
        NSButton *b = (NSButton *)v; NSInteger t = [b _mwButtonType];
        role = t == NSButtonTypeRadio ? UI_AXR_RADIO : t == NSButtonTypeSwitch ? UI_AXR_CHECK : UI_AXR_BUTTON; f |= UI_AXF_PRESS;
        if (role != UI_AXR_BUTTON) f |= b.state == NSControlStateValueOn ? UI_AXF_ON : b.state == NSControlStateValueMixed ? UI_AXF_MIXED : 0;
        if (!name) name = b.title.length ? b.title : b.image.accessibilityDescription;
    } else if ([v isKindOfClass:[NSTextField class]]) {
        NSTextField *t = (NSTextField *)v; BOOL edit = t.isEditable; role = edit ? UI_AXR_EDIT : UI_AXR_TEXT; NSText *e = t.currentEditor;
        if (e && (fr == e || focused)) { focused = YES; sel = e.selectedRange; }
        NSString *s = e ? e.string : t.stringValue;
        if ([t isKindOfClass:[NSSecureTextField class]]) { f |= UI_AXF_SECRET; s = [@"" stringByPaddingToLength:s.length withString:@"\u2022" startingAtIndex:0]; }
        if (edit) { value = s; if (!name) name = t.placeholderString; f |= UI_AXF_FOCUSABLE; }
        else { if (!name) name = s; if (![name length]) return; }
    } else if ([v isKindOfClass:[NSTextView class]]) {
        NSTextView *t = (NSTextView *)v; role = UI_AXR_EDIT; value = t.string; sel = t.selectedRange; f |= UI_AXF_LINES | UI_AXF_FOCUSABLE | (t.isEditable ? 0 : UI_AXF_READONLY);
    } else if ([v isKindOfClass:[NSSlider class]]) { NSSlider *s = (NSSlider *)v; role = UI_AXR_SLIDER; value = value ?: [NSString stringWithFormat:@"%g", s.doubleValue]; lo = s.minValue; hi = s.maxValue; }
    else if ([v isKindOfClass:[NSProgressIndicator class]]) {
        NSProgressIndicator *p = (NSProgressIndicator *)v; role = UI_AXR_PROGRESS; lo = p.minValue; hi = p.maxValue; if (!p.isIndeterminate) value = [NSString stringWithFormat:@"%g", p.doubleValue];
    } else if ([v isKindOfClass:[NSImageView class]]) { role = UI_AXR_IMAGE; if (!name) name = ((NSImageView *)v).image.accessibilityDescription; if (![name length]) return; }
    else if ([v isKindOfClass:[NSSegmentedControl class]]) {
        NSSegmentedControl *g = (NSSegmentedControl *)v; NSInteger n = g.segmentCount;
        emit(o, nid, level, UI_AXR_GROUP, f, r, name, nil, help, 0, 0, sel);
        for (NSInteger i = 0; i < n; i++) emit(o, nid + 1 + (uint64_t)i, level + 1, UI_AXR_RADIO, f | UI_AXF_PRESS | ([g isSelectedForSegment:i] ? UI_AXF_ON | UI_AXF_SELECTED : 0),
            NSMakeRect(r.origin.x + r.size.width * i / n, r.origin.y, r.size.width / n, r.size.height), [g labelForSegment:i].length ? [g labelForSegment:i] : [g imageForSegment:i].accessibilityDescription, nil, nil, 0, 0, sel);
        return;
    } else if ([v isKindOfClass:[NSTableView class]]) {
        NSTableView *t = (NSTableView *)v; emit(o, nid, level, UI_AXR_LIST, f | UI_AXF_FOCUSABLE | (focused ? UI_AXF_FOCUSED : 0), r, name, nil, help, 0, 0, sel);
        NSRange rows = [t rowsInRect:t.visibleRect]; BOOL views = [t respondsToSelector:@selector(_mwViewBased)] && [t _mwViewBased];
        for (NSUInteger i = rows.location; i < NSMaxRange(rows) && i < 65000; i++) {
            NSMutableArray *a = [NSMutableArray array]; BOOL s = [t isRowSelected:(NSInteger)i];
            if (!views) for (NSInteger c = 0; c < t.numberOfColumns; c++) { NSCell *cell = [t preparedCellAtColumn:c row:(NSInteger)i]; NSString *x = [cell.objectValue isKindOfClass:[NSImage class]] ? nil : [t _mwText:cell.objectValue cell:cell]; if (x.length) [a addObject:x]; }
            emit(o, nid + 1 + i, level + 1, UI_AXR_ROW, UI_AXF_PRESS | UI_AXF_FOCUSABLE | (s ? UI_AXF_SELECTED | (focused && t.selectedRow == (NSInteger)i ? UI_AXF_FOCUSED : 0) : 0), [t convertRect:[t rectOfRow:(NSInteger)i] toView:nil],
                 [a componentsJoinedByString:@", "], nil, nil, 0, 0, sel);
            if (views) for (NSInteger c = 0; c < t.numberOfColumns; c++) { NSView *x = [t viewAtColumn:c row:(NSInteger)i makeIfNecessary:NO]; if (x) walk(o, x, level + 2); }
        }
        return;
    } else if ([v respondsToSelector:@selector(_mwAX)]) {
        for (NSArray *n in [v _mwAX]) {   /* [index, level, role, flags, frame, name, value, help, min, max], or [level, a view inside it] */
            if (n.count == 2) { walk(o, n[1], level + [n[0] intValue]); continue; }
            emit(o, nid + [n[0] unsignedIntValue], level + [n[1] intValue], [n[2] intValue], [n[3] intValue], [v convertRect:[n[4] rectValue] toView:nil], n[5], n[6], n[7], [n[8] doubleValue], [n[9] doubleValue], sel);
        }
        return;
    } else {   /* a view of the app's */
        leaf = NO; if ([v respondsToSelector:@selector(accessibilityRole)]) role = role_named([v accessibilityRole]);
        if (role < 0 && ([name length] || v.isAccessibilityElement)) role = UI_AXR_GROUP;
        if (role > 0) { leaf = YES; if ([v respondsToSelector:@selector(accessibilityPerformPress)]) f |= UI_AXF_PRESS; }
        if (v.acceptsFirstResponder && role >= 0) f |= UI_AXF_FOCUSABLE;
    }
    if (focused) f |= UI_AXF_FOCUSED | UI_AXF_FOCUSABLE;
    if (role >= 0) emit(o, nid, level, role, f, r, name, value, help, lo, hi, sel);
    if (!leaf) for (NSView *s in v.subviews) walk(o, s, level + (role >= 0));
}
void mw_ax_update(void) {
    if (!g_ax) return;
    for (NSWindow *w in [NSApp windows]) {
        if (!w.isVisible) { if (objc_getAssociatedObject(w, &k_sent)) { objc_setAssociatedObject(w, &k_sent, nil, OBJC_ASSOCIATION_COPY); ui(UI_AX, [w _mwId], U(""), 0, 0, 0); } continue; }
        void *pool = objc_autoreleasePoolPush(); NSView *root = [w _mwRootView];
        Out o = {[NSMutableString string], w, w.backingScaleFactor, root.frame.size.height};
        [o.s appendFormat:@"%@\x1f%@\n", clean([[NSProcessInfo processInfo] processName]), clean(w.title)];   /* the first line: the app and the window */
        if (root) walk(&o, root, 0);
        if (![objc_getAssociatedObject(w, &k_sent) isEqual:o.s]) { objc_setAssociatedObject(w, &k_sent, o.s, OBJC_ASSOCIATION_COPY); ui(UI_AX, [w _mwId], U(o.s.UTF8String), 0, 0, 0); }
        objc_autoreleasePoolPop(pool);
    }
}
static NSView *find_view(NSView *v, uint32_t n) {
    if ([objc_getAssociatedObject(v, &k_id) unsignedIntValue] == n) return v;
    for (NSView *s in v.subviews) { NSView *x = find_view(s, n); if (x) return x; }
    return nil;
}
void mw_ax_event(const MwEvent *e) {
    if (e->a == UI_AX_WANT) { g_ax = YES; mw_ax_update(); return; }
    uint64_t nid = (uint32_t)e->x | (uint64_t)(uint32_t)e->y << 32; NSInteger sub = (NSInteger)(nid & 0xFFFF); NSString *text = nil;
    if (e->a == UI_AX_SET) { char *s = (char *)(uintptr_t)ui(UI_DROPPED, 2, 0, 0, 0, 0); if (s) { text = [NSString stringWithUTF8String:s]; ui(UI_FREE, U(s), 0, 0, 0, 0); } }
    NSWindow *w = mw_window_by_id(e->window); NSView *v = w ? find_view([w _mwRootView], (uint32_t)(nid >> 16)) : nil; if (!v) return;
    if ([v respondsToSelector:@selector(_mwAXDo:to:)]) { [v _mwAXDo:e->a to:sub]; }
    else if (e->a == UI_AX_FOCUS) { [w makeFirstResponder:v]; if (sub && [v isKindOfClass:[NSTableView class]]) [(NSTableView *)v selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)sub - 1] byExtendingSelection:NO]; }
    else if (e->a == UI_AX_SET && text) {
        if ([v isKindOfClass:[NSTextField class]] && ((NSTextField *)v).isEditable && ((NSTextField *)v).isEnabled) {
            ((NSTextField *)v).stringValue = text; [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:v];
        } else if ([v isKindOfClass:[NSTextView class]] && ((NSTextView *)v).isEditable) [(NSTextView *)v insertText:text replacementRange:NSMakeRange(0, ((NSTextView *)v).string.length)];
        else if ([v isKindOfClass:[NSSlider class]] && ((NSSlider *)v).isEnabled) { ((NSSlider *)v).doubleValue = text.doubleValue; [(NSControl *)v sendAction:((NSControl *)v).action to:((NSControl *)v).target]; }
    } else if (e->a == UI_AX_PRESS) {
        if ([v isKindOfClass:[NSTableView class]] && sub) { [(NSTableView *)v selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)sub - 1] byExtendingSelection:NO]; }
        else if ([v isKindOfClass:[NSSegmentedControl class]] && sub) { NSSegmentedControl *g = (NSSegmentedControl *)v; if (g.isEnabled) { g.selectedSegment = sub - 1; [g sendAction:g.action to:g.target]; } }
        else if ([v isKindOfClass:[NSControl class]]) { if (((NSControl *)v).isEnabled) [(NSControl *)v performClick:nil]; }
        else if ([v respondsToSelector:@selector(accessibilityPerformPress)]) [v accessibilityPerformPress];
    }
    mw_ax_update();
}
/* an app asks for something to be said */
NSString *const NSAccessibilityAnnouncementKey = @"AXAnnouncementKey", *const NSAccessibilityPriorityKey = @"AXPriorityKey",
    *const NSAccessibilityAnnouncementRequestedNotification = @"AXAnnouncementRequested", *const NSAccessibilityButtonRole = @"AXButton";
void NSAccessibilityPostNotificationWithUserInfo(id element, NSString *n, NSDictionary *info) {
    NSString *s = [n isEqualToString:NSAccessibilityAnnouncementRequestedNotification] ? clean(info[NSAccessibilityAnnouncementKey]) : nil;
    if (g_ax && s.length) ui(UI_AX, 0, U(s.UTF8String), 0, 0, 0);
    if (s.length) return;
    mw_ax_update();
    if (!element || !n) return;
    unsigned event;
    if ([n isEqual:@"AXFocusedUIElementChanged"] || [n isEqual:@"AXFocusedWindowChanged"]) event = UI_AX_NOTIFY_FOCUS;
    else if ([n isEqual:@"AXValueChanged"]) event = UI_AX_NOTIFY_VALUE;
    else if ([n isEqual:@"AXTitleChanged"]) event = UI_AX_NOTIFY_NAME;
    else if ([n isEqual:@"AXLayoutChanged"] || [n isEqual:@"AXRowCountChanged"]) event = UI_AX_NOTIFY_LAYOUT;
    else if ([n isEqual:@"AXMoved"] || [n isEqual:@"AXResized"]) event = UI_AX_NOTIFY_LOCATION;
    else if ([n hasPrefix:@"AXSelected"] && [n hasSuffix:@"Changed"]) event = UI_AX_NOTIFY_SELECTION;
    else return;
    for (unsigned depth=0; element && depth<128; ++depth) {
        if ([element isKindOfClass:[NSWindow class]]) {
            ui(UI_ACCESSIBILITY, [(NSWindow *)element _mwId], event, 0, 0, 0);
            return;
        }
        if ([element isKindOfClass:[NSView class]]) element = [element window];
        else if ([element isKindOfClass:[NSApplication class]]) element = [element keyWindow];
        else if ([element respondsToSelector:@selector(accessibilityParent)]) element = [element accessibilityParent];
        else return;
    }
}
