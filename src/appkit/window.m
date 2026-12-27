/* window.m — NSWindow (a host window, ui.cpp) and NSView (geometry, hierarchy, hit testing, layers, tracking areas).
 * A view whose layer is a CAMetalLayer presents into its window through Metal; the other views are drawn by the compositor
 * (draw.m) once per event-loop pass after something asked for display, and shown by the host or over the Metal image. */
#import "internal.h"
#include "view_axis.h"
#include <stdlib.h>
#include <string.h>
#include <stdlib.h>

NSString *const NSBackingPropertyOldScaleFactorKey = @"NSBackingPropertyOldScaleFactorKey";

static NSMutableArray *g_windows;
NSMutableArray *g_windows_list(void) { if (!g_windows) g_windows = [[NSMutableArray alloc] init]; return g_windows; }
NSWindow *mw_window_by_id(uint32_t id) { for (NSWindow *w in g_windows) if ([w _mwId] == id) return w; return nil; }
static BOOL g_needs_update;  /* some view needs layout or display */
static NSSize g_insets = {0, 28}; /* frame - content of the last titled window (points), for +frameRectForContentRect: */

/* A layer-hosting view need not be the layer's delegate. Keep a weak
 * association with the root so nested layer changes invalidate the same
 * window as a normal view redraw, without taking ownership of a view. */
static char mwLayerOwners;
static void observe_layer(CALayer *layer, NSView *view, BOOL add) {
    if (!layer) return;
    NSHashTable *owners = objc_getAssociatedObject(layer, &mwLayerOwners);
    if (!add) { [owners removeObject:view]; return; }
    if (!owners) {
        owners = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(layer, &mwLayerOwners, owners, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [owners addObject:view];
}
@interface NSView (MWDisplayChange)
- (void)_mwLayerChanged;
@end
@interface CALayer (MWDisplayChange)
- (void)resizeSublayersWithOldSize:(CGSize)size;
@end
@implementation CALayer (MWDisplayChange)
- (void)_mwChanged {
    CALayer *node = self;
    id traced = getenv("SCION_TRACE") ? self.contents : nil;
    BOOL attached = NO;
    for (unsigned depth = 0; node && depth < 128; ++depth, node = node.superlayer) {
        NSHashTable *owners = objc_getAssociatedObject(node, &mwLayerOwners);
        for (NSView *view in owners.allObjects) {
            attached = YES;
            if (traced) mw_trace_surface("layer", traced, [view.window _mwId], depth,
                                          view.window.isVisible && !view.isHiddenOrHasHiddenAncestor);
            [view _mwLayerChanged];
        }
    }
    if (traced && !attached) mw_trace_surface("unattached", traced, 0, 0, NO);
}
- (void)setContentsChanged { [self _mwChanged]; }
- (void)setNeedsDisplay { [self _mwChanged]; }
- (void)setNeedsDisplayInRect:(CGRect)rect { [self _mwChanged]; }
@end

static NSRect px2pt(int x, int y, int w, int h, CGFloat sc) {
    CGFloat s0 = mw_scale0();
    return NSMakeRect(x / s0, mw_height0() - y / s0 - h / sc, w / sc, h / sc);
}

/* ======================================================================= NSWindow */
/* Windows draws the nonclient chrome. The frame view owns the content in
 * client coordinates and is a distinct responder for frame-level gestures. */
@interface MWFrameView : NSView
@end
@implementation MWFrameView
- (void)swipeWithEvent:(NSEvent *)event { [super swipeWithEvent:event]; }
@end
@interface NSWindow () {
    MWFrameView *_frameView;
    uint32_t _wid; uint64_t _hwnd; MwWindowInfo _info; NSRect _frameRect, _contentRect; CGFloat _scale;
    BOOL _isKey, _isVisible, _isMini, _isFS, _closed, _needsRender; NSString *_frameAutosaveName; NSResponder *_first; NSView *_mouseDownView; NSMutableSet *_inside; NSRect _unzoomed;
}
@end

static const struct { const char *sel; NSString *const *name; } g_window_notes[] = {
    {"windowDidBecomeKey:", &NSWindowDidBecomeKeyNotification}, {"windowDidResignKey:", &NSWindowDidResignKeyNotification},
    {"windowDidBecomeMain:", &NSWindowDidBecomeMainNotification}, {"windowDidResignMain:", &NSWindowDidResignMainNotification},
    {"windowWillClose:", &NSWindowWillCloseNotification}, {"windowDidResize:", &NSWindowDidResizeNotification},
    {"windowWillStartLiveResize:", &NSWindowWillStartLiveResizeNotification}, {"windowDidEndLiveResize:", &NSWindowDidEndLiveResizeNotification},
    {"windowDidMove:", &NSWindowDidMoveNotification}, {"windowWillMiniaturize:", &NSWindowWillMiniaturizeNotification},
    {"windowDidMiniaturize:", &NSWindowDidMiniaturizeNotification}, {"windowDidDeminiaturize:", &NSWindowDidDeminiaturizeNotification},
    {"windowWillEnterFullScreen:", &NSWindowWillEnterFullScreenNotification}, {"windowDidEnterFullScreen:", &NSWindowDidEnterFullScreenNotification},
    {"windowWillExitFullScreen:", &NSWindowWillExitFullScreenNotification}, {"windowDidExitFullScreen:", &NSWindowDidExitFullScreenNotification},
    {"windowDidChangeBackingProperties:", &NSWindowDidChangeBackingPropertiesNotification}, {"windowDidChangeScreen:", &NSWindowDidChangeScreenNotification},
    {"windowDidChangeOcclusionState:", &NSWindowDidChangeOcclusionStateNotification}, {"windowDidExpose:", &NSWindowDidExposeNotification},
    {"windowDidUpdate:", &NSWindowDidUpdateNotification},
};

static char standardButtonsKey;
@implementation NSWindow
+ (BOOL)allowsAutomaticWindowTabbing { return NO; }
+ (void)setAllowsAutomaticWindowTabbing:(BOOL)f { }
+ (NSRect)frameRectForContentRect:(NSRect)r styleMask:(NSWindowStyleMask)s {
    if (!(s & NSWindowStyleMaskTitled) || (s & NSWindowStyleMaskFullScreen)) return r;
    return NSMakeRect(r.origin.x - g_insets.width / 2, r.origin.y - g_insets.width / 2, r.size.width + g_insets.width, r.size.height + g_insets.height);
}
+ (NSRect)contentRectForFrameRect:(NSRect)r styleMask:(NSWindowStyleMask)s {
    if (!(s & NSWindowStyleMaskTitled) || (s & NSWindowStyleMaskFullScreen)) return r;
    return NSMakeRect(r.origin.x + g_insets.width / 2, r.origin.y + g_insets.width / 2, r.size.width - g_insets.width, r.size.height - g_insets.height);
}
+ (instancetype)windowWithContentViewController:(NSViewController *)vc {
    NSView *v = vc.view;
    NSWindow *w = [[[self alloc] initWithContentRect:NSMakeRect(0, 0, v.frame.size.width ? v.frame.size.width : 480, v.frame.size.height ? v.frame.size.height : 270)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO] autorelease];
    w.contentViewController = vc;
    if (vc.title) w.title = vc.title;
    return w;
}
- (instancetype)initWithContentRect:(NSRect)r styleMask:(NSWindowStyleMask)s backing:(NSBackingStoreType)b defer:(BOOL)d {
    return [self initWithContentRect:r styleMask:s backing:b defer:d screen:nil];
}
- (instancetype)init {
    return [self initWithContentRect:NSMakeRect(0, 0, 480, 270) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
}
- (instancetype)initWithContentRect:(NSRect)r styleMask:(NSWindowStyleMask)s backing:(NSBackingStoreType)b defer:(BOOL)d screen:(NSScreen *)sc {
    if (!(self = [super init])) return nil;
    [NSApplication sharedApplication];
    _styleMask = s; _releasedWhenClosed = ![self isKindOfClass:[NSPanel class]];   /* a panel is only hidden: it is shown again */
    _hasShadow = YES; _alphaValue = 1; _opaque = YES; _movable = YES; _restorable = YES;
    _canHide = YES; _autorecalculatesKeyViewLoop = YES; _contentMaxSize = _maxSize = NSMakeSize(FLT_MAX, FLT_MAX);
    _title = @""; _inside = [[NSMutableSet alloc] init];
    CGFloat s0 = mw_scale0(), h0 = mw_height0();
    if (r.size.width < 1) r.size.width = 1;
    if (r.size.height < 1) r.size.height = 1;
    MwWindowDesc desc = {(int32_t)lround(r.origin.x * s0), (int32_t)lround((h0 - r.origin.y - r.size.height) * s0),
                         (int32_t)lround(r.size.width * s0), (int32_t)lround(r.size.height * s0), (uint32_t)(s & 0xF) | ([self isKindOfClass:[NSPanel class]] ? UI_STYLE_NOMENU : 0), 0, ""};
    _wid = (uint32_t)ui(UI_WINDOW_CREATE, U(&desc), 0, 0, 0, 0);
    _hwnd = (uint64_t)ui(UI_WINDOW_HWND, _wid, 0, 0, 0, 0);
    _scale = s0;
    [self _mwRefresh];
    if (_scale != s0) /* created on a screen with another scale: keep the size in points */
        ui(UI_WINDOW_SET, _wid, UI_W_FRAME, (uint64_t)_info.x, (uint64_t)_info.y,
           (uint64_t)lround(r.size.width * _scale) | (uint64_t)lround(r.size.height * _scale) << 32), [self _mwRefresh];
    [g_windows_list() addObject:self];
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, _contentRect.size.width, _contentRect.size.height)];
    _frameView = [[MWFrameView alloc] initWithFrame:v.frame];
    _frameView.autoresizesSubviews = NO;
    [_frameView _mwSetWindow:self];
    [_frameView setNextResponder:self];
    [self setContentView:v];
    [v release];
    _first = self;
    return self;
}
- (void)dealloc {
    if (!_closed && _wid) ui(UI_WINDOW_SET, _wid, UI_W_CLOSE, 0, 0, 0);
    [[NSNotificationCenter defaultCenter] removeObserver:(id)_delegate name:nil object:self];
    NSView *buttons = objc_getAssociatedObject(self,&standardButtonsKey);
    for (NSButton *button in buttons.subviews) button.target = nil;
    [buttons _mwSetWindow:nil];
    [_frameView _mwSetWindow:nil];
    [_frameView setNextResponder:nil];
    [_frameView release];
    [_contentView release]; [_title release]; [_inside release]; [_backgroundColor release]; [_contentViewController release];
    [_subtitle release]; [_representedFilename release]; [_frameAutosaveName release]; [_representedURL release];
    [_toolbar release]; [_appearance release]; [_colorSpace release];
    [super dealloc];
}
- (uint32_t)_mwId { return _wid; }
- (NSView *)_mwRootView { return _contentView; }
- (BOOL)_mwTransparent { return [objc_getAssociatedObject(self, "mw_transparent") boolValue]; }
- (void)_mwSetTransparent:(BOOL)t { objc_setAssociatedObject(self, "mw_transparent", @(t), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (uint64_t)_mwHwnd { return _hwnd; }
/* reads the host window's geometry; returns YES if the content size changed */
- (BOOL)_mwRefresh {
    MwWindowInfo i;
    if (ui(UI_WINDOW_INFO, _wid, U(&i), 0, 0, 0) < 0) return NO;
    _isKey = i.key != 0; _isVisible = i.visible != 0; _isFS = i.fullscreen != 0;
    if (i.minimized || i.w <= 0 || i.h <= 0) { _isMini = i.minimized != 0; return NO; }
    _info = i;
    _scale = i.dpi ? i.dpi / 96.0 : mw_scale0();
    NSSize old = _contentRect.size;
    _contentRect = px2pt(i.x, i.y, i.w, i.h, _scale);
    _frameRect = px2pt(i.fx, i.fy, i.fw, i.fh, _scale);
    /* as on a Mac, the frame is the content plus what is above it: the host's side and bottom borders are not counted,
       so apps that size the frame from the content width (Hex Fiend: bytes per line) do not lose those pixels each time */
    _frameRect = NSMakeRect(_contentRect.origin.x, _contentRect.origin.y, _contentRect.size.width, NSMaxY(_frameRect) - _contentRect.origin.y);
    if ((_styleMask & NSWindowStyleMaskTitled) && !_isFS)
        g_insets = NSMakeSize(_frameRect.size.width - _contentRect.size.width, _frameRect.size.height - _contentRect.size.height);
    return !NSEqualSizes(old, _contentRect.size);
}
- (void)_mwPost:(NSString *)name { [[NSNotificationCenter defaultCenter] postNotificationName:name object:self]; }
/* geometry from the host: content view size, layout, notification */
- (void)_mwGeometry {
    NSRect oldFrame = _frameRect;
    CGFloat oldScale = _scale;
    if ([self _mwRefresh]) {
        [_frameView setFrame:NSMakeRect(0, 0, _contentRect.size.width, _contentRect.size.height)];
        [_contentView setFrame:NSMakeRect(0, 0, _contentRect.size.width, _contentRect.size.height)];
        [_contentView layoutSubtreeIfNeeded];
        [self _mwPost:NSWindowDidResizeNotification];
    } else if (!NSEqualPoints(oldFrame.origin, _frameRect.origin)) [self _mwPost:NSWindowDidMoveNotification];
    /* WM_DPICHANGED may be preceded by resize/move at the new DPI. */
    if (oldScale != _scale) {
        [self _mwSetNeedsRender];
        [_contentView _mwBackingChanged];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowDidChangeBackingPropertiesNotification
            object:self userInfo:@{NSBackingPropertyOldScaleFactorKey: @(oldScale)}];
    }
}
- (void)_mwHandle:(const MwEvent *)e {
    switch (e->type) {
    case UI_EV_RESIZE:
        if (_isMini) { _isMini = NO; [self _mwGeometry]; [self _mwPost:NSWindowDidDeminiaturizeNotification]; break; }
        [self _mwGeometry];
        break;
    case UI_EV_MOVE: case UI_EV_DPI: [self _mwGeometry]; break;
    case UI_EV_FOCUS:
        if (e->a && !_isKey) {
            _isKey = YES;
            [NSApp performSelector:@selector(_mwSetActive:) withObject:self];
            [self becomeKeyWindow]; [self becomeMainWindow];
        } else if (!e->a && _isKey) {
            _isKey = NO;
            [self resignKeyWindow]; [self resignMainWindow];
            mw_tracking_update(self, nil, YES);
        }
        break;
    case UI_EV_CLOSE_REQUEST: [self performClose:nil]; break;
    case UI_EV_MINIMIZE:
        if (e->a && !_isMini) { _isMini = YES; [self _mwPost:NSWindowDidMiniaturizeNotification]; }
        break;
    case UI_EV_FULLSCREEN:
        _isFS = e->a != 0;
        if (_isFS) _styleMask |= NSWindowStyleMaskFullScreen; else _styleMask &= ~(NSWindowStyleMask)NSWindowStyleMaskFullScreen;
        [self _mwGeometry];
        [self _mwPost:_isFS ? NSWindowDidEnterFullScreenNotification : NSWindowDidExitFullScreenNotification];
        break;
    case UI_EV_MOUSE_EXIT: mw_tracking_update(self, nil, YES); break;
    }
}
- (void)setDelegate:(id<NSWindowDelegate>)d {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (_delegate) [nc removeObserver:(id)_delegate name:nil object:self];
    _delegate = d;
    for (unsigned i = 0; d && i < sizeof g_window_notes / sizeof *g_window_notes; i++) {
        SEL s = sel_registerName(g_window_notes[i].sel);
        if ([(id)d respondsToSelector:s]) [nc addObserver:d selector:s name:*g_window_notes[i].name object:self];
    }
}
- (void)setTitle:(NSString *)t {
    t = [[t copy] autorelease];
    [_title release]; _title = [t ? t : @"" retain];
    ui(UI_WINDOW_SET, _wid, UI_W_TITLE, U([_title UTF8String]), 0, 0);
}
- (void)setContentView:(NSView *)v {
    if (v == _contentView || v == _frameView) return;
    [v retain];
    [v removeFromSuperview];
    [_contentView removeFromSuperview];
    [_contentView release];
    _contentView = v;
    [v setFrame:NSMakeRect(0, 0, _contentRect.size.width, _contentRect.size.height)];
    [_frameView addSubview:v];
}
- (void)setContentViewController:(NSViewController *)vc {
    [vc retain]; [_contentViewController release]; _contentViewController = vc;
    if (vc) {
        NSSize s = vc.view.frame.size;
        if (s.width >= 1 && s.height >= 1) [self setContentSize:s];
        [self setContentView:vc.view];
    }
}
- (void)_mwSetNoMenu:(BOOL)f { objc_setAssociatedObject(self, "mw_nomenu", f ? @YES : nil, OBJC_ASSOCIATION_RETAIN); self.styleMask = _styleMask; }   /* modal windows */
- (void)setStyleMask:(NSWindowStyleMask)s {
    BOOL fs = (s & NSWindowStyleMaskFullScreen) != 0;
    _styleMask = (s & ~(NSWindowStyleMask)NSWindowStyleMaskFullScreen) | (_styleMask & NSWindowStyleMaskFullScreen);
    ui(UI_WINDOW_SET, _wid, UI_W_STYLE, (uint64_t)(s & 0xF) | ([self isKindOfClass:[NSPanel class]] || objc_getAssociatedObject(self, "mw_nomenu") ? UI_STYLE_NOMENU : 0), 0, 0);
    if (fs != _isFS) [self toggleFullScreen:nil];
    [self _mwGeometry];
}
- (NSRect)frame { return _frameRect; }
- (NSRect)contentLayoutRect { return NSMakeRect(0, 0, _contentRect.size.width, _contentRect.size.height); }
- (CGFloat)titlebarHeight { return _frameRect.size.height - _contentRect.size.height; }
- (NSRect)contentRectForFrameRect:(NSRect)r {
    return NSMakeRect(r.origin.x + _contentRect.origin.x - _frameRect.origin.x, r.origin.y + _contentRect.origin.y - _frameRect.origin.y,
                      r.size.width - (_frameRect.size.width - _contentRect.size.width), r.size.height - (_frameRect.size.height - _contentRect.size.height));
}
- (NSRect)frameRectForContentRect:(NSRect)r {
    return NSMakeRect(r.origin.x - (_contentRect.origin.x - _frameRect.origin.x), r.origin.y - (_contentRect.origin.y - _frameRect.origin.y),
                      r.size.width + (_frameRect.size.width - _contentRect.size.width), r.size.height + (_frameRect.size.height - _contentRect.size.height));
}
/* content rect in points -> host (pixels) */
- (void)_mwSetContentRect:(NSRect)c {
    if (!(_styleMask & NSWindowStyleMaskTitled)) c = mw_status_place(c);
    CGFloat s0 = mw_scale0();
    int64_t x = lround(c.origin.x * s0), y = lround((mw_height0() - c.origin.y - c.size.height) * s0);
    uint64_t wh = (uint64_t)lround(c.size.width * _scale) | (uint64_t)lround(c.size.height * _scale) << 32;
    ui(UI_WINDOW_SET, _wid, UI_W_FRAME, (uint64_t)x, (uint64_t)y, wh);
    [self _mwGeometry];
}
- (void)setFrame:(NSRect)r display:(BOOL)d { [self _mwSetContentRect:[self contentRectForFrameRect:r]]; }
- (void)setFrame:(NSRect)r display:(BOOL)d animate:(BOOL)a {   /* unlike setFrame:display:, this one asks the delegate (Cocoa) */
    if ([(id)_delegate respondsToSelector:@selector(windowWillResize:toSize:)] && !NSEqualSizes(r.size, _frameRect.size))
        r.size = [_delegate windowWillResize:self toSize:r.size];
    [self setFrame:r display:d];
}
- (void)setFrameOrigin:(NSPoint)p { [self setFrame:NSMakeRect(p.x, p.y, _frameRect.size.width, _frameRect.size.height) display:YES]; }
- (void)setFrameTopLeftPoint:(NSPoint)p { [self setFrameOrigin:NSMakePoint(p.x, p.y - _frameRect.size.height)]; }
- (NSPoint)cascadeTopLeftFromPoint:(NSPoint)p {
    if (p.x == 0 && p.y == 0) return NSMakePoint(_frameRect.origin.x, NSMaxY(_frameRect));
    [self setFrameTopLeftPoint:p];
    return NSMakePoint(p.x + 20, p.y - 20);
}
- (void)setContentSize:(NSSize)s {  /* keeps the top-left corner */
    NSRect c = _contentRect;
    [self _mwSetContentRect:NSMakeRect(c.origin.x, NSMaxY(c) - s.height, s.width, s.height)];
}
- (BOOL)setFrameUsingName:(NSString *)n { return NO; }
- (void)saveFrameUsingName:(NSString *)n { }
- (NSString *)frameAutosaveName { return _frameAutosaveName; }
- (BOOL)setFrameAutosaveName:(NSString *)n { [_frameAutosaveName release]; _frameAutosaveName = [n copy]; return YES; }
- (void)center {
    MwScreen s;
    if (ui(UI_SCREEN, 0, U(&s), 0, 0, 0) <= 0) return;
    int fx = s.vx + (s.vw - _info.fw) / 2, fy = s.vy + (s.vh - _info.fh) / 3; /* a little above the middle, like AppKit */
    uint64_t wh = (uint64_t)(uint32_t)_info.w | (uint64_t)(uint32_t)_info.h << 32;
    ui(UI_WINDOW_SET, _wid, UI_W_FRAME, (uint64_t)(int64_t)(fx + _info.x - _info.fx), (uint64_t)(int64_t)(fy + _info.y - _info.fy), wh);
    [self _mwGeometry];
}
static void set_size_limit(NSWindow *w, uint32_t wid, int what, NSSize s, CGFloat sc) {
    int64_t cw = s.width >= 100000 ? 0 : lround(s.width * sc), ch = s.height >= 100000 ? 0 : lround(s.height * sc);
    ui(UI_WINDOW_SET, wid, (uint64_t)what, (uint64_t)cw, (uint64_t)ch, 0);
}
- (void)setContentMinSize:(NSSize)s { _contentMinSize = s; set_size_limit(self, _wid, UI_W_MIN_SIZE, s, _scale); }
- (void)setContentMaxSize:(NSSize)s { _contentMaxSize = s; set_size_limit(self, _wid, UI_W_MAX_SIZE, s, _scale); }
- (void)setMinSize:(NSSize)s { _minSize = s; [self setContentMinSize:[self contentRectForFrameRect:NSMakeRect(0, 0, s.width, s.height)].size]; }
- (void)setMaxSize:(NSSize)s {
    _maxSize = s;
    [self setContentMaxSize:s.width >= 100000 ? s : [self contentRectForFrameRect:NSMakeRect(0, 0, s.width, s.height)].size];
}
- (void)setContentAspectRatio:(NSSize)s {
    _contentAspectRatio = s;
    ui(UI_WINDOW_SET, _wid, UI_W_ASPECT, (uint64_t)lround(s.width * 1000), (uint64_t)lround(s.height * 1000), 0);
}
- (void)setAspectRatio:(NSSize)s { _aspectRatio = s; [self setContentAspectRatio:s]; }
- (CGFloat)backingScaleFactor { return _scale; }
- (NSScreen *)screen {
    NSPoint c = NSMakePoint(NSMidX(_frameRect), NSMidY(_frameRect));
    for (NSScreen *s in [NSScreen screens]) if (NSPointInRect(c, s.frame)) return s;
    return [[NSScreen screens] firstObject];
}
- (NSScreen *)deepestScreen { return [self screen]; }
- (NSInteger)windowNumber { return _wid; }
- (BOOL)isKeyWindow { return _isKey; }
- (BOOL)isMainWindow { return _isKey; }
- (BOOL)isVisible { return _isVisible && !_closed; }
- (BOOL)isMiniaturized { return _isMini; }
- (BOOL)isZoomed { return !NSIsEmptyRect(_unzoomed); }
- (BOOL)canBecomeKeyWindow { return (_styleMask & NSWindowStyleMaskTitled) || [self isKindOfClass:[NSPanel class]]; }
- (BOOL)canBecomeMainWindow { return [self canBecomeKeyWindow]; }
- (BOOL)isOnActiveSpace { return YES; }
- (BOOL)isSheet { return NO; }
- (BOOL)inLiveResize { return NO; }
- (NSWindowOcclusionState)occlusionState { return (_isVisible && !_isMini) ? NSWindowOcclusionStateVisible : 0; }
- (NSResponder *)firstResponder { return _first ? _first : self; }
- (NSAppearance *)effectiveAppearance { return _appearance ?: [NSApp effectiveAppearance] ?: mw_system_appearance(); }
- (NSWindow *)parentWindow { return nil; }
- (NSWindow *)sheetParent { return nil; }
- (NSWindow *)attachedSheet { return nil; }
- (NSArray *)childWindows { return @[]; }
- (NSArray *)sheets { return @[]; }
- (NSEvent *)currentEvent { return [NSApp currentEvent]; }
- (NSPoint)mouseLocationOutsideOfEventStream { return [self convertPointFromScreen:[NSEvent mouseLocation]]; }

- (void)_mwShow:(int)how {
    if (_closed) return;
    if (how && [g_windows indexOfObjectIdenticalTo:self] == NSNotFound) [g_windows addObject:self];   /* shown again after -close */
    BOOL was = _isVisible;
    ui(UI_WINDOW_SET, _wid, UI_W_SHOW, (uint64_t)how, 0, 0);
    _isVisible = how != 0;
    if (_isVisible && !was) { g_needs_update = YES; [_contentView setNeedsLayout:YES]; [self _mwSetNeedsRender]; }
    if (how == 2) {
        [self _mwGeometry];
        NSView *initial = self.initialFirstResponder;
        if (!was && [self firstResponder] == self && initial.window == self)
            [self makeFirstResponder:initial];
    }
}
- (void)makeKeyAndOrderFront:(id)s { [self _mwShow:2]; }
- (void)orderFront:(id)s { [self _mwShow:1]; }
- (void)orderFrontRegardless { [self _mwShow:1]; }
- (void)orderBack:(id)s { [self _mwShow:1]; }
- (void)orderOut:(id)s { [self _mwShow:0]; }
- (void)orderWindow:(NSWindowOrderingMode)m relativeTo:(NSInteger)w { [self _mwShow:m == NSWindowOut ? 0 : 1]; }
- (void)setIsVisible:(BOOL)f { [self _mwShow:f ? 1 : 0]; }
- (void)makeKeyWindow { [self _mwShow:2]; }
- (void)makeMainWindow { }
- (void)becomeKeyWindow { [self _mwPost:NSWindowDidBecomeKeyNotification]; }
- (void)resignKeyWindow { [self _mwPost:NSWindowDidResignKeyNotification]; }
- (void)becomeMainWindow { [self _mwPost:NSWindowDidBecomeMainNotification]; }
- (void)resignMainWindow { [self _mwPost:NSWindowDidResignMainNotification]; }
- (void)close {
    if (_closed || [g_windows indexOfObjectIdenticalTo:self] == NSNotFound) return;
    BOOL wasVisible = _isVisible;
    [self retain];
    [self _mwPost:NSWindowWillCloseNotification];
    if (_releasedWhenClosed) {
        _closed = YES; _isVisible = NO;
        [_contentView _mwDetachLayers]; /* Metal stops presenting before the host window goes */
        ui(UI_WINDOW_SET, _wid, UI_W_CLOSE, 0, 0, 0);
    } else { /* only hidden: its owner can show it again (a Preferences window). -dealloc destroys the host window */
        [self _mwShow:0];
        if (_isKey) { _isKey = NO; [self resignKeyWindow]; [self resignMainWindow]; } /* off the list, it gets no more host events */
    }
    [g_windows removeObjectIdenticalTo:self];
    /* ponytail: "released when closed" gives up no reference of its creator's: code built with ARC releases its own,
       and both would free the window twice (once more for each object, a notification say, still holding it). Code
       that relies on it leaks the window instead */
    [self release];
    BOOL any = NO;
    for (NSWindow *w in g_windows) if (w.isVisible) any = YES;
    id d = [NSApp delegate];
    if (!any && [d respondsToSelector:@selector(applicationShouldTerminateAfterLastWindowClosed:)] && [d applicationShouldTerminateAfterLastWindowClosed:NSApp])
        [NSApp performSelector:@selector(terminate:) withObject:nil afterDelay:0];
    else if (!any && wasVisible) {
        /* Desktop launchers can opt into quitting after the last window.
         * Document controllers can close a window recursively, or open its
         * replacement. Wait until their notifications have finished first. */
        static BOOL pending;
        const char *opt = getenv("SCION_QUIT_ON_LAST_WINDOW");
        if (!pending && opt && !strcmp(opt, "1")) {
            pending = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                pending = NO;
                for (NSWindow *w in g_windows) if (w.isVisible) return;
                if (![[mw_document_controller_if_any() documents] count])
                    [NSApp terminate:nil];
            });
        }
    }
}
- (void)performClose:(id)s {
    if ([(id)_delegate respondsToSelector:@selector(windowShouldClose:)] && ![_delegate windowShouldClose:self]) return;
    if ([self respondsToSelector:@selector(windowShouldClose:)] && ![(id)self windowShouldClose:self]) return;
    if ([self.windowController respondsToSelector:@selector(_mwWindowShouldClose)] && !((BOOL (*)(id, SEL))objc_msgSend)(self.windowController, @selector(_mwWindowShouldClose))) return;
    [self close];
}
- (void)miniaturize:(id)s { [self _mwPost:NSWindowWillMiniaturizeNotification]; ui(UI_WINDOW_SET, _wid, UI_W_MINIMIZE, 1, 0, 0); }
- (void)performMiniaturize:(id)s { [self miniaturize:s]; }
- (void)deminiaturize:(id)s { ui(UI_WINDOW_SET, _wid, UI_W_MINIMIZE, 0, 0, 0); }
- (void)zoom:(id)s {
    if (!NSIsEmptyRect(_unzoomed)) { NSRect r = _unzoomed; _unzoomed = NSZeroRect; [self setFrame:r display:YES]; return; }
    NSRect old = _frameRect;
    [self setFrame:self.screen.visibleFrame display:YES];
    _unzoomed = old;
}
- (void)performZoom:(id)s { [self zoom:s]; }
- (void)toggleFullScreen:(id)s {
    [self _mwPost:_isFS ? NSWindowWillExitFullScreenNotification : NSWindowWillEnterFullScreenNotification];
    ui(UI_WINDOW_SET, _wid, UI_W_FULLSCREEN, _isFS ? 0 : 1, 0, 0);
}
- (BOOL)makeFirstResponder:(NSResponder *)r {
    NSResponder *cur = [self firstResponder];
    if (r == cur) return YES;
    if ([r isKindOfClass:[NSTextField class]] && [(NSTextField *)r currentEditor] == (id)cur) return YES;   /* it is being edited already */
    if (![cur resignFirstResponder]) return NO;
    if (r && r != self && (![r acceptsFirstResponder] || ![r becomeFirstResponder])) { _first = self; return NO; }
    _first = r ? r : self;
    if ([r isKindOfClass:[NSTextField class]]) [(NSTextField *)r _mwBeginEditing];   /* its field editor gets the keys */
    return YES;
}
- (BOOL)validateUserInterfaceItem:(id)i { return YES; }

/* ---------------------------------------------------------------- events */
/* SwiftUI's .onKeyPress: the hosts around the view with the focus see a key before it does */
static id host_in(NSView *v) {
    if ([v respondsToSelector:@selector(_mwKeyPress:)]) return v;
    for (NSView *x in v.subviews) { id h = host_in(x); if (h) return h; }
    return nil;
}
static BOOL key_press(NSWindow *w, NSEvent *e) {
    id r = [w firstResponder];
    for (id v = [r isKindOfClass:[NSView class]] ? r : host_in(w.contentView); v; v = [v superview]) if ([v respondsToSelector:@selector(_mwKeyPress:)] && [v _mwKeyPress:e]) return YES;
    return NO;
}
- (void)sendEvent:(NSEvent *)e {
    if ((e.type == NSEventTypeKeyDown || e.type == NSEventTypeKeyUp) && getenv("SCION_TRACE_INPUT"))
        mw_frame_trace("scion: AppKit key %s code=%u\n", e.type == NSEventTypeKeyDown ? "down" : "up", e.keyCode);
    switch (e.type) { /* clicks and keys usually change what controls show */
    case NSEventTypeKeyDown: case NSEventTypeKeyUp: case NSEventTypeLeftMouseDown: case NSEventTypeLeftMouseUp: case NSEventTypeRightMouseDown:
    case NSEventTypeRightMouseUp: case NSEventTypeScrollWheel: [self _mwSetNeedsRender]; break;
    default: break;
    }
    switch (e.type) {
    case NSEventTypeKeyDown: if (!key_press(self, e)) [[self firstResponder] keyDown:e]; break;
    case NSEventTypeKeyUp: [[self firstResponder] keyUp:e]; break;
    case NSEventTypeFlagsChanged: [[self firstResponder] flagsChanged:e]; break;
    case NSEventTypeLeftMouseDown: case NSEventTypeRightMouseDown: case NSEventTypeOtherMouseDown: {
        NSView *v = [_contentView hitTest:e.locationInWindow];
        [_mouseDownView release]; _mouseDownView = [v retain];
        if (!v) break;
        if (e.type == NSEventTypeLeftMouseDown && v != [self firstResponder] && [v acceptsFirstResponder]) [self makeFirstResponder:v];
        if (e.type == NSEventTypeLeftMouseDown) [v mouseDown:e];
        else if (e.type == NSEventTypeRightMouseDown) [v rightMouseDown:e];
        else [v otherMouseDown:e];
        break;
    }
    case NSEventTypeLeftMouseUp: case NSEventTypeRightMouseUp: case NSEventTypeOtherMouseUp: {
        NSView *v = _mouseDownView ? [[_mouseDownView retain] autorelease] : [_contentView hitTest:e.locationInWindow];
        [_mouseDownView release]; _mouseDownView = nil;
        if (e.type == NSEventTypeLeftMouseUp) [v mouseUp:e];
        else if (e.type == NSEventTypeRightMouseUp) [v rightMouseUp:e];
        else [v otherMouseUp:e];
        break;
    }
    case NSEventTypeLeftMouseDragged: case NSEventTypeRightMouseDragged: case NSEventTypeOtherMouseDragged: {
        mw_tracking_update(self, e, NO);
        NSView *v = _mouseDownView ? _mouseDownView : [_contentView hitTest:e.locationInWindow];
        if (e.type == NSEventTypeLeftMouseDragged) [v mouseDragged:e];
        else if (e.type == NSEventTypeRightMouseDragged) [v rightMouseDragged:e];
        else [v otherMouseDragged:e];
        break;
    }
    case NSEventTypeMouseMoved:
        mw_tracking_update(self, e, NO);
        if (_acceptsMouseMovedEvents) [[self firstResponder] mouseMoved:e];
        break;
    case NSEventTypeScrollWheel: [[_contentView hitTest:e.locationInWindow] scrollWheel:e]; break;
    case NSEventTypeSwipe: [[_contentView hitTest:e.locationInWindow] swipeWithEvent:e]; break;
    case NSEventTypeRotate: [[_contentView hitTest:e.locationInWindow] rotateWithEvent:e]; break;
    case NSEventTypeMagnify: [[_contentView hitTest:e.locationInWindow] magnifyWithEvent:e]; break;
    case NSEventTypeMouseEntered: [(NSResponder *)e.trackingArea.owner mouseEntered:e]; break;
    case NSEventTypeMouseExited: [(NSResponder *)e.trackingArea.owner mouseExited:e]; break;
    default: break;
    }
}
- (BOOL)performKeyEquivalent:(NSEvent *)e { return [_contentView performKeyEquivalent:e]; }
- (NSEvent *)nextEventMatchingMask:(NSEventMask)m { return [NSApp nextEventMatchingMask:m untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode dequeue:YES]; }
- (NSEvent *)nextEventMatchingMask:(NSEventMask)m untilDate:(NSDate *)d inMode:(NSRunLoopMode)mode dequeue:(BOOL)dq {
    return [NSApp nextEventMatchingMask:m untilDate:d inMode:mode dequeue:dq];
}
- (void)postEvent:(NSEvent *)e atStart:(BOOL)f { [NSApp postEvent:e atStart:f]; }
- (void)trackEventsMatchingMask:(NSEventMask)m timeout:(NSTimeInterval)t mode:(NSRunLoopMode)mode handler:(void (^)(NSEvent *, BOOL *))h {
    BOOL stop = NO;
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:t];
    while (!stop) {
        NSEvent *e = [NSApp nextEventMatchingMask:m untilDate:until inMode:mode dequeue:YES];
        if (!e) { h(nil, &stop); break; }
        h(e, &stop);
    }
}
- (void)_mwHandleMouse:(NSEvent *)e { [self sendEvent:e]; }
- (void)_mwSetNeedsRender { _needsRender = YES; g_needs_update = YES; }
- (void)_mwRenderNow {
    if (!_isVisible || _closed) return;
    _needsRender = NO;
    mw_render_window(self);
    [_contentView _mwClearNeedsDisplay];
}
- (NSMutableSet *)_mwInside { return _inside; }

/* ---------------------------------------------------------------- drawing, conversions, misc */
- (void)display { [_contentView layoutSubtreeIfNeeded]; [self _mwRenderNow]; }
- (void)displayIfNeeded { if (_needsRender) [self display]; }
- (void)setViewsNeedDisplay:(BOOL)f { if (f) [self _mwSetNeedsRender]; }
- (BOOL)viewsNeedDisplay { return _needsRender; }
- (void)setBackgroundColor:(NSColor *)c { [c retain]; [_backgroundColor release]; _backgroundColor = c; [self _mwSetNeedsRender]; }
- (void)update { }
- (void)disableScreenUpdatesUntilFlush { }
- (void)invalidateShadow { }
- (void)invalidateCursorRectsForView:(NSView *)v { }
- (void)disableCursorRects { }
- (void)enableCursorRects { }
- (void)resetCursorRects { }
- (NSRect)convertRectToBacking:(NSRect)r { return NSMakeRect(r.origin.x * _scale, r.origin.y * _scale, r.size.width * _scale, r.size.height * _scale); }
- (NSRect)convertRectFromBacking:(NSRect)r { return NSMakeRect(r.origin.x / _scale, r.origin.y / _scale, r.size.width / _scale, r.size.height / _scale); }
- (NSPoint)convertPointToBacking:(NSPoint)p { return NSMakePoint(p.x * _scale, p.y * _scale); }
- (NSPoint)convertPointFromBacking:(NSPoint)p { return NSMakePoint(p.x / _scale, p.y / _scale); }
- (NSRect)backingAlignedRect:(NSRect)r options:(NSAlignmentOptions)o { return [self convertRectFromBacking:NSIntegralRect([self convertRectToBacking:r])]; }
- (NSRect)convertRectToScreen:(NSRect)r { return NSOffsetRect(r, _contentRect.origin.x, _contentRect.origin.y); }
- (NSRect)convertRectFromScreen:(NSRect)r { return NSOffsetRect(r, -_contentRect.origin.x, -_contentRect.origin.y); }
- (NSPoint)convertPointToScreen:(NSPoint)p { return NSMakePoint(p.x + _contentRect.origin.x, p.y + _contentRect.origin.y); }
- (NSPoint)convertPointFromScreen:(NSPoint)p { return NSMakePoint(p.x - _contentRect.origin.x, p.y - _contentRect.origin.y); }
- (NSPoint)convertBaseToScreen:(NSPoint)p { return [self convertPointToScreen:p]; }
- (NSPoint)convertScreenToBase:(NSPoint)p { return [self convertPointFromScreen:p]; }
/* one text view per window, lent to whatever is being edited */
- (NSText *)fieldEditor:(BOOL)create forObject:(id)o {
    NSTextView *t = objc_getAssociatedObject(self, "mw_field_editor");
    if (!t && create) {
        t = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 17)] autorelease];
        t.fieldEditor = YES; t.richText = NO; t.verticallyResizable = NO;   /* stays the size of its cell */
        objc_setAssociatedObject(self, "mw_field_editor", t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return (NSText *)t;
}
- (NSButton *)standardWindowButton:(NSWindowButton)b {
    // Windows paints the non-client area. Give AppKit stable controls with
    // the same actions for clients that inspect or lay out the title bar.
    if ((NSUInteger)b > NSWindowZoomButton || !(_styleMask & NSWindowStyleMaskTitled)) return nil;
    NSView *group = objc_getAssociatedObject(self,&standardButtonsKey);
    if (!group) {
        group = [[[NSView alloc] initWithFrame:NSMakeRect(0,0,70,22)] autorelease];
        SEL actions[] = {@selector(performClose:),@selector(performMiniaturize:),@selector(performZoom:)};
        NSWindowStyleMask flags[] = {NSWindowStyleMaskClosable,NSWindowStyleMaskMiniaturizable,NSWindowStyleMaskResizable};
        for (unsigned i=0;i<3;++i) {
            NSButton *button = [NSButton buttonWithTitle:@"" target:self action:actions[i]];
            button.frame = NSMakeRect(7+i*20,4,14,14);
            button.enabled = !!(_styleMask & flags[i]);
            [group addSubview:button];
        }
        [group _mwSetWindow:self];
        objc_setAssociatedObject(self,&standardButtonsKey,group,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return (NSButton *)[group.subviews objectAtIndex:b];
}
- (void)addChildWindow:(NSWindow *)w ordered:(NSWindowOrderingMode)o { [w orderFront:nil]; }
- (void)removeChildWindow:(NSWindow *)w { }
/* sheets: shown as their own window; the handler runs when -endSheet: is called */
- (void)beginSheet:(NSWindow *)w completionHandler:(void (^)(NSModalResponse))h {
    objc_setAssociatedObject(w, "mw_sheet", h, 3 /* copy nonatomic */);
    [w makeKeyAndOrderFront:nil];
}
- (void)beginCriticalSheet:(NSWindow *)w completionHandler:(void (^)(NSModalResponse))h { [self beginSheet:w completionHandler:h]; }
- (void)endSheet:(NSWindow *)w { [self endSheet:w returnCode:NSModalResponseStop]; }
- (void)endSheet:(NSWindow *)w returnCode:(NSModalResponse)r {
    void (^h)(NSModalResponse) = [[objc_getAssociatedObject(w, "mw_sheet") retain] autorelease];
    objc_setAssociatedObject(w, "mw_sheet", nil, 3);
    [w orderOut:nil];
    if (h) h(r);
}
static char keyDirection;
static void key_views(NSView *view, NSMutableArray *result) {
    if (!view || [view isHidden]) return;
    BOOL field = [view isKindOfClass:[NSTextField class]];
    BOOL text = [view isKindOfClass:[NSTextView class]];
    if (field && [(NSTextField *)view isEditable] && [(NSTextField *)view isEnabled]) { [result addObject:view]; return; }
    if (text && [(NSTextView *)view isEditable] && ![(NSTextView *)view isFieldEditor]) { [result addObject:view]; return; }
    if (!field && !text && view.canBecomeKeyView) [result addObject:view];
    for (NSView *child in view.subviews) key_views(child,result);
}
- (NSUInteger)keyViewSelectionDirection {
    return [objc_getAssociatedObject(self,&keyDirection) unsignedIntegerValue];
}
- (void)_mwAdvanceKeyView:(id)current backwards:(BOOL)previous {
    if ([current isKindOfClass:[NSTextView class]] && [(NSTextView *)current isFieldEditor] &&
            [(id)[(NSTextView *)current delegate] isKindOfClass:[NSView class]]) current = (NSView *)[(NSTextView *)current delegate];
    NSMutableArray *views = [NSMutableArray array];
    key_views(self.contentView,views);
    [views sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        NSRect p = [a convertRect:a.bounds toView:nil], q = [b convertRect:b.bounds toView:nil];
        if (fabs(NSMidY(p) - NSMidY(q)) > 4) return NSMidY(p) > NSMidY(q) ? NSOrderedAscending : NSOrderedDescending;
        return p.origin.x < q.origin.x ? NSOrderedAscending : p.origin.x > q.origin.x ? NSOrderedDescending : NSOrderedSame;
    }];
    NSUInteger count = views.count;
    if (!count) return;
    NSUInteger idx = [views indexOfObjectIdenticalTo:current];
    NSUInteger dest = [views indexOfObjectIdenticalTo:self.initialFirstResponder];
    if (idx != NSNotFound) {
        dest = (idx + (previous ? count-1 : 1)) % count;
        if (previous) {
            for (NSView *v in views) if (v.nextKeyView == current) {
                dest = [views indexOfObjectIdenticalTo:v]; break;
            }
        } else {
            NSView *nextView = [current nextKeyView];
            for (int i=0; nextView && nextView != current && i<100; i++, nextView=nextView.nextKeyView) {
                NSUInteger next = [views indexOfObjectIdenticalTo:nextView];
                if (next != NSNotFound) { dest = next; break; }
            }
        }
    } else if (dest == NSNotFound) dest = previous ? count-1 : 0;
    NSNumber *saved = [objc_getAssociatedObject(self,&keyDirection) retain];
    objc_setAssociatedObject(self,&keyDirection,previous ? @2 : @1,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try { if (views[dest] != current) [self makeFirstResponder:views[dest]]; else if ([current isKindOfClass:[NSTextField class]]) [(NSTextField *)current selectText:nil]; }
    @finally {
        objc_setAssociatedObject(self,&keyDirection,saved,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [saved release];
    }
}
- (void)selectNextKeyView:(id)s { [self _mwAdvanceKeyView:self.firstResponder backwards:NO]; }
- (void)selectPreviousKeyView:(id)s { [self _mwAdvanceKeyView:self.firstResponder backwards:YES]; }
- (void)selectKeyViewFollowingView:(NSView *)v { [self _mwAdvanceKeyView:v backwards:NO]; }
- (void)selectKeyViewPrecedingView:(NSView *)v { [self _mwAdvanceKeyView:v backwards:YES]; }
- (void)recalculateKeyViewLoop { /* The ordering is rebuilt at every traversal. */ }
- (void)setDynamicDepthLimit:(BOOL)f { }
- (void)registerForDraggedTypes:(NSArray *)t { objc_setAssociatedObject(self, "mw_drag_types", t, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (void)unregisterDraggedTypes { [self registerForDraggedTypes:nil]; }
- (instancetype)animator { return self; }
- (void)setAppearance:(NSAppearance *)a { if (a == _appearance) return; [a retain]; [_appearance release]; _appearance = a; mw_appearance_changed(self); }
@end
@implementation NSPanel @end

void mw_window_event(NSWindow *w, const MwEvent *e) { [w _mwHandle:e]; }

/* layout and display pass, once per event-loop pass when something asked for it */
void mw_windows_update(void) {
    if (!g_needs_update) return;
    g_needs_update = NO;
    for (NSWindow *w in [[g_windows copy] autorelease]) {
        if (!w.isVisible) continue;
        [[w _mwRootView] layoutSubtreeIfNeeded];   /* the real root: apps may override -contentView */
        [w displayIfNeeded];
    }
    mw_ax_update();
}

/* ======================================================================= tracking areas */
@implementation NSTrackingArea { NSRect _rect; NSTrackingAreaOptions _options; id _owner; NSDictionary *_userInfo; @public NSView *_view; }
- (instancetype)initWithRect:(NSRect)r options:(NSTrackingAreaOptions)o owner:(id)owner userInfo:(NSDictionary *)u {
    if ((self = [super init])) { _rect = r; _options = o; _owner = owner; _userInfo = [u copy]; }
    return self;
}
- (void)dealloc { [_userInfo release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [[NSTrackingArea alloc] initWithRect:_rect options:_options owner:_owner userInfo:_userInfo]; }
- (NSRect)rect { return _rect; }
- (NSTrackingAreaOptions)options { return _options; }
- (id)owner { return _owner; }
- (NSDictionary *)userInfo { return _userInfo; }
@end

static void collect_areas(NSView *v, NSMutableArray *out) {
    if (v.isHidden) return;
    for (NSTrackingArea *a in v.trackingAreas) [out addObject:@[a, v]];
    for (NSView *s in v.subviews) collect_areas(s, out);
}
static NSEvent *area_event(NSEventType t, NSEvent *src, NSTrackingArea *a, NSWindow *w) {
    NSEvent *e = [NSEvent otherEventWithType:t location:src ? src.locationInWindow : NSZeroPoint modifierFlags:[NSEvent modifierFlags]
                                   timestamp:src ? src.timestamp : 0 windowNumber:w.windowNumber context:nil subtype:0 data1:0 data2:0];
    mw_event_set_area(e, a);
    return e;
}
/* mouse moved inside the window (e) or left it (exited): mouseEntered:/mouseExited:/mouseMoved: for the tracking areas */
void mw_tracking_update(NSWindow *w, NSEvent *e, BOOL exited) {
    NSMutableSet *inside = [w _mwInside];
    NSMutableArray *areas = [NSMutableArray array];
    if (!exited) collect_areas([w _mwRootView], areas);
    NSMutableSet *now = [NSMutableSet set];
    for (NSArray *p in areas) {
        NSTrackingArea *a = p[0]; NSView *v = p[1];
        NSRect r = (a.options & NSTrackingInVisibleRect) ? v.bounds : a.rect;
        NSPoint q = [v convertPoint:e.locationInWindow fromView:nil];
        if (!NSMouseInRect(q, r, v.isFlipped)) continue;
        NSValue *k = [NSValue valueWithPointer:a];
        [now addObject:k];
        if (![inside containsObject:k] && (a.options & NSTrackingMouseEnteredAndExited)) [a.owner mouseEntered:area_event(NSEventTypeMouseEntered, e, a, w)];
        if ((a.options & NSTrackingMouseMoved) && e.type == NSEventTypeMouseMoved && a.owner != [w firstResponder]) [a.owner mouseMoved:e];
    }
    for (NSValue *k in [[inside copy] autorelease]) {
        if ([now containsObject:k]) continue;
        NSTrackingArea *a = [k pointerValue];
        BOOL alive = NO;
        if (!exited) for (NSArray *p in areas) if (p[0] == a) alive = YES;
        if ((alive || exited) && (a.options & NSTrackingMouseEnteredAndExited)) [a.owner mouseExited:area_event(NSEventTypeMouseExited, e, a, w)];
        [inside removeObject:k];
    }
    for (id k in now) [inside addObject:k];
}

/* ======================================================================= NSView */
@interface NSView () {
    NSMutableArray *_subs, *_areas, *_cons;
    NSView *_super; NSWindow *_win;
    BOOL _backing; /* the layer is ours (makeBackingLayer) */
    NSMutableDictionary *_prio;
}
@end
static char touchMaskKey, localAXRoleKey, localAXSubroleKey, localAXEnabledKey;
@interface NSButton (MWLocalAX)
- (NSInteger)_mwButtonType;
@end
@implementation NSView
@synthesize accessibilityLabel = _accessibilityLabel, accessibilityTitle = _accessibilityTitle,
    accessibilityValue = _accessibilityValue;

/* Public, in-process accessibility metadata for application-owned views.
 * The native host's accessibility traversal and external accessibility APIs
 * are unchanged. Explicit labels, titles and values retain precedence. */
- (NSString *)accessibilityRole {
    NSString *role = objc_getAssociatedObject(self, &localAXRoleKey);
    if (role) return role;
    if ([self isKindOfClass:[NSPopUpButton class]]) return @"AXPopUpButton";
    if ([self isKindOfClass:[NSButton class]]) {
        NSInteger type = [(NSButton *)self _mwButtonType];
        return type == NSButtonTypeSwitch ? @"AXCheckBox" : type == NSButtonTypeRadio ? @"AXRadioButton" : @"AXButton";
    }
    if ([self isKindOfClass:[NSTextField class]]) return ((NSTextField *)self).isEditable ? @"AXTextField" : @"AXStaticText";
    if ([self isKindOfClass:[NSTextView class]]) return @"AXTextArea";
    if ([self isKindOfClass:[NSSlider class]]) return @"AXSlider";
    if ([self isKindOfClass:[NSProgressIndicator class]]) return @"AXProgressIndicator";
    if ([self isKindOfClass:[NSImageView class]]) return @"AXImage";
    if ([self isKindOfClass:[NSSegmentedControl class]]) return @"AXGroup";
    if ([self isKindOfClass:[NSOutlineView class]]) return @"AXOutline";
    if ([self isKindOfClass:[NSTableView class]]) return @"AXTable";
    return nil;
}
- (void)setAccessibilityRole:(NSString *)role {
    objc_setAssociatedObject(self, &localAXRoleKey, role, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
- (NSString *)accessibilitySubrole { return objc_getAssociatedObject(self, &localAXSubroleKey); }
- (void)setAccessibilitySubrole:(NSString *)subrole {
    objc_setAssociatedObject(self, &localAXSubroleKey, subrole, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
- (BOOL)isAccessibilityEnabled {
    if ([self isKindOfClass:[NSControl class]] && !((NSControl *)self).isEnabled) return NO;
    NSNumber *explicit = objc_getAssociatedObject(self, &localAXEnabledKey);
    return explicit ? explicit.boolValue : YES;
}
- (void)setAccessibilityEnabled:(BOOL)enabled {
    objc_setAssociatedObject(self, &localAXEnabledKey, @(enabled), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSString *)accessibilityLabel {
    if (_accessibilityLabel) return _accessibilityLabel;
    if (_accessibilityTitle) return nil; /* let the app's explicit title take precedence */
    if ([self isKindOfClass:[NSButton class]] && ![self isKindOfClass:[NSPopUpButton class]]) {
        NSButton *button = (NSButton *)self;
        return button.title.length ? button.title : button.image.accessibilityDescription;
    }
    if ([self isKindOfClass:[NSTextField class]] && ![self isKindOfClass:[NSSecureTextField class]] &&
        ((NSTextField *)self).isEditable) return ((NSTextField *)self).placeholderString;
    if ([self isKindOfClass:[NSImageView class]]) return ((NSImageView *)self).image.accessibilityDescription;
    return nil;
}
- (NSString *)accessibilityTitle {
    if (_accessibilityTitle) return _accessibilityTitle;
    if ([self isKindOfClass:[NSButton class]] && ![self isKindOfClass:[NSPopUpButton class]])
        return ((NSButton *)self).title;
    return nil;
}
- (id)accessibilityValue {
    if (_accessibilityValue) return _accessibilityValue;
    if ([self isKindOfClass:[NSPopUpButton class]]) return ((NSPopUpButton *)self).titleOfSelectedItem;
    if ([self isKindOfClass:[NSButton class]]) {
        NSButton *button = (NSButton *)self;
        NSInteger type = [button _mwButtonType];
        if (type == NSButtonTypeSwitch || type == NSButtonTypeRadio) return @(button.state);
    }
    /* Never retrieve a secure text field's underlying contents by default. */
    if ([self isKindOfClass:[NSSecureTextField class]]) return nil;
    if ([self isKindOfClass:[NSTextField class]]) {
        NSTextField *field = (NSTextField *)self;
        NSText *editor = field.currentEditor;
        return editor ? editor.string : field.stringValue;
    }
    if ([self isKindOfClass:[NSTextView class]]) {
        NSTextView *editor = (NSTextView *)self;
        /* Window-owned field editors can be shared with secure text controls.
         * Only expose ordinary standalone document editor text here. */
        return editor.fieldEditor ? nil : editor.string;
    }
    if ([self isKindOfClass:[NSSlider class]]) return @(((NSSlider *)self).doubleValue);
    if ([self isKindOfClass:[NSProgressIndicator class]]) {
        NSProgressIndicator *progress = (NSProgressIndicator *)self;
        return progress.isIndeterminate ? nil : @(progress.doubleValue);
    }
    return nil;
}
- (NSUInteger)allowedTouchTypes {
    NSNumber *mask = objc_getAssociatedObject(self,&touchMaskKey);
    return mask ? mask.unsignedIntegerValue : (self.acceptsTouchEvents ? 2u : 0u);
}
- (void)setAllowedTouchTypes:(NSUInteger)mask {
    self.acceptsTouchEvents = !!(mask & 2u);
    objc_setAssociatedObject(self,&touchMaskKey,@(mask),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
+ (void)initialize { }
- (instancetype)init { return [self initWithFrame:NSZeroRect]; }
- (instancetype)initWithFrame:(NSRect)r {
    if ((self = [super init])) {
        _frame = r; _bounds = NSMakeRect(0, 0, r.size.width, r.size.height);
        _autoresizesSubviews = YES; _alphaValue = 1; _translatesAutoresizingMaskIntoConstraints = YES; _postsFrameChangedNotifications = YES;
        _needsDisplay = YES;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c { return mw_nib_init_view(self, c); }
- (void)dealloc {
    for (NSView *v in _subs) { v->_super = nil; [v setNextResponder:nil]; }
    if (_layer.delegate == self) _layer.delegate = nil;
    [_subs release]; [_areas release]; [_cons release]; [_layer release]; [_prio release];
    [_identifier release]; [_toolTip release]; [_appearance release];
    [_accessibilityLabel release]; [_accessibilityIdentifier release]; [_accessibilityHelp release]; [_accessibilityTitle release]; [_accessibilityValue release];
    [super dealloc];
}
- (NSWindow *)window { return _win; }
- (NSView *)superview { return _super; }
- (NSArray *)subviews { return _subs ? [[_subs copy] autorelease] : @[]; }
- (void)setSubviews:(NSArray *)a {
    for (NSView *v in [[_subs copy] autorelease]) if (![a containsObject:v]) [v removeFromSuperview];
    for (NSView *v in a) if (v->_super != self) [self addSubview:v];
    [_subs setArray:a];
}
- (BOOL)isFlipped { return NO; }
- (BOOL)isOpaque { return NO; }
- (BOOL)wantsUpdateLayer { return NO; }
- (BOOL)inLiveResize { return NO; }
- (BOOL)canBecomeKeyView { return [self acceptsFirstResponder] && !self.isHiddenOrHasHiddenAncestor; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (BOOL)isHiddenOrHasHiddenAncestor { for (NSView *v = self; v; v = v->_super) if (v.isHidden) return YES; return NO; }
- (NSAppearance *)effectiveAppearance { return _appearance ? _appearance : _super ? _super.effectiveAppearance : _win ? _win.effectiveAppearance : [NSApp effectiveAppearance] ?: mw_system_appearance(); }
- (void)setAppearance:(NSAppearance *)a { [a retain]; [_appearance release]; _appearance = a; self.needsDisplay = YES; }
- (NSRect)visibleRect {
    if (self.isHiddenOrHasHiddenAncestor) return NSZeroRect;
    NSRect exposed = self.bounds;
    if (NSIsEmptyRect(exposed)) return NSZeroRect;

    /* render_body clips each view and its descendants to that view's bounds.
     * Accumulate the same rectangular clips in ancestor coordinate spaces,
     * then convert the surviving rectangle back into this view's bounds.
     * Conversion handles changed origins, bounds scale, and flipped axes. */
    NSView *space = self;
    for (NSView *ancestor = space.superview; ancestor; ancestor = space.superview) {
        if (NSIsEmptyRect(space.frame) || NSIsEmptyRect(ancestor.bounds)) return NSZeroRect;
        exposed = NSIntersectionRect([space convertRect:exposed toView:ancestor], ancestor.bounds);
        if (NSIsEmptyRect(exposed)) return NSZeroRect;
        space = ancestor;
    }
    if (NSIsEmptyRect(space.frame)) return NSZeroRect;
    if (space != self) exposed = NSIntersectionRect(self.bounds, [self convertRect:exposed fromView:space]);
    return exposed;
}
- (NSSize)intrinsicContentSize { return NSMakeSize(-1, -1); } /* NSViewNoIntrinsicMetric */
- (NSSize)fittingSize { NSSize s = [self intrinsicContentSize]; return s.width >= 0 && s.height >= 0 ? s : mw_fitting_size(self); }
- (NSEdgeInsets)safeAreaInsets { return self.additionalSafeAreaInsets; }   /* no title bar overlaps the content here */
- (NSEdgeInsets)additionalSafeAreaInsets { NSValue *v = objc_getAssociatedObject(self, @selector(additionalSafeAreaInsets)); NSEdgeInsets e = NSEdgeInsetsZero; if (v) [v getValue:&e]; return e; }
- (void)setAdditionalSafeAreaInsets:(NSEdgeInsets)e {
    objc_setAssociatedObject(self, @selector(additionalSafeAreaInsets), [NSValue valueWithBytes:&e objCType:@encode(NSEdgeInsets)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.needsLayout = YES;
}
- (NSRect)safeAreaRect {
    NSEdgeInsets e = self.safeAreaInsets; NSRect b = _bounds;
    return NSMakeRect(b.origin.x + e.left, b.origin.y + (self.isFlipped ? e.top : e.bottom), b.size.width - e.left - e.right, b.size.height - e.top - e.bottom);
}
- (NSUserInterfaceLayoutDirection)userInterfaceLayoutDirection { return NSUserInterfaceLayoutDirectionLeftToRight; }
- (NSViewController *)viewController { return nil; }
- (CGFloat)firstBaselineOffsetFromTop { return 0; }
- (CGFloat)lastBaselineOffsetFromBottom { return 0; }
- (CGFloat)baselineOffsetFromBottom { return 0; }
- (instancetype)animator { return self; }

/* ---------------------------------------------------------------- geometry */
/* -setFrame: goes through -setFrameOrigin: and -setFrameSize: (as in AppKit), so subclasses that override those see every change */
- (void)setFrame:(NSRect)r {
    BOOL post = _postsFrameChangedNotifications; _postsFrameChangedNotifications = NO;
    BOOL changed = !NSEqualRects(r, _frame);
    [self setFrameOrigin:r.origin];
    [self setFrameSize:r.size];
    _postsFrameChangedNotifications = post;
    if (post && changed) [[NSNotificationCenter defaultCenter] postNotificationName:NSViewFrameDidChangeNotification object:self];
}
- (void)setFrameOrigin:(NSPoint)p {
    if (NSEqualPoints(p, _frame.origin)) return;
    _frame.origin = p;
    [_win _mwSetNeedsRender];
    if (_postsFrameChangedNotifications) [[NSNotificationCenter defaultCenter] postNotificationName:NSViewFrameDidChangeNotification object:self];
}
- (void)setFrameSize:(NSSize)s {
    NSSize old = _frame.size;
    if (NSEqualSizes(old, s)) return;
    _frame.size = s;
    [_win _mwSetNeedsRender];
    _bounds.size = s;
    if (_autoresizesSubviews) [self resizeSubviewsWithOldSize:old];
    if (_layer && _backing) {
        _layer.frame = NSMakeRect(0, 0, s.width, s.height);
        [_layer resizeSublayersWithOldSize:old];
    }
    _needsLayout = YES; g_needs_update = YES;
    _needsDisplay = YES;
    if (_postsFrameChangedNotifications) [[NSNotificationCenter defaultCenter] postNotificationName:NSViewFrameDidChangeNotification object:self];
}
- (void)setBounds:(NSRect)b {
    _bounds = b;
    [_win _mwSetNeedsRender];
    if (_postsBoundsChangedNotifications) [[NSNotificationCenter defaultCenter] postNotificationName:NSViewBoundsDidChangeNotification object:self];
}
- (void)setBoundsOrigin:(NSPoint)p { [self setBounds:NSMakeRect(p.x, p.y, _bounds.size.width, _bounds.size.height)]; }
- (void)setBoundsSize:(NSSize)s { [self setBounds:NSMakeRect(_bounds.origin.x, _bounds.origin.y, s.width, s.height)]; }
- (void)resizeSubviewsWithOldSize:(NSSize)old { for (NSView *v in [[_subs copy] autorelease]) [v resizeWithOldSuperviewSize:old]; }
static void spread(CGFloat delta, CGFloat *a, BOOL fa, CGFloat *b, BOOL fb, CGFloat *c, BOOL fc) {
    CGFloat total = (fa ? *a : 0) + (fb ? *b : 0) + (fc ? *c : 0);
    int n = fa + fb + fc;
    if (!n) return;
    if (total > 0) { if (fa) *a += delta * *a / total; if (fb) *b += delta * *b / total; if (fc) *c += delta * *c / total; }
    else { if (fa) *a += delta / n; if (fb) *b += delta / n; if (fc) *c += delta / n; }
}
- (void)resizeWithOldSuperviewSize:(NSSize)old {
    NSSize now = _super.bounds.size;
    NSAutoresizingMaskOptions m = _autoresizingMask;
    NSRect f = _frame;
    CGFloat l = f.origin.x, w = f.size.width, r = old.width - NSMaxX(f);
    spread(now.width - old.width, &l, (m & NSViewMinXMargin) != 0, &w, (m & NSViewWidthSizable) != 0, &r, (m & NSViewMaxXMargin) != 0);
    CGFloat b = f.origin.y, h = f.size.height, t = old.height - NSMaxY(f);
    spread(now.height - old.height, &b, (m & NSViewMinYMargin) != 0, &h, (m & NSViewHeightSizable) != 0, &t, (m & NSViewMaxYMargin) != 0);
    if (!(m & (NSViewMinYMargin | NSViewHeightSizable | NSViewMaxYMargin)) && !_super.isFlipped) b = f.origin.y; /* pinned to the bottom */
    [self setFrame:NSMakeRect(l, b, fmax(w, 0), fmax(h, 0))];
}

/* ---------------------------------------------------------------- hierarchy */
- (void)addSubview:(NSView *)v { [self addSubview:v positioned:NSWindowAbove relativeTo:nil]; }
- (void)addSubview:(NSView *)v positioned:(NSWindowOrderingMode)place relativeTo:(NSView *)other {
    if (!v || v == self) return;
    [v retain];
    if (v->_super) [v removeFromSuperview];
    if (!_subs) _subs = [[NSMutableArray alloc] init];
    NSUInteger i = other ? [_subs indexOfObjectIdenticalTo:other] : NSNotFound;
    if (i == NSNotFound) { if (place == NSWindowBelow) [_subs insertObject:v atIndex:0]; else [_subs addObject:v]; }
    else [_subs insertObject:v atIndex:place == NSWindowBelow ? i : i + 1];
    [v viewWillMoveToSuperview:self];
    v->_super = self;
    [v setNextResponder:self];
    [v _mwSetWindow:_win];
    [v viewDidMoveToSuperview];
    [self didAddSubview:v];
    [v release];
    _needsLayout = YES; g_needs_update = YES;
    [_win _mwSetNeedsRender];
}
- (void)removeFromSuperview {
    NSView *s = _super;
    if (!s) return;
    [s willRemoveSubview:self];
    /* as in Cocoa: the ancestors' constraints that mention this view (or a view inside it) go away with it */
    for (NSView *a = s; a; a = a->_super) {
        if (!a->_cons.count) continue;
        for (NSLayoutConstraint *c in [[a->_cons copy] autorelease]) {
            id f = c.firstItem, g = c.secondItem;
            BOOL inside = ([f isKindOfClass:[NSView class]] && [f isDescendantOf:self]) || ([g isKindOfClass:[NSView class]] && [g isDescendantOf:self]);
            if (inside) [a removeConstraint:c];
        }
    }
    [self retain];
    if (_win) {   /* also when it holds the field being edited */
        NSResponder *fr = [_win firstResponder];
        if (fr == self || ([fr isKindOfClass:[NSView class]] && [(NSView *)fr isDescendantOf:self])) [_win makeFirstResponder:nil];
    }
    [_win _mwSetNeedsRender];
    [self viewWillMoveToSuperview:nil];
    _super = nil;
    [self setNextResponder:nil];
    [self _mwSetWindow:nil];
    [s->_subs removeObjectIdenticalTo:self];
    [self viewDidMoveToSuperview];
    [self release];
}
- (void)replaceSubview:(NSView *)old with:(NSView *)v {
    NSUInteger i = [_subs indexOfObjectIdenticalTo:old];
    if (i == NSNotFound) { [self addSubview:v]; return; }
    NSView *before = i ? [_subs objectAtIndex:i - 1] : nil;
    [old removeFromSuperview];
    if (before) [self addSubview:v positioned:NSWindowAbove relativeTo:before];
    else [self addSubview:v positioned:NSWindowBelow relativeTo:nil];
}
- (void)sortSubviewsUsingFunction:(NSComparisonResult (*)(id, id, void *))f context:(void *)c {
    [_subs sortUsingComparator:^NSComparisonResult(id a, id b) { return f(a, b, c); }];
}
- (BOOL)isDescendantOf:(NSView *)v { for (NSView *s = self; s; s = s->_super) if (s == v) return YES; return NO; }
- (NSView *)ancestorSharedWithView:(NSView *)v { for (NSView *s = self; s; s = s->_super) if ([v isDescendantOf:s]) return s; return nil; }
- (NSView *)viewWithTag:(NSInteger)t {
    if (self.tag == t) return self;
    for (NSView *v in _subs) { NSView *r = [v viewWithTag:t]; if (r) return r; }
    return nil;
}
- (void)viewWillMoveToWindow:(NSWindow *)w { }
- (void)viewDidMoveToWindow { }
- (void)viewWillMoveToSuperview:(NSView *)v { }
- (void)viewDidMoveToSuperview { }
- (void)didAddSubview:(NSView *)v { }
- (void)willRemoveSubview:(NSView *)v { }
- (void)viewDidChangeBackingProperties { }
- (void)viewDidChangeEffectiveAppearance { }
- (void)viewDidHide { }
- (void)viewDidUnhide { }
- (void)viewWillStartLiveResize { }
- (void)viewDidEndLiveResize { }
- (void)_mwBindLayer {
    if (!_win || !_layer) return;
    if ([_layer respondsToSelector:@selector(_mwSetHostWindow:)]) [_layer _mwSetHostWindow:[_win _mwHwnd]];
    if (_backing) _layer.contentsScale = _win.backingScaleFactor;
}
- (void)_mwSetWindow:(NSWindow *)w {
    if (w != _win) {
        [self viewWillMoveToWindow:w];
        if (_win && !w && [_layer respondsToSelector:@selector(_mwSetHostWindow:)]) [_layer _mwSetHostWindow:~0ull];
        _win = w;
        [self _mwBindLayer];
        for (NSView *v in [[_subs copy] autorelease]) [v _mwSetWindow:w];
        _needsDisplay = _needsLayout = YES; g_needs_update = YES;
        [w _mwSetNeedsRender];
        [self viewDidMoveToWindow];
        if (w) [self updateTrackingAreas];
    }
}
- (void)_mwDetachLayers {
    if ([_layer respondsToSelector:@selector(_mwSetHostWindow:)]) [_layer _mwSetHostWindow:~0ull];
    for (NSView *v in [[_subs copy] autorelease]) [v _mwDetachLayers];
}
- (void)_mwBackingChanged {
    if (_layer && _backing) _layer.contentsScale = _win.backingScaleFactor;
    [self viewDidChangeBackingProperties];
    for (NSView *v in [[_subs copy] autorelease]) [v _mwBackingChanged];
}
- (void)setHidden:(BOOL)h {
    if (h == _hidden) return;
    _hidden = h;
    [_win _mwSetNeedsRender];
    if (_layer) _layer.hidden = h;
    if (h) [self viewDidHide]; else [self viewDidUnhide];
    if (_super) { _super.needsLayout = YES; }
}

/* ---------------------------------------------------------------- layers */
- (CALayer *)makeBackingLayer { return [CALayer layer]; }
- (void)setWantsLayer:(BOOL)f {
    _wantsLayer = f;
    if (f && !_layer) {
        _layer = [[self makeBackingLayer] retain];
        _backing = YES;
        _layer.frame = NSMakeRect(0, 0, _frame.size.width, _frame.size.height);
        _layer.delegate = self;
        observe_layer(_layer, self, YES);
        [self _mwBindLayer];
        [_win _mwSetNeedsRender];
    }
}
- (void)setLayer:(CALayer *)l {
    if (l == _layer) return;
    observe_layer(_layer, self, NO);
    if (_layer.delegate == self) _layer.delegate = nil;
    [l retain]; [_layer release]; _layer = l;
    _backing = NO;
    if (l && NSIsEmptyRect(l.frame)) l.frame = NSMakeRect(0, 0, _frame.size.width, _frame.size.height);
    observe_layer(l, self, YES);
    [self _mwBindLayer];
    [_win _mwSetNeedsRender];
}

/* ---------------------------------------------------------------- display and layout */
/* a Metal view's own content is not in the window bitmap: it redraws through Metal */
- (void)setNeedsDisplay:(BOOL)f { _needsDisplay = f; if (f && _win && ![_layer isKindOfClass:NSClassFromString(@"CAMetalLayer")]) [_win _mwSetNeedsRender]; }
- (void)setNeedsDisplayInRect:(NSRect)r { [self setNeedsDisplay:YES]; }
- (void)_mwClearNeedsDisplay { _needsDisplay = NO; for (NSView *v in _subs) [v _mwClearNeedsDisplay]; }
- (void)_mwLayerChanged { [_win _mwSetNeedsRender]; } /* our layer's background, corners, border or opacity changed */
- (void)setAlphaValue:(CGFloat)a { if (a == _alphaValue) return; _alphaValue = a; [_win _mwSetNeedsRender]; }
- (void)setNeedsLayout:(BOOL)f { _needsLayout = f; if (f) g_needs_update = YES; }
- (void)drawRect:(NSRect)r { }
- (void)updateLayer { }
- (void)display { [_win display]; }
- (void)displayRect:(NSRect)r { [_win display]; }
- (void)displayIfNeeded { [_win displayIfNeeded]; }
- (void)displayRectIgnoringOpacity:(NSRect)r { [_win display]; }
- (void)lockFocus { }
- (void)unlockFocus { }
- (void)layout { }
- (void)layoutSubtreeIfNeeded {
    static int depth;
    if (!depth++) mw_solve_layout(self); /* constraints first (whole subtree), then each view's -layout */
    if (_needsLayout) { _needsLayout = NO; [self layout]; }
    for (NSView *v in [[_subs copy] autorelease]) [v layoutSubtreeIfNeeded];
    depth--;
}
- (void)updateConstraints { }
- (void)updateConstraintsForSubtreeIfNeeded { }
- (void)setNeedsUpdateConstraints:(BOOL)f { }
- (NSArray *)constraints { return _cons ? [[_cons copy] autorelease] : @[]; }
- (void)addConstraint:(NSLayoutConstraint *)c { if (!_cons) _cons = [[NSMutableArray alloc] init]; if (c && ![_cons containsObject:c]) { [_cons addObject:c]; [c _mwSetActiveFlag:YES]; self.needsLayout = YES; } }   /* adding activates (Cocoa) */
- (void)addConstraints:(NSArray *)a { for (NSLayoutConstraint *c in a) [self addConstraint:c]; }
- (void)removeConstraint:(NSLayoutConstraint *)c { if ([_cons containsObject:c]) [c _mwSetActiveFlag:NO]; [_cons removeObjectIdenticalTo:c]; self.needsLayout = YES; }
- (void)removeConstraints:(NSArray *)a { for (NSLayoutConstraint *c in a) [self removeConstraint:c]; }
- (NSLayoutPriority)contentHuggingPriorityForOrientation:(NSLayoutConstraintOrientation)o {
    NSNumber *n = _prio[[NSString stringWithFormat:@"h%ld", (long)o]]; return n ? [n floatValue] : NSLayoutPriorityDefaultLow;
}
- (void)setContentHuggingPriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o {
    if (!_prio) _prio = [[NSMutableDictionary alloc] init];
    _prio[[NSString stringWithFormat:@"h%ld", (long)o]] = @(p);
}
- (NSLayoutPriority)contentCompressionResistancePriorityForOrientation:(NSLayoutConstraintOrientation)o {
    NSNumber *n = _prio[[NSString stringWithFormat:@"c%ld", (long)o]]; return n ? [n floatValue] : NSLayoutPriorityDefaultHigh;
}
- (void)setContentCompressionResistancePriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o {
    if (!_prio) _prio = [[NSMutableDictionary alloc] init];
    _prio[[NSString stringWithFormat:@"c%ld", (long)o]] = @(p);
}
- (void)invalidateIntrinsicContentSize { if (_super) _super.needsLayout = YES; }

/* ---------------------------------------------------------------- coordinates */
/* Match render_view's translation, optional flip and non-uniform bounds
 * scale. Backing (pixel) conversion is a separate operation. */
typedef struct { MWViewAxis x, y; } MWViewAxes;
- (MWViewAxes)_mwViewAxes {
    BOOL scale = _bounds.size.width > 0 && _bounds.size.height > 0;
    BOOL reverseY = (self.isFlipped != (_super && _super.isFlipped));
    return (MWViewAxes){
        mw_view_axis(_bounds.origin.x, _bounds.size.width, _frame.origin.x, _frame.size.width, NO, scale),
        mw_view_axis(_bounds.origin.y, _bounds.size.height, _frame.origin.y, _frame.size.height, reverseY, scale)
    };
}
- (NSPoint)_mwToSuper:(NSPoint)p {
    MWViewAxes a = [self _mwViewAxes];
    return NSMakePoint(mw_view_axis_out(a.x, p.x), mw_view_axis_out(a.y, p.y));
}
- (NSPoint)_mwFromSuper:(NSPoint)p {
    MWViewAxes a = [self _mwViewAxes];
    return NSMakePoint(mw_view_axis_in(a.x, p.x), mw_view_axis_in(a.y, p.y));
}
/* Stop at the nearest shared coordinate space. Going up to the window
 * unnecessarily would lose local precision or invert a collapsed ancestor. */
static NSView *mw_common_space(NSView *a, NSView *b) {
    NSView *x = a, *y = b;
    while (x != y) {
        x = x ? x.superview : b;
        y = y ? y.superview : a;
    }
    return x;
}
static NSPoint mw_point_down(NSView *v, NSView *ancestor, NSPoint p) {
    if (v == ancestor) return p;
    return [v _mwFromSuper:mw_point_down(v.superview, ancestor, p)];
}
static NSPoint mw_convert_point(NSPoint p, NSView *src, NSView *dst) {
    if (src == dst) return p;
    NSView *ancestor = src && dst ? mw_common_space(src, dst) : nil;
    for (; src != ancestor; src = src.superview) p = [src _mwToSuper:p];
    return mw_point_down(dst, ancestor, p);
}
static NSSize mw_convert_size(NSSize s, NSView *src, NSView *dst) {
    s = NSMakeSize(fabs(s.width), fabs(s.height));
    if (src == dst) return s;
    NSView *ancestor = src && dst ? mw_common_space(src, dst) : nil;
    for (; src != ancestor; src = src.superview) {
        MWViewAxes a = [src _mwViewAxes];
        s = NSMakeSize(mw_view_axis_length_out(a.x, s.width), mw_view_axis_length_out(a.y, s.height));
    }
    /* Axis-aligned length scales commute; no translations or flips apply. */
    for (; dst != ancestor; dst = dst.superview) {
        MWViewAxes a = [dst _mwViewAxes];
        s = NSMakeSize(mw_view_axis_length_in(a.x, s.width), mw_view_axis_length_in(a.y, s.height));
    }
    return s;
}
- (NSPoint)convertPoint:(NSPoint)p fromView:(NSView *)v { return mw_convert_point(p, v, self); }
- (NSPoint)convertPoint:(NSPoint)p toView:(NSView *)v { return mw_convert_point(p, self, v); }
- (NSSize)convertSize:(NSSize)s fromView:(NSView *)v { return mw_convert_size(s, v, self); }
- (NSSize)convertSize:(NSSize)s toView:(NSView *)v { return mw_convert_size(s, self, v); }
static NSRect rect_of(NSPoint a, NSPoint b) { return NSMakeRect(fmin(a.x, b.x), fmin(a.y, b.y), fabs(b.x - a.x), fabs(b.y - a.y)); }
- (NSRect)convertRect:(NSRect)r fromView:(NSView *)v {
    return rect_of([self convertPoint:r.origin fromView:v], [self convertPoint:NSMakePoint(NSMaxX(r), NSMaxY(r)) fromView:v]);
}
- (NSRect)convertRect:(NSRect)r toView:(NSView *)v {
    return rect_of([self convertPoint:r.origin toView:v], [self convertPoint:NSMakePoint(NSMaxX(r), NSMaxY(r)) toView:v]);
}
- (CGFloat)_mwScale { return _win ? _win.backingScaleFactor : mw_scale0(); }
- (NSRect)convertRectToBacking:(NSRect)r { CGFloat s = [self _mwScale]; return NSMakeRect(r.origin.x * s, r.origin.y * s, r.size.width * s, r.size.height * s); }
- (NSRect)convertRectFromBacking:(NSRect)r { CGFloat s = [self _mwScale]; return NSMakeRect(r.origin.x / s, r.origin.y / s, r.size.width / s, r.size.height / s); }
- (NSSize)convertSizeToBacking:(NSSize)z { CGFloat s = [self _mwScale]; return NSMakeSize(z.width * s, z.height * s); }
- (NSSize)convertSizeFromBacking:(NSSize)z { CGFloat s = [self _mwScale]; return NSMakeSize(z.width / s, z.height / s); }
- (NSPoint)convertPointToBacking:(NSPoint)p { CGFloat s = [self _mwScale]; return NSMakePoint(p.x * s, p.y * s); }
- (NSPoint)convertPointFromBacking:(NSPoint)p { CGFloat s = [self _mwScale]; return NSMakePoint(p.x / s, p.y / s); }
- (NSRect)backingAlignedRect:(NSRect)r options:(NSAlignmentOptions)o { return [self convertRectFromBacking:NSIntegralRect([self convertRectToBacking:r])]; }

/* ---------------------------------------------------------------- events */
- (NSView *)hitTest:(NSPoint)p {
    if (_hidden) return nil;
    BOOL sf = _super ? _super.isFlipped : NO;
    if (!NSMouseInRect(p, _frame, sf)) return nil;
    NSPoint local = [self _mwFromSuper:p];
    for (NSView *v in [_subs reverseObjectEnumerator]) { NSView *h = [v hitTest:local]; if (h) return h; }
    return self;
}
- (BOOL)mouse:(NSPoint)p inRect:(NSRect)r { return NSMouseInRect(p, r, self.isFlipped); }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return NO; }
- (NSMenu *)menuForEvent:(NSEvent *)e { return [self menu]; }
- (void)rightMouseDown:(NSEvent *)e { /* the view's context menu, like AppKit */
    NSMenu *m = [self menuForEvent:e];
    if (m) [NSMenu popUpContextMenu:m withEvent:e forView:self]; else [super rightMouseDown:e];
}
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    for (NSView *v in [[_subs copy] autorelease]) if ([v performKeyEquivalent:e]) return YES;
    return NO;
}
- (NSArray *)trackingAreas { return _areas ? [[_areas copy] autorelease] : @[]; }
- (void)addTrackingArea:(NSTrackingArea *)a { if (!_areas) _areas = [[NSMutableArray alloc] init]; [_areas addObject:a]; }
- (void)removeTrackingArea:(NSTrackingArea *)a { [_areas removeObjectIdenticalTo:a]; }
- (void)updateTrackingAreas { }
- (void)addCursorRect:(NSRect)r cursor:(NSCursor *)c { }
- (void)removeCursorRect:(NSRect)r cursor:(NSCursor *)c { }
- (void)discardCursorRects { }
- (void)resetCursorRects { }
- (BOOL)enterFullScreenMode:(NSScreen *)s withOptions:(NSDictionary *)o { if (!(_win.styleMask & NSWindowStyleMaskFullScreen)) [_win toggleFullScreen:nil]; return YES; }
- (void)exitFullScreenModeWithOptions:(NSDictionary *)o { if (_win.styleMask & NSWindowStyleMaskFullScreen) [_win toggleFullScreen:nil]; }
- (BOOL)isInFullScreenMode { return (_win.styleMask & NSWindowStyleMaskFullScreen) != 0; }
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)r {
    CGFloat s = [self _mwScale];
    NSBitmapImageRep *b = [[[NSBitmapImageRep alloc] _mwInitWidth:(size_t)lround(r.size.width * s) height:(size_t)lround(r.size.height * s)] autorelease];
    b.size = r.size;
    return b;
}
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)b { [self layoutSubtreeIfNeeded]; mw_cache_display(self, r, b); }
- (void)registerForDraggedTypes:(NSArray *)t { objc_setAssociatedObject(self, "mw_drag_types", t, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (void)unregisterDraggedTypes { [self registerForDraggedTypes:nil]; }
@end
