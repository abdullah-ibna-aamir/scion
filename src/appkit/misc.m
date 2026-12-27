/* misc.m — smaller AppKit classes apps link against: gesture recognizers, NSGradient, NSPopover (shown as a small
 * window), the shared color and font panels and NSFontManager, NSLayoutManager/NSTextStorage/NSTextContainer for measuring,
 * NSUserDefaultsController and NSController, a WebView that shows nothing, segmented controls from nibs, and the
 * pasteboard, workspace and binding constants. */
#import "internal.h"
#include <unistd.h>
#include "nsgradient_geometry.h"

/* Touch Bar identifiers are opaque to applications. Keep the model
 * usable without advertising a display or simulating touch input. */
#define TOUCH_ID(name) NSString *const NSTouchBarItemIdentifier##name = @"NSTouchBarItemIdentifier" @#name
TOUCH_ID(OtherItemsProxy);
TOUCH_ID(FixedSpaceSmall);
TOUCH_ID(FixedSpaceLarge);
TOUCH_ID(FlexibleSpace);
TOUCH_ID(CharacterPicker);
TOUCH_ID(CandidateList);
#undef TOUCH_ID
@interface NSTouchBar : NSObject
@property(assign) id delegate;
@property(copy) NSArray *defaultItemIdentifiers, *customizationAllowedItemIdentifiers, *customizationRequiredItemIdentifiers;
@property(copy) NSString *principalItemIdentifier, *escapeKeyReplacementItemIdentifier, *customizationIdentifier;
@property(copy) NSSet *templateItems;
@end
@implementation NSTouchBar
- (BOOL)isVisible { return NO; }
- (NSArray *)itemIdentifiers { return _defaultItemIdentifiers ?: @[]; }
- (id)itemForIdentifier:(NSString *)key {
    if (!key) return nil;
    for (id item in _templateItems) if ([[item identifier] isEqual:key]) return item;
    if ([_delegate respondsToSelector:@selector(touchBar:makeItemForIdentifier:)])
        return [_delegate touchBar:self makeItemForIdentifier:key];
    return nil;
}
- (void)dealloc {
    [_defaultItemIdentifiers release]; [_customizationAllowedItemIdentifiers release];
    [_customizationRequiredItemIdentifiers release]; [_principalItemIdentifier release];
    [_escapeKeyReplacementItemIdentifier release]; [_customizationIdentifier release];
    [_templateItems release]; [super dealloc];
}
@end

/* No platform authenticator is attached to this guest. Never present
 * authentication UI or accept credentials on an unsupported host. */
NSString *const LAErrorDomain = @"com.apple.LocalAuthentication";
@interface LAContext : NSObject
@property(copy) NSString *localizedReason, *localizedFallbackTitle, *localizedCancelTitle;
@property BOOL interactionNotAllowed;
@property NSTimeInterval touchIDAuthenticationAllowableReuseDuration;
@end
@implementation LAContext { BOOL _invalid; }
- (void)invalidate { _invalid = YES; }
- (NSInteger)biometryType { return 0; }
- (NSData *)evaluatedPolicyDomainState { return nil; }
- (BOOL)isCredentialSet:(NSInteger)type { return NO; }
- (BOOL)setCredential:(NSData *)data type:(NSInteger)type { return NO; }
- (BOOL)canEvaluatePolicy:(NSInteger)policy error:(NSError **)error {
    NSInteger code = _invalid ? -10 : policy == 1 ? -6 : -1004;
    if (error) *error = [NSError errorWithDomain:LAErrorDomain code:code userInfo:@{
        NSLocalizedDescriptionKey: _invalid ? @"Invalidated authentication context" :
        @"Local authentication is unavailable on this host."}];
    return NO;
}
- (void)evaluatePolicy:(NSInteger)policy localizedReason:(NSString *)reason reply:(void (^)(BOOL,NSError *))reply {
    NSError *error = nil;
    [self canEvaluatePolicy:policy error:&error];
    if (reply) reply(NO,error);
}
- (void)dealloc {
    [_localizedReason release]; [_localizedCancelTitle release]; [_localizedFallbackTitle release];
    [super dealloc];
}
@end

// AppKit's in-process accessibility tree. Keep parent links weak to avoid
// retaining an owning window through its children.
@interface NSAccessibilityElement : NSObject
@property(copy) NSString *accessibilityRole, *accessibilitySubrole, *accessibilityLabel, *accessibilityIdentifier;
@property(retain) id accessibilityValue;
@property NSRect accessibilityFrame, accessibilityFrameInParentSpace;
@property(copy) NSArray *accessibilityChildren;
@property(getter=isAccessibilityElement) BOOL accessibilityElement;
@property(getter=isAccessibilityEnabled) BOOL accessibilityEnabled;
@property(getter=isAccessibilityFocused) BOOL accessibilityFocused;
- (id)accessibilityParent;
- (void)setAccessibilityParent:(id)parent;
@end
@implementation NSAccessibilityElement { NSMapTable *_links; }
- (id)init {
    if ((self = [super init])) {
        _accessibilityElement = _accessibilityEnabled = YES;
        _links = [[NSMapTable strongToWeakObjectsMapTable] retain];
    }
    return self;
}
+ (instancetype)accessibilityElementWithRole:(NSString *)role frame:(NSRect)frame
                                      label:(NSString *)label parent:(id)parent {
    NSAccessibilityElement *element = [[[self alloc] init] autorelease];
    element.accessibilityRole = role;
    element.accessibilityFrame = frame;
    element.accessibilityLabel = label;
    [element setAccessibilityParent:parent];
    return element;
}
- (id)accessibilityParent { return [_links objectForKey:@"parent"]; }
- (void)setAccessibilityParent:(id)parent { [_links setObject:parent forKey:@"parent"]; }
- (void)accessibilityAddChildElement:(id)child {
    if (!child || child == self || [_accessibilityChildren containsObject:child]) return;
    self.accessibilityChildren = _accessibilityChildren ? [_accessibilityChildren arrayByAddingObject:child] : @[child];
    if ([child respondsToSelector:@selector(setAccessibilityParent:)]) [child setAccessibilityParent:self];
}
- (BOOL)accessibilityIsIgnored { return !self.isAccessibilityElement; }
- (void)dealloc {
    [_links release]; [_accessibilityChildren release]; [_accessibilityRole release];
    [_accessibilitySubrole release]; [_accessibilityLabel release]; [_accessibilityIdentifier release];
    [_accessibilityValue release]; [super dealloc];
}
@end
id NSAccessibilityUnignoredAncestor(id element) {
    for (unsigned depth=0; element && depth<128; ++depth) {
        if (![element respondsToSelector:@selector(accessibilityIsIgnored)] || ![element accessibilityIsIgnored])
            return element;
        if (![element respondsToSelector:@selector(accessibilityParent)]) return nil;
        element = [element accessibilityParent];
    }
    return nil;
}
NSString *const NSAccessibilityScrollAreaRole = @"AXScrollArea", *const NSAccessibilityEnabledAttribute = @"AXEnabled",
    *const NSAccessibilityFocusedAttribute = @"AXFocused", *const NSAccessibilityRoleAttribute = @"AXRole",
    *const NSAccessibilityPositionAttribute = @"AXPosition", *const NSAccessibilitySizeAttribute = @"AXSize",
    *const NSAccessibilityChildrenAttribute = @"AXChildren", *const NSAccessibilityParentAttribute = @"AXParent",
    *const NSAccessibilityIdentifierAttribute = @"AXIdentifier", *const NSAccessibilityHelpTagRole = @"AXHelpTag";

// Local accessibility references have no authority outside this process.
// Foreign tokens must never be treated as guest pointers or process handles.
@interface NSAccessibilityRemoteUIElement : NSObject
@end
static NSMapTable *axObjects;
static char axTokenKey;
static BOOL axRemoteUI;
@implementation NSAccessibilityRemoteUIElement { NSData *_token; int _presenter; NSMapTable *_parents; }
+ (void)setRemoteUIApp:(BOOL)value { @synchronized(self) { axRemoteUI = value; } }
+ (BOOL)isRemoteUIApp { @synchronized(self) { return axRemoteUI; } }
+ (void)registerRemoteUIProcessIdentifier:(int)pid {
    // No cross-process accessibility broker is present.
    (void)pid;
}
+ (NSData *)remoteTokenForLocalUIElement:(id)element {
    if (!element) return nil;
    @synchronized([NSAccessibilityRemoteUIElement class]) {
        NSData *token = objc_getAssociatedObject(element,&axTokenKey);
        if (token) return token;
        if (!axObjects) axObjects = [[NSMapTable strongToWeakObjectsMapTable] retain];
        token = [[[NSUUID UUID] UUIDString] dataUsingEncoding:NSUTF8StringEncoding];
        if (!token) return nil;
        [axObjects setObject:element forKey:token];
        objc_setAssociatedObject(element,&axTokenKey,token,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return token;
    }
}
- (id)initWithRemoteToken:(NSData *)token {
    if (!(self = [super init])) return nil;
    @synchronized([NSAccessibilityRemoteUIElement class]) {
        if (![token isKindOfClass:[NSData class]] || token.length != 36 || ![axObjects objectForKey:token]) {
            [self release];
            return nil;
        }
        _token = [token copy];
        _parents = [[NSMapTable strongToWeakObjectsMapTable] retain];
    }
    return self;
}
- (int)processIdentifier { return getpid(); }
- (void)setWindowUIElement:(id)item { [_parents setObject:item forKey:@"window"]; }
- (id)windowUIElement { return [_parents objectForKey:@"window"]; }
- (void)setTopLevelUIElement:(id)item { [_parents setObject:item forKey:@"top"]; }
- (id)topLevelUIElement { return [_parents objectForKey:@"top"]; }
- (id)accessibilityWindow { return self.windowUIElement; }
- (id)accessibilityTopLevelUIElement { return self.topLevelUIElement ?: self.windowUIElement; }
- (void)accessibilitySetPresenterProcessIdentifier:(int)pid { _presenter = pid; }
- (id)forwardingTargetForSelector:(SEL)selector {
    @synchronized([NSAccessibilityRemoteUIElement class]) {
        id target = [axObjects objectForKey:_token];
        return [target respondsToSelector:selector] ? target : nil;
    }
}
- (void)dealloc { [_parents release]; [_token release]; [super dealloc]; }
@end

/* Browser-side registration only. No AuthenticationServices requests
 * originate on this host. No tokens, login or external URL activation. */
@interface ASWebAuthenticationSessionWebBrowserSessionManager : NSObject
@property(nonatomic, assign) id sessionHandler;
@end
@implementation ASWebAuthenticationSessionWebBrowserSessionManager
+ (instancetype)sharedManager {
    static id manager;
    @synchronized (self) {
        if (!manager) manager = [self new];
        return manager;
    }
}
- (BOOL)wasLaunchedByAuthenticationServices { return NO; }
@end

#include <string.h>
#include <unistd.h>
@interface NSView (MWNibDecode) - (void)_mwDecodeNib:(NSCoder *)c; @end
extern void (*mw_defaults_change_hook)(NSString *key, BOOL did);

/* ======================================================================= constants and functions */
NSPasteboardName const NSPasteboardNameGeneral = @"Apple CFPasteboard general", NSPasteboardNameFont = @"Apple CFPasteboard font",
    NSPasteboardNameRuler = @"Apple CFPasteboard ruler", NSPasteboardNameFind = @"Apple CFPasteboard find", NSPasteboardNameDrag = @"Apple CFPasteboard drag";
NSString *const NSDragPboard = @"Apple CFPasteboard drag";   /* its name before macOS 10.13 */
NSString *const NSPasteboardURLReadingFileURLsOnlyKey = @"NSPasteboardURLReadingFileURLsOnlyKey",
    *const NSPasteboardURLReadingContentsConformToTypesKey = @"NSPasteboardURLReadingContentsConformToTypesKey";
NSImageName const NSImageNameStopProgressTemplate = @"NSStopProgressTemplate", NSImageNameStopProgressFreestandingTemplate = @"NSStopProgressFreestandingTemplate",
    NSImageNameRefreshTemplate = @"NSRefreshTemplate", NSImageNameAddTemplate = @"NSAddTemplate", NSImageNameRemoveTemplate = @"NSRemoveTemplate",
    NSImageNameActionTemplate = @"NSActionTemplate", NSImageNameFolder = @"NSFolder", NSImageNameMultipleDocuments = @"NSMultipleDocuments",
    NSImageNameGoLeftTemplate = @"NSGoLeftTemplate", NSImageNameGoRightTemplate = @"NSGoRightTemplate", NSImageNameMenuOnStateTemplate = @"NSMenuOnStateTemplate",
    NSImageNameLockLockedTemplate = @"NSLockLockedTemplate", NSImageNameLockUnlockedTemplate = @"NSLockUnlockedTemplate";
NSString *const NSWorkspaceRecycleOperation = @"recycle", *const NSWorkspaceMoveOperation = @"move", *const NSWorkspaceCopyOperation = @"copy";
NSNotificationName const NSWorkspaceWillPowerOffNotification = @"NSWorkspaceWillPowerOffNotification",
    NSWorkspaceDidMountNotification = @"NSWorkspaceDidMountNotification", NSWorkspaceDidUnmountNotification = @"NSWorkspaceDidUnmountNotification",
    NSWorkspaceWillUnmountNotification = @"NSWorkspaceWillUnmountNotification";
NSNotificationName const NSColorPanelColorDidChangeNotification = @"NSColorPanelColorDidChangeNotification";
NSString *const NSObservedObjectKey = @"NSObservedObject", *const NSObservedKeyPathKey = @"NSObservedKeyPath", *const NSOptionsKey = @"NSOptions";
NSString *const NSValueTransformerBindingOption = @"NSValueTransformer", *const NSValueTransformerNameBindingOption = @"NSValueTransformerName",
    *const NSContinuouslyUpdatesValueBindingOption = @"NSContinuouslyUpdatesValue", *const NSNullPlaceholderBindingOption = @"NSNullPlaceholder",
    *const NSValueBinding = @"value", *const NSEnabledBinding = @"enabled", *const NSHiddenBinding = @"hidden", *const NSTitleBinding = @"title";
/* ponytail: no puff of smoke; the delegate hears that it ended */
void NSShowAnimationEffect(NSUInteger effect, NSPoint center, NSSize size, id delegate, SEL didEnd, void *context) {
    if (delegate && didEnd) ((void (*)(id, SEL, void *))objc_msgSend)(delegate, didEnd, context);
}
void NSRectFillListWithColorsUsingOperation(const NSRect *r,NSColor *const *c,NSInteger n,NSCompositingOperation op) {
    if(!r||!c||n<=0)return;
    for(NSInteger i=0;i<n;i++)if(c[i]){[c[i] setFill];NSRectFillUsingOperation(r[i],op);}
}
void NSRectFillListWithColors(const NSRect *r,NSColor *const *c,NSInteger n) {
    NSRectFillListWithColorsUsingOperation(r,c,n,NSCompositingOperationCopy);
}
void NSRectFillListWithGrays(const NSRect *r,const CGFloat *g,NSInteger n) {
    if(!r||!g||n<=0)return;
    for(NSInteger i=0;i<n;i++){[[NSColor colorWithWhite:g[i] alpha:1] setFill];NSRectFill(r[i]);}
}
void NSSetFocusRingStyle(NSFocusRingPlacement p) { }

/* ======================================================================= gesture recognizers (state only: views get the mouse events) */
@implementation NSGestureRecognizer
- (instancetype)initWithTarget:(id)t action:(SEL)a { if ((self = [super init])) { _target = t; _action = a; _enabled = YES; } return self; }
- (instancetype)init { return [self initWithTarget:nil action:NULL]; }
- (instancetype)initWithCoder:(NSCoder *)c {
    self = [self initWithTarget:[c decodeObjectForKey:@"NSGestureRecognizer.target"] action:NSSelectorFromString([c decodeObjectForKey:@"NSGestureRecognizer.action"])];
    if ([c containsValueForKey:@"NSGestureRecognizer.enabled"]) _enabled = [c decodeBoolForKey:@"NSGestureRecognizer.enabled"];
    return self;
}
- (NSPoint)locationInView:(NSView *)v { return [v convertPoint:[NSApp currentEvent].locationInWindow fromView:nil]; }
- (void)reset {}
@end
@implementation NSClickGestureRecognizer
- (instancetype)initWithTarget:(id)t action:(SEL)a { if ((self = [super initWithTarget:t action:a])) { _numberOfClicksRequired = 1; _buttonMask = 1; } return self; }
@end
@implementation NSPanGestureRecognizer
- (NSPoint)translationInView:(NSView *)v { return NSZeroPoint; }
- (void)setTranslation:(NSPoint)p inView:(NSView *)v {}
- (NSPoint)velocityInView:(NSView *)v { return NSZeroPoint; }
@end
@implementation NSMagnificationGestureRecognizer @end
@implementation NSPressGestureRecognizer @end
@implementation NSRotationGestureRecognizer @end
@implementation NSView (MWGestures)
- (NSArray *)gestureRecognizers { return objc_getAssociatedObject(self, "mw_gestures") ?: @[]; }
- (void)setGestureRecognizers:(NSArray *)g { objc_setAssociatedObject(self, "mw_gestures", g, OBJC_ASSOCIATION_COPY); for (NSGestureRecognizer *r in g) r.view = self; }
- (void)addGestureRecognizer:(NSGestureRecognizer *)g { self.gestureRecognizers = [self.gestureRecognizers arrayByAddingObject:g]; }
- (void)removeGestureRecognizer:(NSGestureRecognizer *)g { NSMutableArray *a = [[self.gestureRecognizers mutableCopy] autorelease]; [a removeObjectIdenticalTo:g]; self.gestureRecognizers = a; }
@end

/* ======================================================================= NSGradient */
@implementation NSGradient { MWGradientStop *_stops; NSUInteger _count; CGGradientRef _gradient; NSColorSpace *_space; }
- (instancetype)initWithStartingColor:(NSColor *)a endingColor:(NSColor *)b {
    if (!a || !b) { [self release]; return nil; }
    return [self initWithColors:@[a,b] atLocations:NULL colorSpace:nil];
}
- (instancetype)initWithColors:(NSArray *)c {
    return [self initWithColors:c atLocations:NULL colorSpace:nil];
}
- (instancetype)initWithColors:(NSArray *)c atLocations:(const CGFloat *)l colorSpace:(NSColorSpace *)s {
    if (!(self=[super init])) return nil;
    NSUInteger n=[c count];
    if(n<2 || n>SIZE_MAX/sizeof(MWGradientStop)) { [self release]; return nil; }
    _space=[(s ?: [NSColorSpace sRGBColorSpace]) retain];
    CGColorSpaceRef cs=_space.CGColorSpace; size_t nc=CGColorSpaceGetNumberOfComponents(cs);
    if(nc!=1 && nc!=3) { [self release]; return nil; }
    _stops=malloc(n*sizeof *_stops);
    CGFloat *v=malloc(n*(nc+1)*sizeof *v);
    if(!_stops || !v) { free(v); [self release]; return nil; }
    for(NSUInteger i=0;i<n;i++) {
        if(![c[i] isKindOfClass:[NSColor class]]) { free(v); [self release]; return nil; }
        NSColor *k=[c[i] colorUsingColorSpace:_space];
        if(!k) { free(v); [self release]; return nil; }
        if(nc==1) v[i*2]=k.whiteComponent;
        else { v[i*4]=k.redComponent; v[i*4+1]=k.greenComponent; v[i*4+2]=k.blueComponent; }
        v[i*(nc+1)+nc]=k.alphaComponent;
    }
    if(mw_gradient_stops(_stops,v,l,n,nc)) _gradient=CGGradientCreateWithColorComponents(cs,v,l,n);
    free(v);
    if(!_gradient) { [self release]; return nil; }
    _count=n; return self;
}
- (instancetype)initWithColorsAndLocations:(NSColor *)first, ... {
    NSMutableArray *c=[NSMutableArray array]; NSMutableData *locations=[NSMutableData data];
    va_list ap; va_start(ap,first);
    for(NSColor *k=first;k;k=va_arg(ap,NSColor *)) {
        CGFloat t=va_arg(ap,double); [c addObject:k]; [locations appendBytes:&t length:sizeof t];
    }
    va_end(ap); return [self initWithColors:c atLocations:[locations bytes] colorSpace:nil];
}
- (void)dealloc { free(_stops); CGGradientRelease(_gradient); [_space release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (NSInteger)numberOfColorStops { return (NSInteger)_count; }
- (NSColorSpace *)colorSpace { return _space; }
- (NSColor *)mw_colorWithComponents:(const double *)k {
    if(CGColorSpaceGetNumberOfComponents(_space.CGColorSpace)==1)return [NSColor colorWithWhite:k[0] alpha:k[3]];
    return [NSColor colorWithSRGBRed:k[0] green:k[1] blue:k[2] alpha:k[3]];
}
- (void)getColor:(NSColor **)c location:(CGFloat *)l atIndex:(NSInteger)i {
    if(i<0 || (NSUInteger)i>=_count) { [NSException raise:NSRangeException format:@"NSGradient color stop outside range"]; return; }
    if(c)*c=[self mw_colorWithComponents:_stops[i].rgba];
    if(l)*l=_stops[i].t;
}
- (NSColor *)interpolatedColorAtLocation:(CGFloat)t {
    double rgba[4]={0}; if(_count)mw_gradient_components(_stops,_count,t,rgba);
    return [self mw_colorWithComponents:rgba];
}
- (void)drawFromPoint:(NSPoint)a toPoint:(NSPoint)b options:(NSGradientDrawingOptions)o {
    CGContextDrawLinearGradient(mw_cg(),_gradient,a,b,(CGGradientDrawingOptions)o);
}
- (void)drawFromCenter:(NSPoint)a radius:(CGFloat)ra toCenter:(NSPoint)b radius:(CGFloat)rb options:(NSGradientDrawingOptions)o {
    CGContextDrawRadialGradient(mw_cg(),_gradient,a,ra,b,rb,(CGGradientDrawingOptions)o);
}
/* Clip exactly once. A second fractional bounds clip would multiply
 * an already antialiased path edge. */
- (void)mw_drawInRect:(NSRect)r path:(NSBezierPath *)path angle:(CGFloat)angle {
    CGContextRef c=mw_cg(); MWGradientPoint a,b;
    if(!c||!mw_nsgradient_axial(r.origin.x,r.origin.y,r.size.width,r.size.height,angle,&a,&b))return;
    CGContextSaveGState(c); if(path)[path addClip];else CGContextClipToRect(c,r);
    [self drawFromPoint:NSMakePoint(a.x,a.y) toPoint:NSMakePoint(b.x,b.y) options:NSGradientDrawsBeforeStartingLocation|NSGradientDrawsAfterEndingLocation];
    CGContextRestoreGState(c);
}
- (void)drawInRect:(NSRect)r angle:(CGFloat)angle { [self mw_drawInRect:r path:nil angle:angle]; }
- (void)drawInBezierPath:(NSBezierPath *)p angle:(CGFloat)a { if(p)[self mw_drawInRect:[p bounds] path:p angle:a]; }
- (void)mw_drawInRect:(NSRect)r path:(NSBezierPath *)path relativeCenterPosition:(NSPoint)p {
    CGContextRef c=mw_cg(); MWGradientPoint center; double radius;
    if(!c||!mw_nsgradient_radial(r.origin.x,r.origin.y,r.size.width,r.size.height,p.x,p.y,&center,&radius))return;
    NSPoint o=NSMakePoint(center.x,center.y);
    CGContextSaveGState(c); if(path)[path addClip];else CGContextClipToRect(c,r);
    [self drawFromCenter:o radius:0 toCenter:o radius:radius options:NSGradientDrawsAfterEndingLocation];
    CGContextRestoreGState(c);
}
- (void)drawInRect:(NSRect)r relativeCenterPosition:(NSPoint)p { [self mw_drawInRect:r path:nil relativeCenterPosition:p]; }
- (void)drawInBezierPath:(NSBezierPath *)p relativeCenterPosition:(NSPoint)c {
    if(p)[self mw_drawInRect:[p bounds] path:p relativeCenterPosition:c];
}
@end

/* ======================================================================= NSPopover: its content in a small borderless window */
NSNotificationName const NSPopoverWillShowNotification = @"NSPopoverWillShowNotification", NSPopoverDidShowNotification = @"NSPopoverDidShowNotification",
    NSPopoverWillCloseNotification = @"NSPopoverWillCloseNotification", NSPopoverDidCloseNotification = @"NSPopoverDidCloseNotification";
@implementation NSPopover { NSWindow *_win; }
- (void)dealloc { if (_contentViewController) objc_setAssociatedObject(_contentViewController, "mw_popover", nil, OBJC_ASSOCIATION_ASSIGN); [_contentViewController release]; [_win close]; [_win release]; [super dealloc]; }
- (BOOL)isShown { return _win.isVisible; }
/* each dimension: the one set on the popover, else the controller's preferred size, else the view's fitting size */
- (NSSize)contentSize {
    NSViewController *c = _contentViewController;
    NSSize p = c.preferredContentSize, f = (p.width > 0 && p.height > 0) ? p : c.view.fittingSize, v = c.view.frame.size;
    return NSMakeSize(_contentSize.width > 0 ? _contentSize.width : p.width > 0 ? p.width : f.width > 0 ? f.width : v.width,
                      _contentSize.height > 0 ? _contentSize.height : p.height > 0 ? p.height : f.height > 0 ? f.height : v.height);
}
- (void)_mwContentSizeChanged {
    if (!_win.isVisible) return;
    NSSize sz = [self contentSize]; NSRect c = [_win contentRectForFrameRect:_win.frame];
    c.origin.y += c.size.height - sz.height; c.size = sz;   /* the top edge stays under the status item */
    [_win setFrame:[_win frameRectForContentRect:c] display:YES];
}
- (void)showRelativeToRect:(NSRect)r ofView:(NSView *)v preferredEdge:(NSRectEdge)e {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc postNotificationName:NSPopoverWillShowNotification object:self];
    if (_contentViewController) objc_setAssociatedObject(_contentViewController, "mw_popover", self, OBJC_ASSOCIATION_ASSIGN);
    NSSize sz = [self contentSize];
    NSRect inWin = [v convertRect:r toView:nil], onScreen = [v.window convertRectToScreen:inWin];
    NSRect f = NSMakeRect(NSMidX(onScreen) - sz.width / 2, NSMinY(onScreen) - sz.height - 4, sz.width, sz.height);
    if (!_win) { _win = [[NSPanel alloc] initWithContentRect:f styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO]; _win.releasedWhenClosed = NO; }
    _win.contentViewController = _contentViewController;   /* (this sizes the window to the view: the frame comes after) */
    [_win setFrame:[_win frameRectForContentRect:f] display:NO];
    [_win makeKeyAndOrderFront:nil];
    if ([(id)_delegate respondsToSelector:@selector(popoverDidShow:)]) [_delegate popoverDidShow:[NSNotification notificationWithName:NSPopoverDidShowNotification object:self]];
    [nc postNotificationName:NSPopoverDidShowNotification object:self];
}
- (void)close { if (!_win.isVisible) return; [[NSNotificationCenter defaultCenter] postNotificationName:NSPopoverWillCloseNotification object:self]; [_win orderOut:nil]; [[NSNotificationCenter defaultCenter] postNotificationName:NSPopoverDidCloseNotification object:self]; }
- (void)performClose:(id)s { [self close]; }
@end

/* ======================================================================= color and font panels, font manager */
/* ponytail: red, green and blue (and opacity) sliders only; no wheel, lists or picking from the screen */
@interface MWSwatch : NSView @end
@implementation MWSwatch
- (void)drawRect:(NSRect)r { [[NSColorPanel sharedColorPanel].color set]; NSRectFill(self.bounds); }
@end
@implementation NSColorPanel { NSColor *_color; NSSlider *_part[4]; NSTextField *_value[4], *_name[4]; NSView *_swatch; id _colorTarget; SEL _colorAction; }
static NSColorPanel *color_panel;
+ (NSColorPanel *)sharedColorPanel {
    if (color_panel) return color_panel;
    NSColorPanel *p = color_panel = [[self alloc] initWithContentRect:NSMakeRect(200, 200, 300, 190) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:YES];
    p.title = @"Colors"; p.releasedWhenClosed = NO; p->_continuous = YES;
    p->_swatch = [[[MWSwatch alloc] initWithFrame:NSMakeRect(16, 140, 268, 34)] autorelease]; [p.contentView addSubview:p->_swatch];
    for (int i = 0; i < 4; i++) {
        CGFloat y = 108 - 30 * i;
        NSTextField *l = p->_name[i] = [NSTextField labelWithString:@[@"Red", @"Green", @"Blue", @"Opacity"][i]], *v = p->_value[i] = [NSTextField labelWithString:@"0"];
        l.frame = NSMakeRect(16, y, 60, 18); v.frame = NSMakeRect(246, y, 40, 18);
        NSSlider *s = p->_part[i] = [NSSlider sliderWithValue:0 minValue:0 maxValue:1 target:p action:@selector(_mwSlid:)]; s.frame = NSMakeRect(80, y, 160, 21);
        [p.contentView addSubview:l]; [p.contentView addSubview:s]; [p.contentView addSubview:v];
    }
    p.showsAlpha = NO; [p _mwShow];
    return p;
}
+ (BOOL)sharedColorPanelExists { return color_panel != nil; }
+ (void)setPickerMask:(NSColorPanelOptions)m {} + (void)setPickerMode:(NSColorPanelMode)m {}
- (void)dealloc { [_color release]; [super dealloc]; }
- (NSColor *)color { return _color ?: [NSColor whiteColor]; }
- (void)_mwShow {
    NSColor *rgb = [self.color colorUsingColorSpaceName:NSDeviceRGBColorSpace] ?: self.color; CGFloat c[4] = { 0, 0, 0, 1 }; [rgb getRed:&c[0] green:&c[1] blue:&c[2] alpha:&c[3]];
    for (int i = 0; i < 4; i++) { _part[i].doubleValue = c[i]; _value[i].stringValue = i == 3 ? [NSString stringWithFormat:@"%d%%", (int)lround(c[i] * 100)] : [NSString stringWithFormat:@"%d", (int)lround(c[i] * 255)]; }
    _swatch.needsDisplay = YES;
}
- (void)setColor:(NSColor *)c {
    c = [c retain]; [_color release]; _color = c; [self _mwShow];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSColorPanelColorDidChangeNotification object:self];
}
- (void)_mwSlid:(id)s {
    self.color = [NSColor colorWithDeviceRed:_part[0].doubleValue green:_part[1].doubleValue blue:_part[2].doubleValue alpha:_showsAlpha ? _part[3].doubleValue : 1];
    if (_colorAction) [NSApp sendAction:_colorAction to:_colorTarget from:self]; else [NSApp sendAction:@selector(changeColor:) to:nil from:self];
}
- (void)setTarget:(id)t { _colorTarget = t; } - (void)setAction:(SEL)a { _colorAction = a; }
- (void)setContinuous:(BOOL)c { _continuous = c; for (int i = 0; i < 4; i++) _part[i].continuous = c; }
- (void)setShowsAlpha:(BOOL)a { _showsAlpha = a; _part[3].hidden = _value[3].hidden = _name[3].hidden = !a; }
- (void)attachColorList:(id)l {}
@end
@implementation NSFontPanel
+ (NSFontPanel *)sharedFontPanel { static NSFontPanel *p; if (!p) { p = [[self alloc] initWithContentRect:NSMakeRect(0, 0, 300, 120) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:YES]; p.title = @"Fonts"; p.releasedWhenClosed = NO; } return p; }
+ (BOOL)sharedFontPanelExists { return NO; }
- (void)setPanelFont:(NSFont *)f isMultiple:(BOOL)m {}
- (NSFont *)panelConvertFont:(NSFont *)f { return f; }
@end
#include "font_manager_model.h"
static NSFontTraitMask mw_font_traits(NSFont *f){
    if(!f)return 0;
    CTFontSymbolicTraits t=CTFontGetSymbolicTraits((CTFontRef)f);NSFontTraitMask out=0;
    if(t&kCTFontTraitBold)out|=NSBoldFontMask;if(t&kCTFontTraitItalic)out|=NSItalicFontMask;
    if(t&kCTFontTraitMonoSpace)out|=NSFixedPitchFontMask;
    if(t&kCTFontTraitCondensed)out|=NSCondensedFontMask;if(t&kCTFontTraitExpanded)out|=NSExpandedFontMask;
    return out;
}
static CTFontSymbolicTraits mw_font_ct_mask(NSFontTraitMask mask){
    CTFontSymbolicTraits t=0;
    if(mask&(NSBoldFontMask|NSUnboldFontMask))t|=kCTFontTraitBold;
    if(mask&(NSItalicFontMask|NSUnitalicFontMask))t|=kCTFontTraitItalic;
    if(mask&NSFixedPitchFontMask)t|=kCTFontTraitMonoSpace;
    if(mask&NSCondensedFontMask)t|=kCTFontTraitCondensed;
    if(mask&NSExpandedFontMask)t|=kCTFontTraitExpanded;
    return t;
}
@implementation NSFontManager { NSFont *_selected; }
+ (NSFontManager *)sharedFontManager { static NSFontManager *m; if (!m) m = [[self alloc] init]; return m; }
+ (void)setFontManagerFactory:(Class)c {} + (void)setFontPanelFactory:(Class)c {}
- (NSArray *)availableFonts { return @[@"Helvetica", @"Helvetica-Bold", @"Menlo-Regular", @"Menlo-Bold", @"Courier", @"Times-Roman", @"Monaco"]; }
- (NSArray *)availableFontFamilies { return @[@"Helvetica", @"Menlo", @"Courier", @"Times", @"Monaco"]; }
- (NSArray *)availableMembersOfFontFamily:(NSString *)f {
    if (![f length]) return @[];
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    if (!collection) return @[];
    CFArrayRef matches = CTFontCollectionCreateMatchingFontDescriptorsForFamily(collection, (CFStringRef)f, NULL);
    CFRelease(collection);
    if (!matches) return @[];
    NSMutableArray *members = [NSMutableArray array], *seen = [NSMutableArray array];
    /* CoreText enumerates existing advertised and registered guest face names
     * via availableFonts, not this method. Never invent members of a family. */
    for (id descriptor in (NSArray *)matches) {
        NSString *name = [(NSString *)CTFontDescriptorCopyAttribute((CTFontDescriptorRef)descriptor, kCTFontNameAttribute) autorelease];
        NSString *style = [(NSString *)CTFontDescriptorCopyAttribute((CTFontDescriptorRef)descriptor, kCTFontStyleNameAttribute) autorelease];
        if (![name isKindOfClass:[NSString class]] || !name.length || ![style isKindOfClass:[NSString class]] || !style.length || [seen containsObject:name]) continue;
        CTFontRef font = CTFontCreateWithName((CFStringRef)name, 12, NULL);
        if (!font) continue;
        CFStringRef actual = CTFontCopyPostScriptName(font);
        BOOL same = actual && [(NSString *)actual isEqualToString:name];
        if (actual) CFRelease(actual);
        if (!same) { CFRelease(font); continue; }
        /* Existing logical guest trait metadata, not a physical font survey.
         * AppKit integer weight is approximate (5 regular, 9+ bold). */
        CTFontSymbolicTraits t = CTFontGetSymbolicTraits(font);
        NSFontTraitMask mask = 0;
        if (t & kCTFontTraitItalic) mask |= NSItalicFontMask;
        if (t & kCTFontTraitBold) mask |= NSBoldFontMask;
        if (t & kCTFontTraitExpanded) mask |= NSExpandedFontMask;
        if (t & kCTFontTraitCondensed) mask |= NSCondensedFontMask;
        if (t & kCTFontTraitMonoSpace) mask |= NSFixedPitchFontMask;
        NSInteger weight = [self weightOfFont:(NSFont *)font];
        if ((mask & NSBoldFontMask) && weight < 9) weight = 9;
        CFRelease(font);
        [seen addObject:name];
        NSArray *entry = @[name, style, @(weight), @(mask)];
        NSInteger width = (mask & NSCondensedFontMask) ? -1 : (mask & NSExpandedFontMask) ? 1 : 0;
        BOOL italic = (mask & NSItalicFontMask) != 0;
        NSUInteger index = 0;
        for (NSArray *previous in members) {
            NSInteger pw = [previous[2] integerValue];
            NSFontTraitMask pm = [previous[3] unsignedIntegerValue];
            NSInteger pwidth = (pm & NSCondensedFontMask) ? -1 : (pm & NSExpandedFontMask) ? 1 : 0;
            BOOL pitalic = (pm & NSItalicFontMask) != 0;
            BOOL before = width != pwidth ? width < pwidth : weight != pw ? weight < pw : italic != pitalic ? !italic : [name compare:previous[0]] == NSOrderedAscending;
            if (before) break;
            index++;
        }
        [members insertObject:entry atIndex:index];
    }
    CFRelease(matches);
    return [NSArray arrayWithArray:members];
}
- (NSArray *)availableFontNamesWithTraits:(NSFontTraitMask)t {
    NSArray *names=(NSArray *)CTFontManagerCopyAvailablePostScriptNames();
    NSMutableArray *out=[NSMutableArray array];
    for(NSString *name in names){
        NSFont *f=[NSFont fontWithName:name size:12];
        if(f&&[f.fontName isEqual:name]&&mw_font_manager_match((uint32_t)mw_font_traits(f),(uint32_t)t))[out addObject:name];
    }
    [names release];return [[out copy] autorelease];
}
- (NSFont *)convertFont:(NSFont *)f { return f; }
- (NSFont *)convertFont:(NSFont *)f toSize:(CGFloat)s {
    if(!f||!isfinite(s)||s<=0)return f;
    return [(NSFont *)CTFontCreateCopyWithAttributes((CTFontRef)f,s,NULL,NULL) autorelease]?:f;
}
- (NSFont *)convertFont:(NSFont *)f toHaveTrait:(NSFontTraitMask)t {
    if(!f||!t||mw_font_manager_match((uint32_t)mw_font_traits(f),(uint32_t)t))return f;
    NSFontTraitMask supported=NSBoldFontMask|NSItalicFontMask|NSUnboldFontMask|NSUnitalicFontMask|NSFixedPitchFontMask|NSCondensedFontMask|NSExpandedFontMask;
    if((t&~supported)||((t&NSBoldFontMask)&&(t&NSUnboldFontMask))||((t&NSItalicFontMask)&&(t&NSUnitalicFontMask)))return f;
    CTFontSymbolicTraits mask=mw_font_ct_mask(t),value=mw_font_ct_mask(t&~(NSUnboldFontMask|NSUnitalicFontMask));
    return [(NSFont *)CTFontCreateCopyWithSymbolicTraits((CTFontRef)f,0,NULL,value,mask) autorelease]?:f;
}
- (NSFont *)convertFont:(NSFont *)f toNotHaveTrait:(NSFontTraitMask)t {
    if(!f||!t||!(mw_font_traits(f)&t))return f;
    CTFontSymbolicTraits mask=mw_font_ct_mask(t);
    return [(NSFont *)CTFontCreateCopyWithSymbolicTraits((CTFontRef)f,0,NULL,0,mask) autorelease]?:f;
}
- (NSFont *)convertFont:(NSFont *)f toFamily:(NSString *)fam {
    if(!f||!fam.length)return f;
    NSFont *matched=[(NSFont *)CTFontCreateCopyWithFamily((CTFontRef)f,0,NULL,(CFStringRef)fam) autorelease];
    if(matched)return matched;
    NSFontTraitMask traits=mw_font_traits(f);
    NSFontTraitMask style=(traits&NSBoldFontMask?NSBoldFontMask:NSUnboldFontMask)|(traits&NSItalicFontMask?NSItalicFontMask:NSUnitalicFontMask);
    return [self fontWithFamily:fam traits:style weight:[self weightOfFont:f] size:f.pointSize]?:f;
}
- (NSFontTraitMask)traitsOfFont:(NSFont *)f { return mw_font_traits(f); }
- (NSInteger)weightOfFont:(NSFont *)f { return mw_font_manager_weight(f.weight,(mw_font_traits(f)&NSBoldFontMask)!=0); }
- (NSFont *)fontWithFamily:(NSString *)fam traits:(NSFontTraitMask)t weight:(NSInteger)w size:(CGFloat)s {
    if(!fam.length||!isfinite(s)||s<=0)return nil;
    NSArray *members=[self availableMembersOfFontFamily:fam];NSString *name=nil;int best=100;
    for(NSArray *face in members){
        if(!mw_font_manager_match([face[3] unsignedIntValue],(uint32_t)t))continue;
        int distance=mw_font_manager_weight_distance([face[2] intValue],(int)(w<0?0:w>15?15:w));
        if(distance<best){best=distance;name=face[0];}
    }
    return name?[NSFont fontWithName:name size:s]:nil;
}
- (NSFont *)selectedFont { return _selected; }
- (void)setSelectedFont:(NSFont *)f isMultiple:(BOOL)m { [f retain]; [_selected release]; _selected = f; }
- (void)orderFrontFontPanel:(id)s { [[NSFontPanel sharedFontPanel] makeKeyAndOrderFront:s]; }
- (void)addFontTrait:(id)s {} - (void)removeFontTrait:(id)s {} - (void)modifyFont:(id)s {} - (void)modifyFontViaPanel:(id)s {}
- (id)target { return nil; } - (void)setTarget:(id)t {} - (SEL)action { return @selector(changeFont:); } - (void)setAction:(SEL)a {}
- (id)delegate { return nil; } - (void)setDelegate:(id)d {}
- (BOOL)isEnabled { return YES; } - (void)setEnabled:(BOOL)e {}
- (NSMenu *)fontMenu:(BOOL)create { return nil; }
@end

/* ======================================================================= text system objects (measuring only) */
NSNotificationName const NSTextStorageWillProcessEditingNotification = @"NSTextStorageWillProcessEditingNotification",
    NSTextStorageDidProcessEditingNotification = @"NSTextStorageDidProcessEditingNotification";
@interface NSTextView (MWLayout) - (void)_mwLayout; @end
/* an edit (outside beginEditing/endEditing) is announced, and the text views showing the storage lay it out again */
#include "textkit_model.h"
@implementation NSTextStorage { int _editing; BOOL _edited; MWTKEdit _editState; NSMutableArray *_layoutManagers; }
- (NSTextStorageEditActions)editedMask {return (NSTextStorageEditActions)_editState.mask;}
- (NSRange)editedRange {return _editState.mask?NSMakeRange(_editState.start,_editState.end-_editState.start):NSMakeRange(NSNotFound,0);}
- (NSInteger)changeInLength {return _editState.delta;}
- (void)_mwEdited {
    if (_editing) { _edited = YES; return; }
    _edited = NO;
    @try {
        [[NSNotificationCenter defaultCenter] postNotificationName:NSTextStorageWillProcessEditingNotification object:self];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSTextStorageDidProcessEditingNotification object:self];
        for (NSLayoutManager *m in _layoutManagers) {
            if(_editState.mask&NSTextStorageEditedCharacters)
                [m _mwTemporaryStorageEdited:self.editedRange change:self.changeInLength];
            for (NSTextContainer *c in m.textContainers) [c.textView _mwLayout];
        }
    } @finally { _editState=(MWTKEdit){0}; }
}
- (void)edited:(NSTextStorageEditActions)mask range:(NSRange)r changeInLength:(NSInteger)delta {
    mask &= NSTextStorageEditedAttributes|NSTextStorageEditedCharacters;
    if(!mask)return;
    if(!(mask&NSTextStorageEditedCharacters))delta=0;
    if(r.length>PTRDIFF_MAX || (delta<0 && delta<-(NSInteger)r.length) ||
        (delta>0 && delta>PTRDIFF_MAX-(NSInteger)r.length) ||
        !mw_tk_record_edit(&_editState,(unsigned)mask,(MWTKRange){r.location,r.length},
            (NSUInteger)((NSInteger)r.length+delta),self.length)) {
        [NSException raise:NSRangeException format:@"Invalid text storage edit range or length"];return;
    }
    [self _mwEdited];
}
- (void)beginEditing { _editing++; }
- (void)endEditing { if (_editing > 0 && !--_editing && _edited) [self _mwEdited]; }
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    NSUInteger count=[s length];[super replaceCharactersInRange:r withString:s];
    if(r.length||count)[self edited:NSTextStorageEditedCharacters range:r changeInLength:(NSInteger)count-(NSInteger)r.length];
}
- (void)replaceCharactersInRange:(NSRange)r withAttributedString:(NSAttributedString *)s {
    NSUInteger count=[s length];[super replaceCharactersInRange:r withAttributedString:s];
    if(r.length||count)[self edited:NSTextStorageEditedCharacters|NSTextStorageEditedAttributes range:r changeInLength:(NSInteger)count-(NSInteger)r.length];
}
- (void)setAttributes:(NSDictionary *)a range:(NSRange)r {
    [super setAttributes:a range:r];if(r.length)[self edited:NSTextStorageEditedAttributes range:r changeInLength:0];
}
- (void)addAttributes:(NSDictionary *)a range:(NSRange)r {
    [super addAttributes:a range:r];if(r.length)[self edited:NSTextStorageEditedAttributes range:r changeInLength:0];
}
- (void)removeAttribute:(NSString *)n range:(NSRange)r {
    [super removeAttribute:n range:r];if(r.length)[self edited:NSTextStorageEditedAttributes range:r changeInLength:0];
}
- (NSArray *)layoutManagers {return _layoutManagers?[[_layoutManagers copy] autorelease]:@[];}
- (void)addLayoutManager:(NSLayoutManager *)m {
    if(!m)return;
    if(_layoutManagers&&[_layoutManagers indexOfObjectIdenticalTo:m]!=NSNotFound)return;
    if(m.textStorage&&m.textStorage!=self){[NSException raise:NSInvalidArgumentException format:@"Layout manager belongs to another text storage"];return;}
    [m retain];
    if(!_layoutManagers)_layoutManagers=[[NSMutableArray alloc]init];
    [(NSMutableArray *)_layoutManagers addObject:m];m.textStorage=self;
    [m release];
}
- (void)removeLayoutManager:(NSLayoutManager *)m {
    if(!_layoutManagers||[_layoutManagers indexOfObjectIdenticalTo:m]==NSNotFound)return;
    if(m.textStorage==self)m.textStorage=nil;
    [(NSMutableArray *)_layoutManagers removeObjectIdenticalTo:m];
}
- (void)dealloc {
    for(NSLayoutManager *m in _layoutManagers)if(m.textStorage==self)m.textStorage=nil;
    [_layoutManagers release];[super dealloc];
}
@end
@implementation NSTextContainer
@synthesize widthTracksTextView=_widthTracksTextView,heightTracksTextView=_heightTracksTextView,size=_size,maximumNumberOfLines=_maximumNumberOfLines,lineFragmentPadding=_lineFragmentPadding,textView=_textView;
- (instancetype)initWithSize:(NSSize)s { if ((self = [super init])) { _size = s; _lineFragmentPadding = 5; } return self; }
- (instancetype)initWithContainerSize:(NSSize)s { return [self initWithSize:s]; }
- (instancetype)init { return [self initWithSize:NSMakeSize(1e7, 1e7)]; }
- (NSSize)containerSize { return _size; } - (void)setContainerSize:(NSSize)s { self.size=s; }
- (void)setSize:(NSSize)s { if(!NSEqualSizes(_size,s)){_size=s;_textView.needsDisplay=YES;} }
- (void)setTextView:(NSTextView *)v {_textView=v;[v _mwUpdateContainerTracking];}
- (void)setWidthTracksTextView:(BOOL)v {_widthTracksTextView=v;[_textView _mwUpdateContainerTracking];}
- (void)setHeightTracksTextView:(BOOL)v {_heightTracksTextView=v;[_textView _mwUpdateContainerTracking];}
- (void)setMaximumNumberOfLines:(NSUInteger)v {_maximumNumberOfLines=v;_textView.needsDisplay=YES;}
- (void)setLineFragmentPadding:(CGFloat)v {_lineFragmentPadding=v;_textView.needsDisplay=YES;}
@end
@implementation NSLayoutManager { NSMutableArray *_containers; NSMutableAttributedString *_mwTemporary; }
- (void)setTextStorage:(NSTextStorage *)s {
    if(_textStorage==s)return;
    _textStorage=s;[_mwTemporary release];_mwTemporary=nil;
}
- (NSMutableAttributedString *)_mwTemporaryAttributesModel {
    if(!_mwTemporary||_mwTemporary.length!=_textStorage.length){
        [_mwTemporary release];_mwTemporary=[[NSMutableAttributedString alloc]initWithString:_textStorage.string?:@""];
    }
    return _mwTemporary;
}
- (void)_mwTemporaryDirty {
    for(NSTextContainer *c in _containers)c.textView.needsDisplay=YES;
}
- (NSDictionary *)temporaryAttributesAtCharacterIndex:(NSUInteger)i effectiveRange:(NSRange *)range {
    return [[self _mwTemporaryAttributesModel] attributesAtIndex:i effectiveRange:range];
}
- (id)temporaryAttribute:(NSString *)name atCharacterIndex:(NSUInteger)i effectiveRange:(NSRange *)range {
    return [[self _mwTemporaryAttributesModel] attribute:name atIndex:i effectiveRange:range];
}
- (void)setTemporaryAttributes:(NSDictionary *)a forCharacterRange:(NSRange)r {
    [[self _mwTemporaryAttributesModel] setAttributes:a?:@{} range:r];[self _mwTemporaryDirty];
}
- (void)addTemporaryAttributes:(NSDictionary *)a forCharacterRange:(NSRange)r {
    [[self _mwTemporaryAttributesModel] addAttributes:a range:r];[self _mwTemporaryDirty];
}
- (void)addTemporaryAttribute:(NSString *)n value:(id)v forCharacterRange:(NSRange)r {
    [[self _mwTemporaryAttributesModel] addAttribute:n value:v range:r];[self _mwTemporaryDirty];
}
- (void)removeTemporaryAttribute:(NSString *)n forCharacterRange:(NSRange)r {
    [[self _mwTemporaryAttributesModel] removeAttribute:n range:r];[self _mwTemporaryDirty];
}
- (void)_mwTemporaryStorageEdited:(NSRange)r change:(NSInteger)delta {
    if(!_mwTemporary)return;
    MWTKRange old;
    if(mw_tk_temp_splice((MWTKRange){r.location,r.length},delta,_mwTemporary.length,_textStorage.length,&old)){
        NSAttributedString *blank=[[[NSAttributedString alloc]initWithString:[_textStorage.string substringWithRange:r]] autorelease];
        [_mwTemporary replaceCharactersInRange:NSMakeRange(old.location,old.length) withAttributedString:blank];
    } else {[_mwTemporary release];_mwTemporary=nil;}
}
- (NSAttributedString *)_mwTemporaryDrawingText {
    if(!_mwTemporary||!_textStorage.length)return _textStorage;
    NSMutableAttributedString *overlay=nil;
    NSArray *keys=@[NSForegroundColorAttributeName,NSBackgroundColorAttributeName,NSUnderlineStyleAttributeName,NSUnderlineColorAttributeName,NSStrikethroughStyleAttributeName];
    NSMutableAttributedString *temp=[self _mwTemporaryAttributesModel];
    /* Color/decoration attributes only: never vary glyph layout or write
     * temporary attributes back into the underlying document. */
    for(NSUInteger i=0;i<temp.length;){
        NSRange r;NSDictionary *attrs=[temp attributesAtIndex:i effectiveRange:&r];
        for(NSString *key in keys)if(attrs[key]){
            if(!overlay)overlay=[[_textStorage mutableCopy] autorelease];
            [overlay addAttribute:key value:attrs[key] range:r];
        }
        if(NSMaxRange(r)<=i)break;i=NSMaxRange(r);
    }
    return overlay?:_textStorage;
}
- (instancetype)init { if ((self = [super init])) _containers = [[NSMutableArray alloc] init]; return self; }
- (void)dealloc {
    for(NSTextContainer *c in _containers)if(c.layoutManager==self)c.layoutManager=nil;
    [_mwTemporary release];[_containers release];[super dealloc];
}
- (NSArray *)textContainers { return [[_containers copy] autorelease]; }
- (void)addTextContainer:(NSTextContainer *)c { [self insertTextContainer:c atIndex:_containers.count]; }
- (void)insertTextContainer:(NSTextContainer *)c atIndex:(NSUInteger)i {
    if(!c)return;
    if(i>_containers.count){[NSException raise:NSRangeException format:@"Text container index out of range"];return;}
    if([_containers indexOfObjectIdenticalTo:c]!=NSNotFound)return;
    if(c.layoutManager&&c.layoutManager!=self){[NSException raise:NSInvalidArgumentException format:@"Text container belongs to another layout manager"];return;}
    [_containers insertObject:c atIndex:i];c.layoutManager=self;
}
- (void)removeTextContainerAtIndex:(NSUInteger)i {
    NSTextContainer *c=[_containers objectAtIndex:i];
    if(c.layoutManager==self)c.layoutManager=nil;
    [_containers removeObjectAtIndex:i];
}
- (CGFloat)defaultLineHeightForFont:(NSFont *)f { CGFloat a, d; mw_font_metrics(f, &a, &d); return ceil(a + d); }
- (CGFloat)defaultBaselineOffsetForFont:(NSFont *)f { CGFloat a, d; mw_font_metrics(f, &a, &d); return ceil(a); }
- (NSRange)glyphRangeForTextContainer:(NSTextContainer *)c {
    _MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:NULL];return NSMakeRange(0,t?t->length:0);
}
- (NSRect)usedRectForTextContainer:(NSTextContainer *)c {
    CGFloat pad=0;_MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:&pad];
    return mw_text_layout_used_rect(t,pad,c.size.width,c.size.height);
}
- (void)ensureLayoutForTextContainer:(NSTextContainer *)c {}
- (NSUInteger)numberOfGlyphs { return [_textStorage length]; }
- (NSRect)boundingRectForGlyphRange:(NSRange)r inTextContainer:(NSTextContainer *)c {
    /* Detached single-container TextKit, like our existing layout manager.
     * Compute current layout on demand; no new input or notification hooks. */
    if(!c || ![_containers containsObject:c] || ![_textStorage length] || !r.length)return NSZeroRect;
    CGFloat pad=0;_MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:&pad];
    return t?mw_text_glyph_range_bounds(t,r,pad):NSZeroRect;
}
- (NSRange)glyphRangeForBoundingRect:(NSRect)r inTextContainer:(NSTextContainer *)c {
    CGFloat pad=0;_MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:&pad];
    return mw_text_glyph_range_in_viewport(t,r,pad);
}
- (NSUInteger)glyphIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c {
    return [self glyphIndexForPoint:p inTextContainer:c fractionOfDistanceThroughGlyph:NULL];
}
- (NSUInteger)glyphIndexForPoint:(NSPoint)p inTextContainer:(NSTextContainer *)c fractionOfDistanceThroughGlyph:(CGFloat *)fraction {
    if(fraction)*fraction=0;
    if(!c||![_containers containsObject:c]||![_textStorage length])return 0;
    CGFloat pad=0;_MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:&pad];
    return t?mw_text_glyph_at(t,NSMakePoint(p.x-pad,p.y),fraction):0;
}
static BOOL mw_tk_pair_inside(NSString *s,NSUInteger p) {
    if(!p||p>=s.length)return NO;
    unichar a=[s characterAtIndex:p-1],b=[s characterAtIndex:p];
    return a>=0xd800&&a<=0xdbff&&b>=0xdc00&&b<=0xdfff;
}
static NSRange mw_tk_slot_range(NSTextStorage *storage,NSRange r,NSRange *actual) {
    NSString *s=storage.string;MWTKRange q=mw_tk_clip((MWTKRange){r.location,r.length},s.length);
    q=mw_tk_expand_pair(q,s.length,mw_tk_pair_inside(s,q.location),mw_tk_pair_inside(s,q.location+q.length));
    NSRange out=NSMakeRange(q.location,q.length);if(actual)*actual=out;return out;
}
- (NSRange)glyphRangeForCharacterRange:(NSRange)r actualCharacterRange:(NSRange *)actual {
    return mw_tk_slot_range(_textStorage,r,actual);
}
- (NSRange)characterRangeForGlyphRange:(NSRange)r actualGlyphRange:(NSRange *)actual {
    return mw_tk_slot_range(_textStorage,r,actual);
}
- (_MWTextLayout *)_mwTextLayoutForContainer:(NSTextContainer *)c padding:(CGFloat *)padOut {
    if(!c||![_containers containsObject:c]||![_textStorage length])return nil;
    CGFloat pad=fmax(0,c.lineFragmentPadding),w=c.size.width>0&&c.size.width<1e6?fmax(0.001,c.size.width-2*pad):0;
    if(padOut)*padOut=pad;
    return mw_text_layout_allocated(_textStorage,w,c.size.height,c.maximumNumberOfLines);
}
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRange *)range {
    NSTextContainer *c=_containers.firstObject;CGFloat pad=0;
    NSRect rect=NSZeroRect;if(range)*range=NSMakeRange(NSNotFound,0);
    _MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:&pad];
    if(t)mw_text_line_fragment(t,i,c.size.width,pad,range,&rect,NULL,NULL);
    return rect;
}
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)i effectiveRange:(NSRange *)range {
    NSTextContainer *c=_containers.firstObject;CGFloat pad=0;
    NSRect rect=NSZeroRect;if(range)*range=NSMakeRange(NSNotFound,0);
    _MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:&pad];
    if(t)mw_text_line_fragment(t,i,c.size.width,pad,range,NULL,&rect,NULL);
    return rect;
}
- (NSPoint)locationForGlyphAtIndex:(NSUInteger)i {
    NSTextContainer *c=_containers.firstObject;CGFloat pad=0;
    NSPoint point=NSZeroPoint;_MWTextLayout *t=[self _mwTextLayoutForContainer:c padding:&pad];
    if(t)mw_text_line_fragment(t,i,c.size.width,pad,NULL,NULL,NULL,&point);
    return point;
}
- (void)enumerateLineFragmentsForGlyphRange:(NSRange)range usingBlock:(void (^)(NSRect,NSRect,NSTextContainer *,NSRange,BOOL *))block {
    if(!block)return;
    NSTextContainer *c=[_containers.firstObject retain];CGFloat pad=0;
    _MWTextLayout *t=[[self _mwTextLayoutForContainer:c padding:&pad] retain];
    if(!t){[c release];return;}
    MWTKRange q=mw_tk_clip((MWTKRange){range.location,range.length},t->length);
    CGFloat width=c.size.width;BOOL stop=NO;[self retain];
    @try {
        /* Progress by the original immutable layout's full line ranges. */
        for(NSUInteger i=q.location;i<q.location+q.length&&!stop;){
            NSRect rect,used;NSRange line;
            if(!mw_text_line_fragment(t,i,width,pad,&line,&rect,&used,NULL))break;
            block(rect,used,c,line,&stop);
            NSUInteger next=NSMaxRange(line);if(next<=i)break;i=next;
        }
    } @finally {[t release];[c release];[self release];}
}
- (void)_mwDrawTemporaryRange:(NSRange)r atPoint:(NSPoint)p background:(BOOL)background {
    NSTextContainer *c=_containers.firstObject;if(!c||!_textStorage.length)return;
    CGFloat pad=fmax(0,c.lineFragmentPadding),w=c.size.width>0&&c.size.width<1e6?fmax(0.001,c.size.width-2*pad):0;
    _MWTextLayout *t=mw_text_layout_allocated([self _mwTemporaryDrawingText],w,c.size.height,c.maximumNumberOfLines);
    if(t)mw_text_layout_draw_range(t,r,NSMakePoint(p.x+pad,p.y),background);
}
- (void)drawGlyphsForGlyphRange:(NSRange)r atPoint:(NSPoint)p {[self _mwDrawTemporaryRange:r atPoint:p background:NO];}
- (void)drawBackgroundForGlyphRange:(NSRange)r atPoint:(NSPoint)p {[self _mwDrawTemporaryRange:r atPoint:p background:YES];}
@end

/* ======================================================================= controllers for bindings */
@implementation NSController
- (BOOL)commitEditing { return YES; }
- (void)discardEditing {}
- (BOOL)isEditing { return NO; }
- (instancetype)initWithCoder:(NSCoder *)c { return [self init]; }
@end
/* values.<key> reads and writes the user defaults */
@interface _MWDefaultsValues : NSObject @end
@implementation _MWDefaultsValues
- (id)valueForKey:(NSString *)k { return [[NSUserDefaults standardUserDefaults] objectForKey:k]; }
- (void)setValue:(id)v forKey:(NSString *)k { [[NSUserDefaults standardUserDefaults] setObject:v forKey:k]; }
@end
@implementation NSUserDefaultsController { _MWDefaultsValues *_values; NSDictionary *_initial; }
static NSUserDefaultsController *g_udc;
static void defaults_changed(NSString *k, BOOL did) {   /* observers of values.<key> */
    NSString *p = [@"values." stringByAppendingString:k];
    if (did) { [g_udc->_values didChangeValueForKey:k]; [g_udc didChangeValueForKey:p]; }
    else { [g_udc->_values willChangeValueForKey:k]; [g_udc willChangeValueForKey:p]; }
}
+ (NSUserDefaultsController *)sharedUserDefaultsController {
    if (!g_udc) { g_udc = [[self alloc] initWithDefaults:nil initialValues:nil]; mw_defaults_change_hook = defaults_changed; }
    return g_udc;
}
- (instancetype)initWithDefaults:(NSUserDefaults *)d initialValues:(NSDictionary *)v {
    if ((self = [super init])) { _values = [[_MWDefaultsValues alloc] init]; _initial = [v copy]; _appliesImmediately = YES; }
    return self;
}
- (instancetype)init { return [self initWithDefaults:nil initialValues:nil]; }
- (instancetype)initWithCoder:(NSCoder *)c {
    if ([c decodeBoolForKey:@"NSSharedInstance"] || ![c containsValueForKey:@"NSSharedInstance"]) { [self release]; return [[NSUserDefaultsController sharedUserDefaultsController] retain]; }
    return [self init];
}
- (void)dealloc { [_values release]; [_initial release]; [super dealloc]; }
- (NSUserDefaults *)defaults { return [NSUserDefaults standardUserDefaults]; }
- (id)values { return _values; }
- (NSDictionary *)initialValues { return _initial; }
- (void)setInitialValues:(NSDictionary *)v { [_initial release]; _initial = [v copy]; if (v) [[NSUserDefaults standardUserDefaults] registerDefaults:v]; }
- (void)revert:(id)s {} - (void)save:(id)s { [[NSUserDefaults standardUserDefaults] synchronize]; }
- (void)revertToInitialValues:(id)s { for (NSString *k in _initial) [_values setValue:_initial[k] forKey:k]; }
- (BOOL)hasUnappliedChanges { return NO; }
@end
@implementation NSObjectController
- (instancetype)initWithContent:(id)c { if ((self = [super init])) _content = [c retain]; return self; }
- (void)dealloc { [_content release]; [super dealloc]; }
- (id)selection { return _content; }
- (NSArray *)selectedObjects { return _content ? @[_content] : @[]; }
@end
@implementation NSArrayController
- (NSArray *)arrangedObjects { return [self.content isKindOfClass:[NSArray class]] ? self.content : @[]; }
- (void)addObject:(id)o { if (!self.content) self.content = [NSMutableArray array]; if ([self.content respondsToSelector:@selector(addObject:)]) [self.content addObject:o]; }
- (void)removeObject:(id)o { if ([self.content respondsToSelector:@selector(removeObject:)]) [self.content removeObject:o]; }
- (NSUInteger)selectionIndex { return NSNotFound; }
- (BOOL)setSelectionIndex:(NSUInteger)i { return NO; }
- (NSIndexSet *)selectionIndexes { return [NSIndexSet indexSet]; }
- (BOOL)setSelectionIndexes:(NSIndexSet *)i { return NO; }
- (void)rearrangeObjects {}
@end

/* ======================================================================= WebView (legacy WebKit): an empty view */
@implementation WebView
- (id)mainFrame { return nil; }
- (void)setFrameLoadDelegate:(id)d {} - (void)setPolicyDelegate:(id)d {} - (void)setUIDelegate:(id)d {} - (void)setResourceLoadDelegate:(id)d {}
- (void)setDrawsBackground:(BOOL)d {} - (void)setMainFrameURL:(NSString *)u {}
- (void)drawRect:(NSRect)r { mw_draw_text_in(@"Web content is not available in scion.", self.bounds, [NSFont systemFontOfSize:12], [NSColor secondaryLabelColor], NSTextAlignmentCenter, NSLineBreakByWordWrapping, YES, YES); }
@end

/* ======================================================================= segmented controls from nibs */
@interface NSSegmentItem : NSObject { @public NSString *label; NSImage *image; NSInteger tag; CGFloat width; BOOL selected, disabled; } @end
@implementation NSSegmentItem
- (instancetype)initWithCoder:(NSCoder *)c {
    label = [[c decodeObjectForKey:@"NSSegmentItemLabel"] copy]; image = [[c decodeObjectForKey:@"NSSegmentItemImage"] retain];
    tag = [c decodeIntegerForKey:@"NSSegmentItemTag"]; width = [c decodeDoubleForKey:@"NSSegmentItemWidth"];
    selected = [c decodeBoolForKey:@"NSSegmentItemSelected"]; disabled = [c decodeBoolForKey:@"NSSegmentItemDisabled"];
    return self;
}
- (void)dealloc { [label release]; [image release]; [super dealloc]; }
@end
@implementation NSSegmentedControl (MWNib)
- (void)_mwDecodeNib:(NSCoder *)c {
    [super _mwDecodeNib:c];
    NSCell *cell = [c decodeObjectForKey:@"NSCell"];
    NSArray *items = [cell respondsToSelector:@selector(_mwNib:)] ? [(id)cell performSelector:@selector(_mwNib:) withObject:@"NSSegmentImages"] : nil;
    if (![items isKindOfClass:[NSArray class]]) return;
    self.segmentCount = (NSInteger)[items count];
    for (NSUInteger i = 0; i < [items count]; i++) {
        NSSegmentItem *s = items[i];
        if (![s isKindOfClass:[NSSegmentItem class]]) continue;
        if (s->label) [self setLabel:s->label forSegment:(NSInteger)i];
        if (s->width > 0) [self setWidth:s->width forSegment:(NSInteger)i];
        if (s->disabled) [self setEnabled:NO forSegment:(NSInteger)i];
        if (s->selected) [self setSelected:YES forSegment:(NSInteger)i];
        if ([self respondsToSelector:@selector(setTag:forSegment:)]) [self setTag:s->tag forSegment:(NSInteger)i];
        if (s->image && [self respondsToSelector:@selector(setImage:forSegment:)]) [self setImage:s->image forSegment:(NSInteger)i];
    }
}
@end

/* ======================================================================= small additions apps call */
@implementation NSColor (MWMoreColors)
+ (NSArray *)alternatingContentBackgroundColors { return @[[NSColor controlBackgroundColor], [NSColor colorWithWhite:0.5 alpha:0.06]]; }
+ (NSArray *)controlAlternatingRowBackgroundColors { return [self alternatingContentBackgroundColors]; }
+ (NSColor *)textInsertionPointColor { return [NSColor textColor]; }
+ (NSColor *)unemphasizedSelectedTextBackgroundColor { return [NSColor colorWithWhite:0.5 alpha:0.3]; }
+ (NSColor *)colorWithCalibratedHue:(CGFloat)h saturation:(CGFloat)s brightness:(CGFloat)b alpha:(CGFloat)a { return [NSColor colorWithHue:h saturation:s brightness:b alpha:a]; }
- (NSColor *)colorUsingType:(NSInteger)t { return self; }
@end
@implementation NSWindow (MWMore)
- (void)disableFlushWindow {} - (void)enableFlushWindow {}
- (void)setContentBorderThickness:(CGFloat)t forEdge:(NSRectEdge)e {} - (CGFloat)contentBorderThicknessForEdge:(NSRectEdge)e { return 0; }
- (void)setAutorecalculatesContentBorderThickness:(BOOL)f forEdge:(NSRectEdge)e {}
- (NSArray *)tabbedWindows { return nil; }
- (void)layoutIfNeeded { [[self _mwRootView] layoutSubtreeIfNeeded]; }
@end
@implementation NSView (MWMenuItem) - (NSMenuItem *)enclosingMenuItem { return nil; } @end
@implementation NSScrollView (MWSizes)
+ (NSSize)frameSizeForContentSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v borderType:(NSBorderType)b {
    CGFloat e = b == NSNoBorder ? 0 : 2; return NSMakeSize(s.width + e + (v ? 15 : 0), s.height + e + (h ? 15 : 0));
}
+ (NSSize)contentSizeForFrameSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v borderType:(NSBorderType)b {
    CGFloat e = b == NSNoBorder ? 0 : 2; return NSMakeSize(s.width - e - (v ? 15 : 0), s.height - e - (h ? 15 : 0));
}
- (void)setUsesPredominantAxisScrolling:(BOOL)f {} - (BOOL)usesPredominantAxisScrolling { return YES; }
@end
@implementation NSWorkspace (MWMore)
- (NSImage *)iconForFileType:(NSString *)t { return [NSImage imageNamed:@"NSMultipleDocuments"]; }
- (BOOL)performFileOperation:(NSString *)op source:(NSString *)src destination:(NSString *)dst files:(NSArray *)files tag:(NSInteger *)tag {
    if (tag) *tag = -1;
    return NO;   /* ponytail: no Trash yet; never delete for real in its place */
}
@end
@implementation NSImage (MWMore) - (void)lockFocusFlipped:(BOOL)f { [self lockFocus]; } @end
@implementation NSFont (MWMore)
- (NSSize)maximumAdvancement { return NSMakeSize(mw_text_size(@"W", self).width, 0); }
- (NSCharacterSet *)coveredCharacterSet { return [(id)CTFontCopyCharacterSet((CTFontRef)self) autorelease]; }
@end
@implementation NSApplication (MWDocuments) - (NSArray *)orderedDocuments { id dc = mw_document_controller_if_any(); return dc ? [dc documents] : @[]; } @end
/* Application-local named pasteboards. Keep the first item (including declared
 * legacy types) separately so direct setData: and declareTypes: continue to
 * work, and preserve each modern writeObjects: item independently. No host
 * clipboard calls, cross-process sharing, or lazy owner fulfillment. */
@interface _MWNamedPasteboard : NSPasteboard {
    NSMutableArray *_order, *_additionalItems;
    NSMutableDictionary *_data;
    NSInteger _count;
    BOOL _hasFirst;
}
@end
static BOOL named_text_type(NSString *type) {
    return [type isEqual:NSPasteboardTypeString] || [type isEqual:NSStringPboardType] ||
           [type isEqual:@"public.plain-text"];
}
static NSPasteboardItem *named_item_copy(NSPasteboardItem *source) {
    NSPasteboardItem *item = [[[NSPasteboardItem alloc] init] autorelease];
    for (NSString *type in source.types) {
        NSData *data = [source dataForType:type];
        if (data) [item setData:[[data copy] autorelease] forType:type];
    }
    return item;
}
static NSPasteboardItem *named_item_for_object(id object) {
    if ([object isKindOfClass:[NSPasteboardItem class]]) return named_item_copy(object);
    NSPasteboardItem *item = [[[NSPasteboardItem alloc] init] autorelease];
    if ([object isKindOfClass:[NSString class]]) {
        if (![item setString:object forType:NSPasteboardTypeString]) return nil;
    } else if ([object isKindOfClass:[NSAttributedString class]]) {
        /* Preserve the existing plain text representation; rich text is not implemented. */
        if (![item setString:[object string] forType:NSPasteboardTypeString]) return nil;
    } else if ([object isKindOfClass:[NSURL class]]) {
        BOOL file = [object isFileURL];
        if (![item setString:[object absoluteString] forType:file ? NSPasteboardTypeFileURL : NSPasteboardTypeURL] ||
            ![item setString:file ? [object path] : [object absoluteString] forType:NSPasteboardTypeString]) return nil;
    } else {
        return nil;
    }
    return item;
}
@implementation _MWNamedPasteboard
- (instancetype)init {
    if ((self = [super init])) {
        _order = [[NSMutableArray alloc] init];
        _data = [[NSMutableDictionary alloc] init];
        _additionalItems = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void)dealloc { [_order release]; [_data release]; [_additionalItems release]; [super dealloc]; }
- (NSArray *)types {
    NSMutableArray *types = [[_order mutableCopy] autorelease];
    for (NSPasteboardItem *item in _additionalItems)
        for (NSString *type in item.types)
            if (![types containsObject:type]) [types addObject:type];
    return [[types copy] autorelease];
}
- (NSInteger)changeCount { return _count; }
- (NSInteger)clearContents {
    [_order removeAllObjects]; [_data removeAllObjects]; [_additionalItems removeAllObjects];
    _hasFirst = NO;
    return ++_count;
}
- (NSInteger)declareTypes:(NSArray *)t owner:(id)o {
    [self clearContents];
    _hasFirst = YES;
    for (NSString *type in t) if (![_order containsObject:type]) [_order addObject:type];
    return _count;
}
- (BOOL)setData:(NSData *)d forType:(NSPasteboardType)t {
    if (!t) return NO;
    _hasFirst = YES;
    if (![_order containsObject:t]) [_order addObject:t];
    if (d) [_data setObject:[[d copy] autorelease] forKey:t]; else [_data removeObjectForKey:t];
    return YES;
}
- (BOOL)setString:(NSString *)s forType:(NSPasteboardType)t { return [self setData:[s dataUsingEncoding:NSUTF8StringEncoding] forType:t]; }
- (BOOL)writeObjects:(NSArray *)objects {
    /* Materialize before changing the board; an unsupported item must not
     * discard existing selections or partially append the rest of the array. */
    NSMutableArray *items = [NSMutableArray array];
    for (id object in objects) {
        NSPasteboardItem *item = named_item_for_object(object);
        if (!item) return NO;
        [items addObject:item];
    }
    for (NSPasteboardItem *item in items) {
        if (!_hasFirst) {
            _hasFirst = YES;
            for (NSString *type in item.types) [self setData:[item dataForType:type] forType:type];
        } else {
            [_additionalItems addObject:item];
        }
    }
    return items.count != 0;
}
- (NSArray *)pasteboardItems {
    NSMutableArray *items = [NSMutableArray array];
    if (_hasFirst) {
        NSPasteboardItem *first = [[[NSPasteboardItem alloc] init] autorelease];
        for (NSString *type in _order) {
            NSData *data = _data[type];
            if (data) [first setData:data forType:type];
        }
        [items addObject:first];
    }
    for (NSPasteboardItem *item in _additionalItems) [items addObject:named_item_copy(item)];
    return [[items copy] autorelease];
}
- (NSData *)dataForType:(NSPasteboardType)t {
    if (!t) return nil;
    NSData *first = _data[t];
    if (!named_text_type(t)) {
        if (first) return first;
        for (NSPasteboardItem *item in _additionalItems) {
            NSData *data = [item dataForType:t];
            if (data) return data;
        }
        return nil;
    }
    /* Combine all plain-text items with newline separators. Keep binary
     * and property-list types as the first matching item's representation. */
    NSMutableData *combined = nil;
    for (NSPasteboardItem *item in _additionalItems) {
        NSData *data = [item dataForType:t];
        if (!data) continue;
        if (!first) { first = data; continue; }
        if (!combined) combined = [[first mutableCopy] autorelease];
        [combined appendBytes:"\n" length:1];
        [combined appendData:data];
    }
    return combined ? [[combined copy] autorelease] : first;
}
- (NSString *)stringForType:(NSPasteboardType)t {
    if (!t) return nil;
    NSMutableArray *strings = [NSMutableArray array];
    NSData *first = _data[t];
    NSString *value = first ? [[[NSString alloc] initWithData:first encoding:NSUTF8StringEncoding] autorelease] : nil;
    if (value) [strings addObject:value];
    for (NSPasteboardItem *item in _additionalItems) {
        value = [item stringForType:t];
        if (value) [strings addObject:value];
    }
    return strings.count ? [strings componentsJoinedByString:@"\n"] : nil;
}
- (NSArray *)readObjectsForClasses:(NSArray *)classes options:(NSDictionary *)options {
    NSMutableArray *result = [NSMutableArray array];
    for (NSPasteboardItem *item in self.pasteboardItems) for (Class requested in classes) {
        id value = nil;
        if (requested == [NSString class]) {
            for (NSString *type in @[NSPasteboardTypeString, NSStringPboardType, @"public.plain-text"]) {
                value = [item stringForType:type];
                if (value) break;
            }
        } else if (requested == [NSPasteboardItem class]) {
            value = item;
        } else if (requested == [NSURL class]) {
            /* Do not inspect file contents to infer a UTI. Unsupported file
             * type filtering returns no URL; all other representations stay local. */
            if ([options[NSPasteboardURLReadingContentsConformToTypesKey] count]) continue;
            BOOL onlyFiles = [options[NSPasteboardURLReadingFileURLsOnlyKey] boolValue];
            NSString *url = [item stringForType:NSPasteboardTypeFileURL];
            if (!url && !onlyFiles) url = [item stringForType:NSPasteboardTypeURL];
            NSURL *candidate = url ? [NSURL URLWithString:url] : nil;
            if (candidate && (!onlyFiles || candidate.isFileURL)) value = candidate;
        }
        if (value) { [result addObject:value]; break; }
    }
    return result;
}
- (BOOL)canReadObjectForClasses:(NSArray *)c options:(NSDictionary *)o {
    return [self readObjectsForClasses:c options:o].count != 0;
}
- (NSPasteboardType)availableTypeFromArray:(NSArray *)a {
    NSArray *types = self.types;
    for (NSString *t in a) if ([types containsObject:t]) return t;
    return nil;
}
@end
@implementation NSPasteboard (MWMore)
+ (NSPasteboard *)pasteboardWithName:(NSPasteboardName)n {
    if (!n || [n isEqualToString:NSPasteboardNameGeneral]) return [NSPasteboard generalPasteboard];
    static NSMutableDictionary *named;
    if (!named) named = [[NSMutableDictionary alloc] init];
    NSPasteboard *p = [named objectForKey:n];
    if (!p) { p = [[[_MWNamedPasteboard alloc] init] autorelease]; [named setObject:p forKey:n]; }
    return p;
}
- (id)propertyListForType:(NSPasteboardType)t { NSData *d = [self dataForType:t]; return d ? [NSPropertyListSerialization propertyListWithData:d options:0 format:NULL error:NULL] : nil; }
- (BOOL)setPropertyList:(id)p forType:(NSPasteboardType)t { NSData *d = [NSPropertyListSerialization dataWithPropertyList:p format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL]; return d && [self setData:d forType:t]; }
@end
@implementation NSTextView (MWFind) - (void)performFindPanelAction:(id)s {} @end
@implementation NSSavePanel (MWMore) - (void)setTreatsFilePackagesAsDirectories:(BOOL)f {} - (BOOL)treatsFilePackagesAsDirectories { return NO; } @end
@implementation NSOpenPanel (MWMore) - (void)setAccessoryViewDisclosed:(BOOL)f {} - (BOOL)isAccessoryViewDisclosed { return YES; } @end
@implementation WebView (MWPrefs) - (id)preferences { return nil; } - (void)setPreferences:(id)p {} - (void)stopLoading:(id)s {} @end

/* ======================================================================= bindings: the bound value follows the model through KVO */
@interface NSObject (MWBindingStore) - (NSMutableDictionary *)_mwBindings; @end
@interface _MWBinding : NSObject { @public id target; NSString *binding, *keyPath; id observed; NSDictionary *options; } @end
@implementation _MWBinding
- (void)dealloc { [observed removeObserver:self forKeyPath:keyPath]; [binding release]; [keyPath release]; [observed release]; [options release]; [super dealloc]; }
- (void)_mwApply {
    id v = [observed valueForKeyPath:keyPath];
    NSValueTransformer *t = options[NSValueTransformerBindingOption];
    if (!t && options[NSValueTransformerNameBindingOption]) t = [NSValueTransformer valueTransformerForName:options[NSValueTransformerNameBindingOption]];
    if (t) v = [t transformedValue:v];
    if (!v && options[NSNullPlaceholderBindingOption]) v = options[NSNullPlaceholderBindingOption];
    NSString *b = binding;
    @try {
        if ([b hasPrefix:@"displayPatternValue"] || [b hasPrefix:@"displayPatternTitle"]) {   /* "%{value1}@ of %{value2}@" */
            NSString *pattern = nil; NSMutableString *out = nil;
            BOOL title = [b hasPrefix:@"displayPatternTitle"];
            NSDictionary *all = [target _mwBindings];
            for (NSString *k in all) {
                _MWBinding *o = all[k];
                if (![k hasPrefix:title ? @"displayPatternTitle" : @"displayPatternValue"]) continue;
                if (!pattern) pattern = o->options[@"NSDisplayPattern"];
            }
            if (!pattern) return;
            out = [[pattern mutableCopy] autorelease];
            for (NSString *k in all) {
                if (![k hasPrefix:title ? @"displayPatternTitle" : @"displayPatternValue"]) continue;
                _MWBinding *o = all[k];
                id val = [o->observed valueForKeyPath:o->keyPath];
                NSString *tok = [NSString stringWithFormat:@"%%{%@%@}@", title ? @"title" : @"value", [k substringFromIndex:19]];
                [out replaceOccurrencesOfString:tok withString:val ? [val description] : @"" options:0 range:NSMakeRange(0, [out length])];
            }
            if (title && [target respondsToSelector:@selector(setTitle:)]) [target setTitle:out]; else if ([target respondsToSelector:@selector(setStringValue:)]) [target setStringValue:out];
            return;
        }
        if ([b isEqualToString:NSValueBinding] && [target isKindOfClass:[NSButton class]]) [(NSButton *)target setState:[v boolValue] ? NSControlStateValueOn : NSControlStateValueOff];
        else if ([b isEqualToString:NSValueBinding] && [target respondsToSelector:@selector(setObjectValue:)]) [target setObjectValue:v];
        else if ([b isEqualToString:NSEnabledBinding] || [b hasPrefix:@"enabled"]) [target setValue:@([v boolValue]) forKey:@"enabled"];
        else if ([b isEqualToString:NSHiddenBinding]) [target setValue:@([v boolValue]) forKey:@"hidden"];
        else if ([b isEqualToString:@"selectedIndex"] && [target respondsToSelector:@selector(selectItemAtIndex:)]) [target selectItemAtIndex:[v integerValue]];
        else if ([b isEqualToString:@"selectedTag"] && [target respondsToSelector:@selector(selectItemWithTag:)]) [target selectItemWithTag:[v integerValue]];
        else [target setValue:v forKey:b];
    } @catch (NSException *e) {}
}
- (void)observeValueForKeyPath:(NSString *)p ofObject:(id)o change:(NSDictionary *)c context:(void *)ctx { [self _mwApply]; }
/* what the user chose goes to the bound object, before the control sends its action. ponytail: only pop-up buttons call this */
- (void)_mwStore:(id)v {
    NSValueTransformer *t = options[NSValueTransformerBindingOption];
    if (!t && options[NSValueTransformerNameBindingOption]) t = [NSValueTransformer valueTransformerForName:options[NSValueTransformerNameBindingOption]];
    if (t && ![[t class] allowsReverseTransformation]) return;
    @try { [observed setValue:t ? [t reverseTransformedValue:v] : v forKeyPath:keyPath]; } @catch (NSException *e) { NSLog(@"binding %@: %@", binding, e); }
}
@end
@implementation NSObject (NSKeyValueBindingCreation)
+ (void)exposeBinding:(NSString *)b {}
- (NSArray *)exposedBindings { return @[]; }
- (Class)valueClassForBinding:(NSString *)b { return Nil; }
- (NSMutableDictionary *)_mwBindings { NSMutableDictionary *d = objc_getAssociatedObject(self, "mw_bindings"); if (!d) { d = [NSMutableDictionary dictionary]; objc_setAssociatedObject(self, "mw_bindings", d, OBJC_ASSOCIATION_RETAIN); } return d; }
- (void)bind:(NSString *)b toObject:(id)o withKeyPath:(NSString *)p options:(NSDictionary *)opts {
    if (!b || !o || !p) return;
    [self unbind:b];
    _MWBinding *bi = [[[_MWBinding alloc] init] autorelease];
    bi->target = self; bi->binding = [b copy]; bi->keyPath = [p copy]; bi->observed = [o retain]; bi->options = [opts copy];
    [self _mwBindings][b] = bi;
    [o addObserver:bi forKeyPath:p options:0 context:NULL];
    [bi _mwApply];
}
- (void)unbind:(NSString *)b { [[self _mwBindings] removeObjectForKey:b]; }
- (NSDictionary *)infoForBinding:(NSString *)b {
    _MWBinding *bi = [self _mwBindings][b];
    return bi ? @{NSObservedObjectKey: bi->observed, NSObservedKeyPathKey: bi->keyPath, NSOptionsKey: bi->options ?: @{}} : nil;
}
@end
void mw_store_binding(id o, NSString *b, id v) { NSDictionary *d = objc_getAssociatedObject(o, "mw_bindings"); [(_MWBinding *)d[b] _mwStore:v]; }
@implementation NSWindow (MWTabbing)
- (void)setUserInterfaceItemIdentifier:(NSString *)i { objc_setAssociatedObject(self, "mw_uiid", i, OBJC_ASSOCIATION_COPY); } - (NSString *)userInterfaceItemIdentifier { return objc_getAssociatedObject(self, "mw_uiid"); }
@end

/* ======================================================================= odds and ends Itsycal (and many apps) import */
NSString *const NSLinkAttributeName = @"NSLink", *const NSBaselineOffsetAttributeName = @"NSBaselineOffset";
NSString *const NSFontFeatureSettingsAttribute = @"NSCTFontFeatureSettingsAttribute", *const NSFontFeatureTypeIdentifierKey = @"CTFeatureTypeIdentifier",
    *const NSFontFeatureSelectorIdentifierKey = @"CTFeatureSelectorIdentifier";
NSString *const NSMultipleValuesPlaceholderBindingOption = @"NSMultipleValuesPlaceholder", *const NSNoSelectionPlaceholderBindingOption = @"NSNoSelectionPlaceholder",
    *const NSNotApplicablePlaceholderBindingOption = @"NSNotApplicablePlaceholder";
#include "accessibility_constants.inc"

/* NSDictionaryOfVariableBindings(a, b) -> @{@"a": a, @"b": b} */
NSDictionary *_NSDictionaryOfVariableBindings(NSString *names, id first, ...) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    NSArray *keys = [names componentsSeparatedByString:@","];
    va_list ap; va_start(ap, first);
    id v = first;
    for (NSUInteger i = 0; i < keys.count; i++) {
        NSString *k = [keys[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (i) v = va_arg(ap, id);
        if (v && k.length) d[k] = v;
    }
    va_end(ap);
    return d;
}

/* NSAffineTransform (Foundation, more.m) drawing into the current context */
typedef struct { CGFloat m11, m12, m21, m22, tX, tY; } MWAffine;
@interface NSAffineTransform : NSObject - (MWAffine)transformStruct; @end
static CGAffineTransform affine(NSAffineTransform *t) { MWAffine a = [t transformStruct]; return CGAffineTransformMake(a.m11, a.m12, a.m21, a.m22, a.tX, a.tY); }
@implementation NSAffineTransform (MWDrawing)
- (void)concat { CGContextRef c = mw_cg(); if (c) CGContextConcatCTM(c, affine(self)); }
- (void)set {
    CGContextRef c = mw_cg(); if (!c) return;
    CGContextConcatCTM(c, CGAffineTransformInvert(CGContextGetCTM(c)));
    CGContextConcatCTM(c, affine(self));
}
@end

/* NSSound (declared in AppKit.h): WAV decoded to float32 and played on a thread through the host's audio output
 * (UI_AUDIO_*). soundNamed: looks in the app's resources (ponytail: no system sounds such as "Glass"; no AIFF, MP3 or
 * AAC: AudioToolbox's decoders when an app needs them). */
static uint32_t rd16(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t rd32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
/* the samples of a RIFF WAVE file as interleaved float32, or nil */
static NSData *wav_decode(NSData *d, int *rate, int *channels) {
    const uint8_t *p = d.bytes, *end = p + d.length;
    if (d.length < 12 || memcmp(p, "RIFF", 4) || memcmp(p + 8, "WAVE", 4)) return nil;
    int fmt = 0, bits = 0, ch = 0, hz = 0; const uint8_t *data = NULL; uint32_t size = 0;
    for (const uint8_t *c = p + 12; c + 8 <= end; ) {
        uint32_t n = rd32(c + 4);
        const uint8_t *body = c + 8;
        if (n > (uint32_t)(end - body)) n = (uint32_t)(end - body);
        if (!memcmp(c, "fmt ", 4) && n >= 16) {
            fmt = rd16(body); ch = rd16(body + 2); hz = rd32(body + 4); bits = rd16(body + 14);
            if (fmt == 0xFFFE && n >= 26) fmt = rd16(body + 24);   /* WAVE_FORMAT_EXTENSIBLE: the subformat */
        } else if (!memcmp(c, "data", 4)) { data = body; size = n; }
        c = body + n + (n & 1);
    }
    if (!data || ch <= 0 || hz <= 0 || !((fmt == 1 && bits >= 8 && bits <= 32 && bits % 8 == 0) || (fmt == 3 && (bits == 32 || bits == 64)))) return nil;
    size_t bps = bits / 8, n = size / bps;
    NSMutableData *out = [NSMutableData dataWithLength:n * sizeof(float)];
    float *f = out.mutableBytes;
    for (size_t i = 0; i < n; i++) {
        const uint8_t *s = data + i * bps;
        if (fmt == 3) { if (bits == 32) { float v; memcpy(&v, s, 4); f[i] = v; } else { double v; memcpy(&v, s, 8); f[i] = (float)v; } }
        else if (bits == 8) f[i] = (s[0] - 128) / 128.0f;   /* 8-bit WAV is unsigned */
        else { int32_t v = 0; for (size_t k = 0; k < bps; k++) v |= (int32_t)s[k] << (8 * (k + 4 - bps)); f[i] = v / 2147483648.0f; }
    }
    *rate = hz; *channels = ch;
    return out;
}
@implementation NSSound {
    NSData *_samples; int _rate, _channels;
    volatile int _playing, _stopping; size_t _pos;
}
+ (instancetype)soundNamed:(NSString *)n {
    if (!n.length) return nil;
    NSString *p = [[NSBundle mainBundle] pathForResource:n ofType:n.pathExtension.length ? nil : @"wav"];
    NSSound *s = p ? [[[self alloc] initWithContentsOfFile:p byReference:YES] autorelease] : nil;
    if (s) s.name = n;
    return s;
}
- (instancetype)initWithData:(NSData *)d {
    if (!(self = [super init])) return nil;
    _samples = [wav_decode(d, &_rate, &_channels) retain];
    if (!_samples) { [self release]; return nil; }
    _volume = 1;
    return self;
}
- (instancetype)initWithContentsOfFile:(NSString *)p byReference:(BOOL)r {
    NSData *d = p ? [NSData dataWithContentsOfFile:p] : nil;
    if (!d) { [self release]; return nil; }
    if ((self = [self initWithData:d])) _name = [[[p lastPathComponent] stringByDeletingPathExtension] copy];
    return self;
}
- (instancetype)initWithContentsOfURL:(NSURL *)u byReference:(BOOL)r { return [self initWithContentsOfFile:u.path byReference:r]; }
- (void)dealloc { [_name release]; [_samples release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z {
    NSSound *c = [[NSSound alloc] init];
    c->_samples = [_samples retain]; c->_rate = _rate; c->_channels = _channels; c->_volume = _volume; c->_loops = _loops;
    c->_name = [_name copy];
    return c;
}
- (NSTimeInterval)duration { return _rate ? (double)_samples.length / sizeof(float) / _channels / _rate : 0; }
- (NSTimeInterval)currentTime { return _rate ? (double)_pos / _channels / _rate : 0; }
- (void)setCurrentTime:(NSTimeInterval)t { size_t f = t > 0 ? (size_t)(t * _rate) : 0; _pos = f * _channels; }
- (BOOL)isPlaying { return _playing; }
- (void)_mwPlay {
    @autoreleasepool {
        int64_t stream = ui(UI_AUDIO_OPEN, (uint64_t)_rate, (uint64_t)_channels, 0, 0, 0);
        const float *all = _samples.bytes; size_t total = _samples.length / sizeof(float), chunk = (size_t)_rate / 20 * _channels;
        float *buf = malloc(chunk * sizeof(float));
        int started = 0;
        do {
            while (_pos < total && !_stopping) {
                size_t n = total - _pos < chunk ? total - _pos : chunk;
                for (size_t i = 0; i < n; i++) buf[i] = all[_pos + i] * _volume;
                ui(UI_AUDIO_WRITE, (uint64_t)stream, U(buf), n / _channels, 0, 0);
                if (!started) { ui(UI_AUDIO_CTL, (uint64_t)stream, 0, 0, 0, 0); started = 1; }
                _pos += n;
            }
            if (_loops && !_stopping) _pos = 0;
        } while (_loops && !_stopping);
        while (!_stopping && ui(UI_AUDIO_CTL, (uint64_t)stream, 3, 0, 0, 0) > 0) usleep(5000);   /* let the queued frames play */
        BOOL finished = !_stopping, paused = _stopping == 2;
        ui(UI_AUDIO_CTL, (uint64_t)stream, 1, 0, 0, 0); ui(UI_AUDIO_CTL, (uint64_t)stream, 2, 0, 0, 0);
        free(buf);
        if (!paused) _pos = 0;
        _playing = 0;
        id d = _delegate;
        if (!paused && [d respondsToSelector:@selector(sound:didFinishPlaying:)])   /* NO when stopped */
            dispatch_async(dispatch_get_main_queue(), ^{ [d sound:self didFinishPlaying:finished]; [self release]; });
        else [self release];
    }
}
- (BOOL)play {
    if (_playing || !_samples) return NO;
    _playing = 1; _stopping = 0;
    [self retain];   /* while it plays (released when it ends) */
    [NSThread detachNewThreadSelector:@selector(_mwPlay) toTarget:self withObject:nil];
    return YES;
}
- (BOOL)stop { if (!_playing) return NO; _stopping = 1; return YES; }
- (BOOL)pause { if (!_playing) return NO; _stopping = 2; while (_playing) usleep(1000); return YES; }
- (BOOL)resume { return _pos ? [self play] : NO; }
- (BOOL)setName:(NSString *)n { [_name release]; _name = [n copy]; return YES; }
@end

/* Detached toolbar model; window toolbar presentation remains out of scope. */
NSToolbarItemIdentifier const NSToolbarSpaceItemIdentifier=@"NSToolbarSpaceItem";
NSToolbarItemIdentifier const NSToolbarSeparatorItemIdentifier=@"NSToolbarSeparatorItem";
NSNotificationName const NSToolbarWillAddItemNotification=@"NSToolbarWillAddItemNotification";
NSNotificationName const NSToolbarDidRemoveItemNotification=@"NSToolbarDidRemoveItemNotification";
static BOOL mw_toolbar_builtin(NSString *identifier) {
    return [identifier isEqual:NSToolbarSpaceItemIdentifier]||[identifier isEqual:NSToolbarFlexibleSpaceItemIdentifier]||
           [identifier isEqual:NSToolbarSeparatorItemIdentifier];
}
@interface NSToolbarItem (MWToolbarOwnership)
- (void)_mwSetToolbar:(NSToolbar *)toolbar;
@end
@implementation NSToolbarItem { NSToolbar *_toolbar; }
- (instancetype)initWithItemIdentifier:(NSString *)i { if ((self = [super init])) { _itemIdentifier = [i copy]; _enabled = YES; _autovalidates=YES; } return self; }
- (void)dealloc { [_itemIdentifier release]; [_label release]; [_paletteLabel release]; [_toolTip release]; [_image release]; [_view release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSToolbar *)toolbar { return _toolbar; }
- (void)_mwSetToolbar:(NSToolbar *)toolbar { _toolbar=toolbar; }
- (BOOL)allowsDuplicatesInToolbar {return mw_toolbar_builtin(_itemIdentifier);}
- (void)validate {
    if(self.view || mw_toolbar_builtin(self.itemIdentifier))return;
    SEL a=self.action;id target=self.target;
    if(!a){self.enabled=NO;return;}
    if(target && ![target respondsToSelector:a])target=nil;
    else if(!target && a)target=[NSApp targetForAction:a to:nil from:self];
    if(!a||!target){self.enabled=NO;return;}
    if([target respondsToSelector:@selector(validateToolbarItem:)])self.enabled=[target validateToolbarItem:self];
    else if([target respondsToSelector:@selector(validateUserInterfaceItem:)])self.enabled=[target validateUserInterfaceItem:self];
    else self.enabled=YES;
}
@end
/* Selection is ordinary model state, separate from any native toolbar presentation. */
static NSInteger mw_toolbar_group_remap(NSArray *old, NSArray *next, NSInteger index) {
    if (index < 0 || (NSUInteger)index >= old.count) return -1;
    id item = old[(NSUInteger)index];
    // Preserve the occurrence when the same object appears in several slots.
    NSUInteger occurrence = 0;
    for (NSInteger i = 0; i < index; i++) if (old[(NSUInteger)i] == item) occurrence++;
    for (NSUInteger i = 0; i < next.count; i++) if (next[i] == item) {
        if (!occurrence) return (NSInteger)i;
        occurrence--;
    }
    return -1;
}
@implementation NSToolbarItemGroup { NSMutableArray<NSNumber *> *_selectedIndexes; NSInteger _selectedIndex; }
- (instancetype)init { return [self initWithItemIdentifier:@""]; }
- (instancetype)initWithItemIdentifier:(NSString *)identifier {
    if ((self = [super initWithItemIdentifier:identifier])) {
        _subitems = [@[] retain]; _selectedIndexes = [NSMutableArray new];
        _selectedIndex = -1;
        _selectionMode = NSToolbarItemGroupSelectionModeSelectOne;
    }
    return self;
}
- (void)dealloc { [_subitems release]; [_selectedIndexes release]; [super dealloc]; }
- (void)_mwUpdateGroupSelection {
    NSNumber *last = _selectedIndexes.lastObject;
    _selectedIndex = last ? last.integerValue : -1;
}
- (void)setSubitems:(NSArray<NSToolbarItem *> *)items {
    if (items && ![items isKindOfClass:[NSArray class]]) {
        [NSException raise:NSInvalidArgumentException format:@"Toolbar subitems require an array"]; return;
    }
    for (id item in items) if (![item isKindOfClass:[NSToolbarItem class]] || item == self) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid toolbar subitem"]; return;
    }
    NSArray *next = [items ?: @[] copy];
    NSMutableArray *nextSelected = [NSMutableArray new];
    for (NSNumber *number in _selectedIndexes) {
        NSInteger index = mw_toolbar_group_remap(_subitems, next, number.integerValue);
        if (index >= 0 && ![nextSelected containsObject:@(index)]) [nextSelected addObject:@(index)];
    }
    NSInteger recent = mw_toolbar_group_remap(_subitems, next, _selectedIndex);
    [_subitems release]; _subitems = next;
    [_selectedIndexes release]; _selectedIndexes = nextSelected;
    if (_selectionMode == NSToolbarItemGroupSelectionModeMomentary) _selectedIndex = recent;
    else [self _mwUpdateGroupSelection];
}
- (void)setSelectionMode:(NSToolbarItemGroupSelectionMode)mode {
    if (mode < NSToolbarItemGroupSelectionModeSelectOne ||
        mode > NSToolbarItemGroupSelectionModeMomentary || mode == _selectionMode) return;
    NSToolbarItemGroupSelectionMode previous = _selectionMode;
    _selectionMode = mode;
    if (mode == NSToolbarItemGroupSelectionModeMomentary) {
        // Retain the latest index but no persistent highlighted membership.
        [_selectedIndexes removeAllObjects];
    } else {
        if (previous == NSToolbarItemGroupSelectionModeMomentary) [_selectedIndexes removeAllObjects];
        if (mode == NSToolbarItemGroupSelectionModeSelectOne && _selectedIndexes.count > 1) {
            NSNumber *last = [[_selectedIndexes lastObject] retain];
            [_selectedIndexes removeAllObjects]; [_selectedIndexes addObject:last]; [last release];
        }
        [self _mwUpdateGroupSelection];
    }
}
- (NSInteger)selectedIndex { return _selectedIndex; }
- (void)setSelectedIndex:(NSInteger)index {
    if (index == -1) { [_selectedIndexes removeAllObjects]; _selectedIndex = -1; return; }
    [self setSelected:YES atIndex:index];
}
- (void)setSelected:(BOOL)selected atIndex:(NSInteger)index {
    if (index < 0 || (NSUInteger)index >= _subitems.count) return;
    if (_selectionMode == NSToolbarItemGroupSelectionModeMomentary) {
        if (selected) _selectedIndex = index;
        else if (_selectedIndex == index) _selectedIndex = -1;
        return;
    }
    NSNumber *number = @(index);
    if (selected && _selectionMode == NSToolbarItemGroupSelectionModeSelectOne)
        [_selectedIndexes removeAllObjects];
    [_selectedIndexes removeObject:number];
    if (selected) [_selectedIndexes addObject:number];
    [self _mwUpdateGroupSelection];
}
- (BOOL)isSelectedAtIndex:(NSInteger)index {
    return index >= 0 && (NSUInteger)index < _subitems.count &&
        [_selectedIndexes containsObject:@(index)];
}
@end
@implementation NSToolbar { NSMutableArray *_items; BOOL _mwChangingItems; }
- (instancetype)initWithIdentifier:(NSString *)i { if ((self = [super init])) { _identifier = [i copy]; _visible = YES; _items = [[NSMutableArray alloc] init]; } return self; }
- (instancetype)init { return [self initWithIdentifier:@""]; }
- (void)dealloc {
    if(_delegate) {
        [[NSNotificationCenter defaultCenter] removeObserver:_delegate name:NSToolbarWillAddItemNotification object:self];
        [[NSNotificationCenter defaultCenter] removeObserver:_delegate name:NSToolbarDidRemoveItemNotification object:self];
    }
    for(NSToolbarItem *item in _items)if(item.toolbar==self)[item _mwSetToolbar:nil];
    [_identifier release]; [_items release]; [_selectedItemIdentifier release]; [super dealloc];
}
- (NSToolbarItem *)_mwItemWithIdentifier:(NSString *)identifier {
    for(NSToolbarItem *item in _items)if([item.itemIdentifier isEqual:identifier])return item;
    return nil;
}
- (void)setDelegate:(id<NSToolbarDelegate>)d {
    if(d==_delegate || _mwChangingItems)return;
    NSNotificationCenter *nc=[NSNotificationCenter defaultCenter];
    if(_delegate) {
        [nc removeObserver:_delegate name:NSToolbarWillAddItemNotification object:self];
        [nc removeObserver:_delegate name:NSToolbarDidRemoveItemNotification object:self];
    }
    for(NSToolbarItem *item in _items)if(item.toolbar==self)[item _mwSetToolbar:nil];
    [_items removeAllObjects];[_selectedItemIdentifier release];_selectedItemIdentifier=nil;
    _delegate=d;
    if([d respondsToSelector:@selector(toolbarWillAddItem:)])
        [nc addObserver:d selector:@selector(toolbarWillAddItem:) name:NSToolbarWillAddItemNotification object:self];
    if([d respondsToSelector:@selector(toolbarDidRemoveItem:)])
        [nc addObserver:d selector:@selector(toolbarDidRemoveItem:) name:NSToolbarDidRemoveItemNotification object:self];
    if([d respondsToSelector:@selector(toolbarDefaultItemIdentifiers:)])
        for(NSString *identifier in [[[d toolbarDefaultItemIdentifiers:self] copy] autorelease])
            [self insertItemWithItemIdentifier:identifier atIndex:(NSInteger)_items.count];
}
- (NSArray *)items { return [[_items copy] autorelease]; }
- (NSArray *)visibleItems { return self.visible?[self items]:@[]; }
- (void)setSelectedItemIdentifier:(NSToolbarItemIdentifier)identifier {
    if(identifier&&![self _mwItemWithIdentifier:identifier])return;
    if(identifier&&[_delegate respondsToSelector:@selector(toolbarSelectableItemIdentifiers:)]&&
        ![[_delegate toolbarSelectableItemIdentifiers:self] containsObject:identifier])return;
    if(_selectedItemIdentifier==identifier||[_selectedItemIdentifier isEqual:identifier])return;
    NSString *next=[identifier copy];[_selectedItemIdentifier release];_selectedItemIdentifier=next;
}
- (void)insertItemWithItemIdentifier:(NSString *)identifier atIndex:(NSInteger)index {
    if(_mwChangingItems)return;
    if(!identifier||index<0||(NSUInteger)index>_items.count) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid toolbar item or index"];return;
    }
    NSToolbarItem *existing=[self _mwItemWithIdentifier:identifier];
    if(existing&&!existing.allowsDuplicatesInToolbar) {
        [NSException raise:NSInvalidArgumentException format:@"Duplicate toolbar item"];return;
    }
    [self retain];_mwChangingItems=YES;
    @try {
        NSToolbarItem *item=nil;
        if(mw_toolbar_builtin(identifier))item=[[[NSToolbarItem alloc]initWithItemIdentifier:identifier]autorelease];
        else if([_delegate respondsToSelector:@selector(toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:)])
            item=[_delegate toolbar:self itemForItemIdentifier:identifier willBeInsertedIntoToolbar:YES];
        if(!item)return;
        if(![item.itemIdentifier isEqual:identifier]||item.toolbar) {
            [NSException raise:NSInvalidArgumentException format:@"Toolbar item identifier/ownership mismatch"];return;
        }
        [item retain];
        @try {
            [[NSNotificationCenter defaultCenter] postNotificationName:NSToolbarWillAddItemNotification object:self userInfo:@{@"item":item}];
            [_items insertObject:item atIndex:(NSUInteger)index];[item _mwSetToolbar:self];
        } @finally { [item release]; }
    } @finally { _mwChangingItems=NO;[self release]; }
}
- (void)removeItemAtIndex:(NSInteger)index {
    if(_mwChangingItems || index<0 || (NSUInteger)index>=_items.count)return;
    NSToolbarItem *item=[_items[(NSUInteger)index] retain];[self retain];_mwChangingItems=YES;
    @try {
        [_items removeObjectAtIndex:(NSUInteger)index];[item _mwSetToolbar:nil];
        if([_selectedItemIdentifier isEqual:item.itemIdentifier]&&![self _mwItemWithIdentifier:_selectedItemIdentifier])
            self.selectedItemIdentifier=nil;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSToolbarDidRemoveItemNotification object:self userInfo:@{@"item":item}];
    } @finally { _mwChangingItems=NO;[item release];[self release]; }
}
- (void)validateVisibleItems {
    for(NSToolbarItem *item in self.visibleItems)if(item.toolbar==self && item.autovalidates)[item validate];
}
@end

/* NSDatePicker: detached date/range model and the existing text presentation.
 * Graphical calendars, editing and overlays are not approximated here. */
#include "date_picker_model.h"
@implementation NSDatePickerCell {NSTimeInterval _mwExtent;}
- (instancetype)init {
    if((self=[super init])){
        _datePickerStyle=NSTextFieldAndStepperDatePickerStyle;
        _datePickerElements=NSYearMonthDayDatePickerElementFlag;
        [super setObjectValue:[NSDate date]];
    }
    return self;
}
- (void)dealloc {
    [_minDate release];[_maxDate release];[_calendar release];[_locale release];[_timeZone release];
    [_textColor release];[_backgroundColor release];[super dealloc];
}
- (void)_mwDateChanged {[self.controlView invalidateIntrinsicContentSize];[self.controlView setNeedsDisplay:YES];}
- (NSDate *)dateValue {return [super objectValue];}
- (void)setDateValue:(NSDate *)d {
    if(![d isKindOfClass:[NSDate class]]||!isfinite(d.timeIntervalSinceReferenceDate))return;
    MWDatePickerRange r=mw_date_picker_bound(d.timeIntervalSinceReferenceDate,_mwExtent,_minDate!=nil,_minDate.timeIntervalSinceReferenceDate,
                                              _maxDate!=nil,_maxDate.timeIntervalSinceReferenceDate);
    NSDate *bounded=r.start==d.timeIntervalSinceReferenceDate?d:[NSDate dateWithTimeIntervalSinceReferenceDate:r.start];
    _mwExtent=r.extent;[super setObjectValue:[[bounded copy]autorelease]];[self _mwDateChanged];
}
- (void)setObjectValue:(id)value {if([value isKindOfClass:[NSDate class]])self.dateValue=value;}
- (void)setMinDate:(NSDate *)d {
    if(d&&(![d isKindOfClass:[NSDate class]]||!isfinite(d.timeIntervalSinceReferenceDate)))return;
    if(d&&_maxDate&&[d compare:_maxDate]==NSOrderedDescending) {
        [NSException raise:NSInvalidArgumentException format:@"Date picker minimum exceeds maximum"];return;
    }
    NSDate *next=[d copy];[_minDate release];_minDate=next;self.dateValue=self.dateValue;
}
- (void)setMaxDate:(NSDate *)d {
    if(d&&(![d isKindOfClass:[NSDate class]]||!isfinite(d.timeIntervalSinceReferenceDate)))return;
    if(d&&_minDate&&[d compare:_minDate]==NSOrderedAscending) {
        [NSException raise:NSInvalidArgumentException format:@"Date picker maximum precedes minimum"];return;
    }
    NSDate *next=[d copy];[_maxDate release];_maxDate=next;self.dateValue=self.dateValue;
}
- (NSTimeInterval)timeInterval {return _datePickerMode==NSRangeDateMode?_mwExtent:0;}
- (void)setTimeInterval:(NSTimeInterval)v {
    _mwExtent=isfinite(v)&&v>=0?v:0;self.dateValue=self.dateValue;
}
- (void)setDatePickerMode:(NSDatePickerMode)v {
    if(v!=NSSingleDateMode&&v!=NSRangeDateMode)return;
    _datePickerMode=v;self.dateValue=self.dateValue;
}
- (void)setDatePickerStyle:(NSDatePickerStyle)v {if(v<=NSTextFieldDatePickerStyle){_datePickerStyle=v;[self _mwDateChanged];}}
- (void)setDatePickerElements:(NSDatePickerElementFlags)v {_datePickerElements=v;[self _mwDateChanged];}
#define MW_DATE_COPY(Type,Name,Ivar) - (void)set##Name:(Type *)v {Type *next=[v copy];[Ivar release];Ivar=next;[self _mwDateChanged];}
MW_DATE_COPY(NSCalendar,Calendar,_calendar)
MW_DATE_COPY(NSLocale,Locale,_locale)
MW_DATE_COPY(NSTimeZone,TimeZone,_timeZone)
#undef MW_DATE_COPY
#define MW_DATE_RETAIN(Type,Name,Ivar) - (void)set##Name:(Type *)v {[v retain];[Ivar release];Ivar=v;[self _mwDateChanged];}
MW_DATE_RETAIN(NSColor,TextColor,_textColor)
MW_DATE_RETAIN(NSColor,BackgroundColor,_backgroundColor)
#undef MW_DATE_RETAIN
- (void)setDrawsBackground:(BOOL)v {_drawsBackground=v;[self _mwDateChanged];}
- (void)setBordered:(BOOL)v {[super setBordered:v];[self _mwDateChanged];}
- (void)setBezeled:(BOOL)v {[super setBezeled:v];[self _mwDateChanged];}
- (NSDateFormatter *)_mwDateDisplayFormatter {
    NSDateFormatter *f=[[[NSDateFormatter alloc]init]autorelease];
    if(_locale)f.locale=_locale;if(_calendar)f.calendar=_calendar;
    if(_timeZone)f.timeZone=_timeZone;else if(_calendar.timeZone)f.timeZone=_calendar.timeZone;
    MWDatePickerElements flags=mw_date_picker_elements(_datePickerElements);
    NSString *date=flags.date==MWDateDay?@"yyyyMMdd":flags.date==MWDateMonth?@"yyyyMM":@"";
    NSString *time=flags.time==MWTimeSecond?@"jjmmss":flags.time==MWTimeMinute?@"jjmm":@"";
    NSString *skeleton=[date stringByAppendingString:time];
    NSString *format=skeleton.length?[NSDateFormatter dateFormatFromTemplate:skeleton options:0 locale:f.locale]:@"";
    if(flags.era)format=format.length?[format stringByAppendingString:@" G"]:@"G";
    f.dateFormat=format?:@"";return f;
}
- (NSString *)stringValue {
    NSDateFormatter *f=[self _mwDateDisplayFormatter];
    NSString *start=[f stringFromDate:self.dateValue]?:@"";
    if(_datePickerMode!=NSRangeDateMode||_mwExtent<=0||!start.length)return start;
    NSString *end=[f stringFromDate:[self.dateValue dateByAddingTimeInterval:_mwExtent]];
    return end?[NSString stringWithFormat:@"%@ – %@",start,end]:start;
}
- (void)setStringValue:(NSString *)v {
    /* Accept a complete ordinary date string, not an interactive partial edit. */
    MWDatePickerElements flags=mw_date_picker_elements(_datePickerElements);
    if(_datePickerMode!=NSSingleDateMode||flags.date!=MWDateDay)return;
    NSDate *d=[[self _mwDateDisplayFormatter]dateFromString:v];if(d)self.dateValue=d;
}
- (id)copyWithZone:(NSZone *)zone {
    NSDatePickerCell *c=[super copyWithZone:zone];c.controlView=nil;
    c.minDate=_minDate;c.maxDate=_maxDate;c.dateValue=self.dateValue;
    c.datePickerMode=_datePickerMode;c.timeInterval=_mwExtent;c.datePickerStyle=_datePickerStyle;
    c.datePickerElements=_datePickerElements;c.calendar=_calendar;c.locale=_locale;c.timeZone=_timeZone;
    c.textColor=_textColor;c.backgroundColor=_backgroundColor;c.drawsBackground=_drawsBackground;
    c.bezeled=self.isBezeled;c.bordered=self.isBordered;c.presentsCalendarOverlay=_presentsCalendarOverlay;c.delegate=_delegate;
    return c;
}
- (NSSize)cellSizeForBounds:(NSRect)r {
    NSView *view=self.controlView;NSFont *font=[view isKindOfClass:[NSControl class]]?[(NSControl *)view font]:self.font;
    NSSize text=mw_text_size(self.stringValue,font?:[NSFont systemFontOfSize:13]);
    return NSMakeSize(fmin(fmax(120,ceil(text.width)+8),fmax(0,r.size.width)),fmin(22,fmax(0,r.size.height)));
}
- (void)drawWithFrame:(NSRect)r inView:(NSView *)view {
    if(NSIsEmptyRect(r))return;
    if(_drawsBackground){[(_backgroundColor?:[NSColor controlBackgroundColor]) setFill];NSRectFill(r);}
    if(self.isBezeled||self.isBordered){[[NSColor separatorColor]setStroke];NSFrameRect(r);}
    NSFont *font=[view isKindOfClass:[NSControl class]]?[(NSControl *)view font]:self.font;
    NSRect text=NSInsetRect(r,4,2);if(NSIsEmptyRect(text))return;
    mw_draw_text_in(self.stringValue,text,font?:[NSFont systemFontOfSize:13],
                    self.isEnabled?(_textColor?:[NSColor controlTextColor]):[NSColor disabledControlTextColor],
                    NSTextAlignmentLeft,NSLineBreakByTruncatingTail,NO,YES);
}
- (void)drawInteriorWithFrame:(NSRect)r inView:(NSView *)view {[self drawWithFrame:r inView:view];}
@end
@implementation NSDatePicker
+ (Class)cellClass {return [NSDatePickerCell class];}
- (instancetype)initWithFrame:(NSRect)r {
    if((self=[super initWithFrame:r])){
        NSDatePickerCell *c=[[[self class]cellClass]new];self.cell=c;[c release];
    }
    return self;
}
- (void)dealloc {if([super cell].controlView==self)[super cell].controlView=nil;[super dealloc];}
- (void)setCell:(NSCell *)cell {
    if(cell==[super cell])return;
    if(cell&&(![cell isKindOfClass:[NSDatePickerCell class]]||(cell.controlView&&cell.controlView!=self))){
        [NSException raise:NSInvalidArgumentException format:@"Date picker requires an unattached date picker cell"];return;
    }
    if([super cell].controlView==self)[super cell].controlView=nil;
    [super setCell:cell];cell.controlView=self;[self invalidateIntrinsicContentSize];self.needsDisplay=YES;
}
- (NSDatePickerCell *)_mwDateCell {
    if(![super cell]){NSDatePickerCell *c=[[[self class]cellClass]new];self.cell=c;[c release];}
    return (NSDatePickerCell *)[super cell];
}
#define MW_DATE_FWD(Type,Name,Getter) - (Type)Getter {return [self _mwDateCell].Getter;} - (void)set##Name:(Type)v {[[self _mwDateCell]set##Name:v];}
MW_DATE_FWD(NSDate *,DateValue,dateValue)
MW_DATE_FWD(NSDate *,MinDate,minDate)
MW_DATE_FWD(NSDate *,MaxDate,maxDate)
MW_DATE_FWD(NSTimeInterval,TimeInterval,timeInterval)
MW_DATE_FWD(NSDatePickerStyle,DatePickerStyle,datePickerStyle)
MW_DATE_FWD(NSDatePickerMode,DatePickerMode,datePickerMode)
MW_DATE_FWD(NSDatePickerElementFlags,DatePickerElements,datePickerElements)
MW_DATE_FWD(NSCalendar *,Calendar,calendar)
MW_DATE_FWD(NSLocale *,Locale,locale)
MW_DATE_FWD(NSTimeZone *,TimeZone,timeZone)
MW_DATE_FWD(NSColor *,TextColor,textColor)
MW_DATE_FWD(NSColor *,BackgroundColor,backgroundColor)
MW_DATE_FWD(BOOL,DrawsBackground,drawsBackground)
MW_DATE_FWD(BOOL,PresentsCalendarOverlay,presentsCalendarOverlay)
MW_DATE_FWD(BOOL,Bezeled,isBezeled)
MW_DATE_FWD(BOOL,Bordered,isBordered)
MW_DATE_FWD(id,Delegate,delegate)
MW_DATE_FWD(id,ObjectValue,objectValue)
MW_DATE_FWD(NSString *,StringValue,stringValue)
#undef MW_DATE_FWD
- (BOOL)isEnabled {return [self _mwDateCell].isEnabled;}
- (void)setEnabled:(BOOL)v {[super setEnabled:v];[self _mwDateCell].enabled=v;}
- (NSSize)intrinsicContentSize {return [[self _mwDateCell] cellSize];}
- (void)drawRect:(NSRect)r {[[self _mwDateCell]drawWithFrame:self.bounds inView:self];}
@end

/* WebKit 2 (WKWebView): like WebView, an empty view */
@interface WKUserContentController : NSObject @end
@implementation WKUserContentController - (void)addUserScript:(id)s {} - (void)removeAllUserScripts {} - (void)addScriptMessageHandler:(id)h name:(NSString *)n {} - (void)removeScriptMessageHandlerForName:(NSString *)n {} @end
@interface WKUserScript : NSObject @end
@implementation WKUserScript - (instancetype)initWithSource:(NSString *)s injectionTime:(NSInteger)t forMainFrameOnly:(BOOL)m { return [super init]; } @end
@interface WebPreferences : NSObject @end
@implementation WebPreferences
+ (instancetype)standardPreferences { static WebPreferences *p; if (!p) p = [[self alloc] init]; return p; }
- (void)setJavaScriptEnabled:(BOOL)f {} - (void)setPlugInsEnabled:(BOOL)f {} - (void)setJavaEnabled:(BOOL)f {} - (void)setAutosaves:(BOOL)f {}
- (void)setStandardFontFamily:(NSString *)f {} - (void)setDefaultFontSize:(int)s {} - (void)setJavaScriptCanOpenWindowsAutomatically:(BOOL)f {}
@end
@interface WKWebViewConfiguration : NSObject <NSCopying> @property(retain) WKUserContentController *userContentController; @property(retain) id preferences; @end
@implementation WKWebViewConfiguration
- (instancetype)init { if ((self = [super init])) _userContentController = [[WKUserContentController alloc] init]; return self; }
- (void)dealloc { [_userContentController release]; [_preferences release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
@end
@interface WKWebView : NSView @property(assign) id navigationDelegate, UIDelegate; @property(readonly) WKWebViewConfiguration *configuration; @end
@implementation WKWebView
- (instancetype)initWithFrame:(NSRect)r configuration:(WKWebViewConfiguration *)c { if ((self = [super initWithFrame:r])) _configuration = [c retain]; return self; }
- (void)dealloc { [_configuration release]; [super dealloc]; }
- (id)loadHTMLString:(NSString *)s baseURL:(NSURL *)u { return nil; }
- (id)loadRequest:(id)r { return nil; }
- (id)loadFileURL:(NSURL *)u allowingReadAccessToURL:(NSURL *)a { return nil; }
- (void)evaluateJavaScript:(NSString *)s completionHandler:(void (^)(id, NSError *))h { if (h) h(nil, [NSError errorWithDomain:@"WKErrorDomain" code:4 userInfo:nil]); }
- (void)setValue:(id)v forKey:(NSString *)k { if (![k isEqualToString:@"drawsBackground"]) [super setValue:v forKey:k]; }
- (BOOL)isLoading { return NO; } - (NSURL *)URL { return nil; } - (NSString *)title { return nil; }
- (void)drawRect:(NSRect)r { mw_draw_text_in(@"Web content is not available in scion.", self.bounds, [NSFont systemFontOfSize:12], [NSColor secondaryLabelColor], NSTextAlignmentCenter, NSLineBreakByWordWrapping, YES, YES); }
@end

/* NSUserInterfaceItemIdentification on view controllers */
@implementation NSViewController (MWIdentifier)
- (NSString *)identifier { return objc_getAssociatedObject(self, @selector(identifier)); }
- (void)setIdentifier:(NSString *)i { objc_setAssociatedObject(self, @selector(identifier), i, OBJC_ASSOCIATION_COPY_NONATOMIC); }
@end

/* Child view controller hierarchy (AppKit container view controllers) */
@implementation NSViewController (MWChildControllers)
- (void)transitionFromViewController:(NSViewController *)fromVC toViewController:(NSViewController *)toVC options:(NSUInteger)opts completionHandler:(void (^)(void))h {
    if (fromVC && toVC && fromVC != toVC) {
        NSView *container = fromVC.view.superview ?: self.view;
        toVC.view.frame = fromVC.view.frame;
        if (fromVC.view.superview) [container replaceSubview:fromVC.view with:toVC.view];
        else [container addSubview:toVC.view];
    }
    if (h) h();
}
@end
/* ======================================================================= drags within a window */
@interface _MWDrag : NSObject <NSDraggingInfo> @property(assign) NSPoint draggingLocation, draggedImageLocation; @property NSDragOperation draggingSourceOperationMask;
@property(retain) NSPasteboard *draggingPasteboard; @property(retain) id draggingSource; @property(retain) NSWindow *draggingDestinationWindow; @property(retain) NSImage *draggedImage; @property NSInteger draggingSequenceNumber; @end
@implementation _MWDrag
- (void)dealloc { [_draggingPasteboard release]; [_draggingSource release]; [_draggingDestinationWindow release]; [_draggedImage release]; [super dealloc]; }
@end
@interface NSObject (MWDragSource) - (NSUInteger)draggingSourceOperationMaskForLocal:(BOOL)l; - (void)draggedImage:(NSImage *)i beganAt:(NSPoint)p;
- (void)draggedImage:(NSImage *)i movedTo:(NSPoint)p; - (void)draggedImage:(NSImage *)i endedAt:(NSPoint)p operation:(NSDragOperation)o; @end
/* what takes the drag where it is: the deepest view registered for one of its types, else the window, or its delegate for it */
static id drag_target(NSWindow *w, _MWDrag *d) {
    NSPasteboard *pb = d.draggingPasteboard;
    for (NSView *v = [w.contentView hitTest:d.draggingLocation]; v; v = v.superview)
        if ([pb availableTypeFromArray:objc_getAssociatedObject(v, "mw_drag_types") ?: @[]]) return v;
    if (![pb availableTypeFromArray:objc_getAssociatedObject(w, "mw_drag_types") ?: @[]]) return nil;
    return [w respondsToSelector:@selector(performDragOperation:)] ? (id)w : (id)w.delegate;
}
static NSDragOperation drop_on(id over, _MWDrag *d, NSDragOperation op) {   /* the button is up */
    if (over && op) {
        BOOL ok = ![over respondsToSelector:@selector(prepareForDragOperation:)] || [over prepareForDragOperation:d];
        ok = ok && [over respondsToSelector:@selector(performDragOperation:)] && [over performDragOperation:d];
        if (!ok) return NSDragOperationNone;
        if ([over respondsToSelector:@selector(concludeDragOperation:)]) [over concludeDragOperation:d];
        return op;
    }
    if ([over respondsToSelector:@selector(draggingExited:)]) [over draggingExited:d];
    return op;
}
/* files dragged from the desktop */
@interface _MWFilePasteboard : _MWNamedPasteboard { @public NSArray *_paths; } @end
@implementation _MWFilePasteboard
- (instancetype)initWithPaths:(NSArray *)p {
    if ((self = [super init])) {
        _paths = [p copy];
        [self setString:[[NSURL fileURLWithPath:p[0]] absoluteString] forType:NSPasteboardTypeFileURL];
        [self setPropertyList:p forType:@"NSFilenamesPboardType"];
    }
    return self;
}
- (void)dealloc { [_paths release]; [super dealloc]; }
- (NSArray *)pasteboardItems {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *p in _paths) { NSPasteboardItem *i = [[[NSPasteboardItem alloc] init] autorelease]; [i setString:[[NSURL fileURLWithPath:p] absoluteString] forType:NSPasteboardTypeFileURL]; [a addObject:i]; }
    return a;
}
/* ponytail: the options (only files of these types) are not looked at */
- (NSArray *)readObjectsForClasses:(NSArray *)c options:(NSDictionary *)o {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *p in _paths) for (Class k in c) {
        id x = k == [NSURL class] ? [NSURL fileURLWithPath:p] : k == [NSString class] ? p : k == [NSPasteboardItem class] ? self.pasteboardItems[[_paths indexOfObject:p]]
             : k == [NSImage class] ? [[[NSImage alloc] initWithContentsOfFile:p] autorelease] : nil;
        if (x) { [a addObject:x]; break; }
    }
    return a;
}
- (BOOL)canReadObjectForClasses:(NSArray *)c options:(NSDictionary *)o { return [self readObjectsForClasses:c options:o].count > 0; }
@end
/* UI_EV_DROP. ponytail: the app hears of the drag when the files are let go, so nothing lights up while they are over it. Where nothing
 * takes them they are opened, as when they are dropped on the app's icon in the Dock, which there is not here */
void mw_drop_event(NSWindow *w, NSPoint at) {
    char *s = (char *)(uintptr_t)ui(UI_DROPPED, 0, 0, 0, 0, 0);
    if (!s) return;
    NSMutableArray *paths = [NSMutableArray array];
    for (NSString *p in [[NSString stringWithUTF8String:s] componentsSeparatedByString:@"\n"]) if (p.length) [paths addObject:p];
    ui(UI_FREE, (uint64_t)(uintptr_t)s, 0, 0, 0, 0);
    if (!paths.count) return;
    static NSInteger number = 1 << 20;
    _MWDrag *d = [[[_MWDrag alloc] init] autorelease];
    d.draggingPasteboard = [[[_MWFilePasteboard alloc] initWithPaths:paths] autorelease]; d.draggingDestinationWindow = w; d.draggingSequenceNumber = ++number;
    d.draggingLocation = d.draggedImageLocation = at; d.draggingSourceOperationMask = NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
    id over = [[drag_target(w, d) retain] autorelease];
    if (!over) { mw_open_files(paths); return; }
    NSDragOperation op = [over respondsToSelector:@selector(draggingEntered:)] ? [over draggingEntered:d] : NSDragOperationCopy;
    if ([over respondsToSelector:@selector(draggingUpdated:)]) op = [over draggingUpdated:d];
    drop_on(over, d, op & d.draggingSourceOperationMask);
    if ([over respondsToSelector:@selector(draggingEnded:)]) [over draggingEnded:d];
}
/* ponytail: only views of the source's own window are targets, and the image does not follow the pointer */
@implementation NSView (MWDragging)
- (void)dragImage:(NSImage *)i at:(NSPoint)p offset:(NSSize)o event:(NSEvent *)e pasteboard:(NSPasteboard *)pb source:(id)s slideBack:(BOOL)b {
    NSWindow *w = [[self.window retain] autorelease];
    if (!w) return;
    static NSInteger number;
    _MWDrag *d = [[[_MWDrag alloc] init] autorelease];
    d.draggingPasteboard = pb; d.draggingSource = s; d.draggingDestinationWindow = w; d.draggedImage = i; d.draggingSequenceNumber = ++number;
    d.draggingSourceOperationMask = [s respondsToSelector:@selector(draggingSourceOperationMaskForLocal:)] ? [s draggingSourceOperationMaskForLocal:YES] : NSDragOperationEvery;
    NSPoint at = [self convertPoint:p toView:nil], from = e.locationInWindow;
    if ([s respondsToSelector:@selector(draggedImage:beganAt:)]) [s draggedImage:i beganAt:[w convertPointToScreen:at]];
    NSView *over = nil;
    NSDragOperation op = NSDragOperationNone;
    for (BOOL up = NO; !up;) {
        void *pool = objc_autoreleasePoolPush();
        NSEvent *m = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode dequeue:YES];
        up = !m || m.type == NSEventTypeLeftMouseUp;
        if (m) {
            NSPoint l = m.locationInWindow;
            d.draggingLocation = l; d.draggedImageLocation = NSMakePoint(at.x + l.x - from.x, at.y + l.y - from.y);
            if ([s respondsToSelector:@selector(draggedImage:movedTo:)]) [s draggedImage:i movedTo:[w convertPointToScreen:d.draggedImageLocation]];
        }
        NSView *v = m ? drag_target(w, d) : nil;
        if (v != over) {
            if ([over respondsToSelector:@selector(draggingExited:)]) [(id)over draggingExited:d];
            [over release]; over = [v retain];
            op = [over respondsToSelector:@selector(draggingEntered:)] ? [(id)over draggingEntered:d] : NSDragOperationNone;
        }
        if ([over respondsToSelector:@selector(draggingUpdated:)]) op = [(id)over draggingUpdated:d];
        objc_autoreleasePoolPop(pool);
    }
    op = drop_on(over, d, op & d.draggingSourceOperationMask);
    [over release];
    if ([s respondsToSelector:@selector(draggedImage:endedAt:operation:)]) [s draggedImage:i endedAt:[w convertPointToScreen:d.draggedImageLocation] operation:op];
}
@end
@implementation NSLayoutConstraint (MWAnimator) - (instancetype)animator { return self; } @end
/* -[NSImage setName:]: registers the image for +imageNamed: (ponytail: kept here, +imageNamed: does not consult it yet) */
@implementation NSImage (MWName)
- (BOOL)setName:(NSString *)n { objc_setAssociatedObject(self, @selector(name), n, OBJC_ASSOCIATION_COPY_NONATOMIC); return YES; }
- (NSString *)name { return objc_getAssociatedObject(self, @selector(name)); }
@end
