/* draw.m — AppKit drawing on top of cgdraw.m: NSGraphicsContext, NSBezierPath, NSRectFill & co, text (rendered by the
 * host with GDI, drawn as alpha masks), NSImage / NSBitmapImageRep (decoded and encoded by the host with WIC), SF Symbol
 * stand-ins, and the window compositor: every view of a window is drawn into one bitmap (drawRect:, layer background,
 * corners and border), which the host shows, or which is blended over the window's CAMetalLayer when it has one. */
#import "internal.h"
#import "bundledfont.h"
#import <QuartzCore/CAMetalLayer.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include "cgdashmodel.h"
#include "nsimage_geometry.h"
#include "nsmultipart_model.h"
#include "nsframe_model.h"
#include "nsgraphics_state.h"

/* ======================================================================= NSGraphicsContext */
/* A context wrapper must observe the saved/restored shared graphics state,
 * not its own stale property cache. Keep unsupported Highlight on the
 * established normal/source-over fallback. */
_Static_assert(NSCompositingOperationClear==0 && NSCompositingOperationXOR==10 &&
    NSCompositingOperationPlusDarker==11 && NSCompositingOperationHighlight==12 &&
    NSCompositingOperationPlusLighter==13 && NSCompositingOperationMultiply==14 &&
    NSCompositingOperationLuminosity==28,"AppKit blend mapping");
_Static_assert(kCGBlendModeNormal==0 && kCGBlendModeLuminosity==15 &&
    kCGBlendModeClear==16 && kCGBlendModeXOR==25 && kCGBlendModePlusDarker==26 &&
    kCGBlendModePlusLighter==27,"Quartz blend mapping");
CGBlendMode mw_blend_mode(NSCompositingOperation o) {
    return (CGBlendMode)mw_context_cg_blend(o<=NSCompositingOperationLuminosity?(unsigned)o:29);
}
__attribute__((visibility("hidden"))) bool _mwCGContextShouldAntialias(CGContextRef c);
__attribute__((visibility("hidden"))) CGBlendMode _mwCGContextBlendMode(CGContextRef c);
@implementation NSGraphicsContext { CGContextRef _cg; BOOL _flipped; id _keep; NSImageInterpolation _interp; NSCompositingOperation _op; }
static NSGraphicsContext *g_ctx;
static NSMutableArray *g_ctx_stack;
+ (NSGraphicsContext *)currentContext { return g_ctx; }
+ (void)setCurrentContext:(NSGraphicsContext *)c { [c retain]; [g_ctx release]; g_ctx = c; }
+ (NSGraphicsContext *)graphicsContextWithCGContext:(CGContextRef)c flipped:(BOOL)f {
    if (!c) return nil;
    NSGraphicsContext *g = [[[self alloc] init] autorelease];
    g->_cg = CGContextRetain(c); g->_flipped = f; g->_op = NSCompositingOperationSourceOver;
    return g;
}
+ (NSGraphicsContext *)graphicsContextWithBitmapImageRep:(NSBitmapImageRep *)b {
    CGContextRef c = [b _mwNewCGContext];
    NSGraphicsContext *g = [self graphicsContextWithCGContext:c flipped:NO];
    CGContextRelease(c);
    if (g) g->_keep = [b retain];
    return g;
}
+ (void)saveGraphicsState {
    if (!g_ctx_stack) g_ctx_stack = [[NSMutableArray alloc] init];
    [g_ctx_stack addObject:g_ctx ? (id)g_ctx : (id)[NSNull null]];
    [g_ctx saveGraphicsState];
}
+ (void)restoreGraphicsState {
    if (![g_ctx_stack count]) return;
    id c = [[g_ctx_stack lastObject] retain];
    [g_ctx_stack removeLastObject];
    [self setCurrentContext:c == [NSNull null] ? nil : c];
    [g_ctx restoreGraphicsState];
    [c release];
}
- (void)dealloc { CGContextRelease(_cg); [_keep release]; [super dealloc]; }
- (CGContextRef)CGContext { return _cg; }
- (void *)graphicsPort { return _cg; }
- (BOOL)isFlipped { return _flipped; }
- (BOOL)isDrawingToScreen { return _keep == nil; }
- (BOOL)shouldAntialias { return _cg ? _mwCGContextShouldAntialias(_cg) : YES; }
- (void)setShouldAntialias:(BOOL)f { CGContextSetShouldAntialias(_cg, f); }
- (NSImageInterpolation)imageInterpolation { return _cg ? (NSImageInterpolation)CGContextGetInterpolationQuality(_cg) : _interp; }
- (void)setImageInterpolation:(NSImageInterpolation)i { _interp = i; CGContextSetInterpolationQuality(_cg, (CGInterpolationQuality)i); }
- (NSCompositingOperation)compositingOperation { return _cg ? (NSCompositingOperation)mw_context_ns_composite(_mwCGContextBlendMode(_cg)) : _op; }
- (void)setCompositingOperation:(NSCompositingOperation)o {
    _op = o;
    CGContextSetBlendMode(_cg, mw_blend_mode(o));
}
- (void)saveGraphicsState { CGContextSaveGState(_cg); }
- (void)restoreGraphicsState { CGContextRestoreGState(_cg); }
- (void)flushGraphics { }
@end
CGContextRef mw_cg(void) { return [g_ctx CGContext]; }

/* Foundation's NSAffineTransformStruct has the same six CGFloat fields. */
@interface NSAffineTransform : NSObject
- (CGAffineTransform)transformStruct;
@end

/* ======================================================================= NSBezierPath (a CGPath in user space) */
__attribute__((visibility("hidden"))) size_t mw_appkit_path_count(CGPathRef p);
__attribute__((visibility("hidden"))) bool mw_appkit_path_element(CGPathRef p,size_t i,int *kind,CGPoint *points);
__attribute__((visibility("hidden"))) bool mw_appkit_path_set_element(CGMutablePathRef p,size_t i,const CGPoint *points);
__attribute__((visibility("hidden"))) CGMutablePathRef mw_appkit_path_flatten(CGPathRef p,double tolerance);
__attribute__((visibility("hidden"))) CGMutablePathRef mw_appkit_path_reverse(CGPathRef p);
@implementation NSBezierPath { CGMutablePathRef _p; NSWindingRule _rule; NSData *_dashPattern; CGFloat _dashPhase; }
static CGFloat g_default_width = 1;
+ (NSBezierPath *)bezierPath { return [[[self alloc] init] autorelease]; }
+ (NSBezierPath *)bezierPathWithRect:(NSRect)r { NSBezierPath *p = [self bezierPath]; [p appendBezierPathWithRect:r]; return p; }
+ (NSBezierPath *)bezierPathWithOvalInRect:(NSRect)r { NSBezierPath *p = [self bezierPath]; [p appendBezierPathWithOvalInRect:r]; return p; }
+ (NSBezierPath *)bezierPathWithRoundedRect:(NSRect)r xRadius:(CGFloat)x yRadius:(CGFloat)y { NSBezierPath *p = [self bezierPath]; [p appendBezierPathWithRoundedRect:r xRadius:x yRadius:y]; return p; }
+ (void)fillRect:(NSRect)r { CGContextFillRect(mw_cg(), r); }
+ (void)strokeRect:(NSRect)r { [[self bezierPathWithRect:r] stroke]; }
+ (void)strokeLineFromPoint:(NSPoint)a toPoint:(NSPoint)b { NSBezierPath *p = [self bezierPath]; [p moveToPoint:a]; [p lineToPoint:b]; [p stroke]; }
+ (void)clipRect:(NSRect)r { CGContextClipToRect(mw_cg(), r); }
+ (void)setDefaultLineWidth:(CGFloat)w { g_default_width = w; }
+ (CGFloat)defaultLineWidth { return g_default_width; }
- (instancetype)init { if ((self = [super init])) { _p = CGPathCreateMutable(); _lineWidth = g_default_width; _miterLimit = 10; _flatness = 0.6; } return self; }
- (void)dealloc { CGPathRelease(_p); [_dashPattern release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z {
    NSBezierPath *c = [[NSBezierPath alloc] init];
    CGPathAddPath(c->_p, NULL, _p);
    c.lineWidth = _lineWidth; c.miterLimit = _miterLimit; c.flatness = _flatness;
    c.lineJoinStyle = _lineJoinStyle; c.lineCapStyle = _lineCapStyle; c->_rule = _rule;
    c->_dashPattern=[_dashPattern retain]; c->_dashPhase=_dashPhase;
    return c;
}
- (CGPathRef)CGPath { return _p; }
- (NSWindingRule)windingRule { return _rule; }
- (void)setWindingRule:(NSWindingRule)r { _rule = r; }
- (NSRect)bounds { return CGPathIsEmpty(_p) ? NSZeroRect : CGPathGetPathBoundingBox(_p); }
- (NSRect)controlPointBounds { return CGPathIsEmpty(_p) ? NSZeroRect : CGPathGetBoundingBox(_p); }
- (BOOL)isEmpty { return CGPathIsEmpty(_p); }
- (NSInteger)elementCount { return (NSInteger)mw_appkit_path_count(_p); }
- (NSBezierPathElement)elementAtIndex:(NSInteger)index associatedPoints:(NSPointArray)points {
    int kind=0;
    if(index<0||!mw_appkit_path_element(_p,(size_t)index,&kind,points))
        [NSException raise:NSRangeException format:@"NSBezierPath element index out of bounds"];
    return (NSBezierPathElement)kind;
}
- (NSBezierPathElement)elementAtIndex:(NSInteger)index {
    return [self elementAtIndex:index associatedPoints:NULL];
}
- (void)setAssociatedPoints:(NSPointArray)points atIndex:(NSInteger)index {
    if(index<0||(size_t)index>=mw_appkit_path_count(_p)) {
        [NSException raise:NSRangeException format:@"NSBezierPath element index out of bounds"]; return;
    }
    if(!mw_appkit_path_set_element(_p,(size_t)index,points))
        [NSException raise:NSInvalidArgumentException format:@"NSBezierPath requires finite associated points"];
}
- (NSPoint)currentPoint { return CGPathGetCurrentPoint(_p); }
- (void)moveToPoint:(NSPoint)p { CGPathMoveToPoint(_p, NULL, p.x, p.y); }
- (void)lineToPoint:(NSPoint)p { CGPathAddLineToPoint(_p, NULL, p.x, p.y); }
- (void)curveToPoint:(NSPoint)p controlPoint1:(NSPoint)a controlPoint2:(NSPoint)b { CGPathAddCurveToPoint(_p, NULL, a.x, a.y, b.x, b.y, p.x, p.y); }
- (void)relativeMoveToPoint:(NSPoint)p { NSPoint c = self.currentPoint; [self moveToPoint:NSMakePoint(c.x + p.x, c.y + p.y)]; }
- (void)relativeCurveToPoint:(NSPoint)p controlPoint1:(NSPoint)a controlPoint2:(NSPoint)b {
    NSPoint c = self.currentPoint;
    [self curveToPoint:NSMakePoint(c.x + p.x, c.y + p.y) controlPoint1:NSMakePoint(c.x + a.x, c.y + a.y) controlPoint2:NSMakePoint(c.x + b.x, c.y + b.y)];
}
- (void)relativeLineToPoint:(NSPoint)p { NSPoint c = self.currentPoint; [self lineToPoint:NSMakePoint(c.x + p.x, c.y + p.y)]; }
- (void)closePath { CGPathCloseSubpath(_p); }
- (void)removeAllPoints { CGPathRelease(_p); _p = CGPathCreateMutable(); }
- (void)appendBezierPath:(NSBezierPath *)o { CGPathAddPath(_p, NULL, o->_p); }
- (void)appendBezierPathWithRect:(NSRect)r { CGPathAddRect(_p, NULL, r); }
- (void)appendBezierPathWithOvalInRect:(NSRect)r { CGPathAddEllipseInRect(_p, NULL, r); }
- (void)appendBezierPathWithRoundedRect:(NSRect)r xRadius:(CGFloat)x yRadius:(CGFloat)y { CGPathAddRoundedRect(_p, NULL, r, x, y); }
- (void)appendBezierPathWithArcWithCenter:(NSPoint)c radius:(CGFloat)r startAngle:(CGFloat)a endAngle:(CGFloat)b clockwise:(BOOL)cw {
    CGPathAddArc(_p, NULL, c.x, c.y, r, a * M_PI / 180, b * M_PI / 180, cw);
}
- (void)appendBezierPathWithArcWithCenter:(NSPoint)c radius:(CGFloat)r startAngle:(CGFloat)a endAngle:(CGFloat)b {
    [self appendBezierPathWithArcWithCenter:c radius:r startAngle:a endAngle:b clockwise:NO];
}
- (void)appendBezierPathWithArcFromPoint:(NSPoint)a toPoint:(NSPoint)b radius:(CGFloat)r { CGPathAddArcToPoint(_p, NULL, a.x, a.y, b.x, b.y, r); }
static void last_path_element(void *info, const CGPathElement *e) { *(CGPathElementType *)info = e->type; }
- (void)appendBezierPathWithPoints:(NSPointArray)pts count:(NSInteger)n {
    if (!pts || n <= 0) return;
    CGPathElementType last = kCGPathElementCloseSubpath;
    CGPathApply(_p, &last, last_path_element);
    NSInteger i = 0;
    // Start an empty/new subpath at the first point; an open subpath
    // instead connects its current point to the first point.
    if (CGPathIsEmpty(_p) || last == kCGPathElementCloseSubpath) {
        [self moveToPoint:pts[0]]; i = 1;
    }
    for (; i < n; ++i) [self lineToPoint:pts[i]];
}
- (void)setLineDash:(const CGFloat *)d count:(NSInteger)n phase:(CGFloat)p {
    if(n<0||(n>0&&((NSUInteger)n>SIZE_MAX/sizeof(CGFloat)||!isfinite(p)||!mw_dash_period(d,(size_t)n))))return;
    NSData *next=n?[[NSData alloc] initWithBytes:d length:(NSUInteger)n*sizeof(CGFloat)]:nil;
    if(n&&!next)return;
    [_dashPattern release]; _dashPattern=next; _dashPhase=n?p:0;
}
- (void)getLineDash:(CGFloat *)d count:(NSInteger *)n phase:(CGFloat *)p {
    NSUInteger bytes=[_dashPattern length];
    if(d&&bytes)memcpy(d,[_dashPattern bytes],bytes);
    if(n)*n=(NSInteger)(bytes/sizeof(CGFloat));
    if(p)*p=_dashPhase;
}
- (void)fill {
    CGContextRef c = mw_cg();
    CGContextBeginPath(c); CGContextAddPath(c, _p);
    if (_rule == NSWindingRuleEvenOdd) CGContextEOFillPath(c); else CGContextFillPath(c);
}
- (void)stroke {
    CGContextRef c = mw_cg();
    CGContextSaveGState(c);
    CGContextSetLineWidth(c, _lineWidth); CGContextSetLineCap(c, (CGLineCap)_lineCapStyle);
    CGContextSetLineJoin(c, (CGLineJoin)_lineJoinStyle); CGContextSetMiterLimit(c, _miterLimit);
    CGContextSetLineDash(c,_dashPhase,[_dashPattern bytes],[_dashPattern length]/sizeof(CGFloat));
    CGContextBeginPath(c); CGContextAddPath(c, _p); CGContextStrokePath(c);
    CGContextRestoreGState(c);
}
- (void)addClip {
    CGContextRef c = mw_cg();
    CGContextBeginPath(c); CGContextAddPath(c, _p);
    if (_rule == NSWindingRuleEvenOdd) CGContextEOClip(c); else CGContextClip(c);
}
- (void)setClip { CGContextResetClip(mw_cg()); [self addClip]; }
- (BOOL)containsPoint:(NSPoint)p { return CGPathContainsPoint(_p, NULL, p, _rule == NSWindingRuleEvenOdd); }
- (NSBezierPath *)mw_pathWithOwnedGeometry:(CGMutablePathRef)geometry {
    if(!geometry){[NSException raise:NSInternalInconsistencyException format:@"Could not derive Bezier path"];return nil;}
    NSBezierPath *out=[[[self class] alloc]init];
    if(!out){CGPathRelease(geometry);return nil;}
    CGPathRelease(out->_p);out->_p=geometry;
    out.lineWidth=_lineWidth;out.miterLimit=_miterLimit;out.flatness=_flatness;
    out.lineJoinStyle=_lineJoinStyle;out.lineCapStyle=_lineCapStyle;out->_rule=_rule;
    out->_dashPattern=[_dashPattern retain];out->_dashPhase=_dashPhase;
    return [out autorelease];
}
- (NSBezierPath *)bezierPathByFlatteningPath {
    return [self mw_pathWithOwnedGeometry:mw_appkit_path_flatten(_p,_flatness)];
}
- (NSBezierPath *)bezierPathByReversingPath {
    return [self mw_pathWithOwnedGeometry:mw_appkit_path_reverse(_p)];
}
- (void)transformUsingAffineTransform:(id)t {
    if (!t) return;
    CGAffineTransform transform = [(NSAffineTransform *)t transformStruct];
    CGMutablePathRef next = CGPathCreateMutable();
    if (!next) return;
    CGPathAddPath(next, &transform, _p);
    CGPathRelease(_p);
    _p = next;
}
@end

/* Immediate rectangle helpers use fill paint and do not consume the
 * current path. AppKit's no-operation variants explicitly use Copy. */
void NSRectFillUsingOperation(NSRect r, NSCompositingOperation op) {
    CGContextRef c=mw_cg();if(!c)return;
    if(op==NSCompositingOperationClear){CGContextClearRect(c,r);return;}
    CGContextSaveGState(c);CGContextSetBlendMode(c,mw_blend_mode(op));
    CGContextFillRect(c,r);CGContextRestoreGState(c);
}
void NSRectFill(NSRect r) { NSRectFillUsingOperation(r,NSCompositingOperationCopy); }
void NSRectFillListUsingOperation(const NSRect *r,NSInteger n,NSCompositingOperation op) {
    CGContextRef c=mw_cg();if(!c||!r||n<=0)return;
    CGContextSaveGState(c);CGContextSetBlendMode(c,mw_blend_mode(op));
    CGContextFillRects(c,r,(size_t)n);CGContextRestoreGState(c);
}
void NSRectFillList(const NSRect *r,NSInteger n) { NSRectFillListUsingOperation(r,n,NSCompositingOperationCopy); }
void NSFrameRectWithWidthUsingOperation(NSRect r,CGFloat w,NSCompositingOperation op) {
    MWImageRect strips[4];size_t n=mw_frame_strips((MWImageRect){r.origin.x,r.origin.y,r.size.width,r.size.height},w,strips);
    NSRect rects[4];for(size_t i=0;i<n;i++)rects[i]=NSMakeRect(strips[i].x,strips[i].y,strips[i].w,strips[i].h);
    NSRectFillListUsingOperation(rects,(NSInteger)n,op);
}
void NSFrameRectWithWidth(NSRect r,CGFloat w) { NSFrameRectWithWidthUsingOperation(r,w,NSCompositingOperationCopy); }
void NSFrameRect(NSRect r) { NSFrameRectWithWidth(r,1); }
void NSRectClip(NSRect r) { CGContextClipToRect(mw_cg(), r); }
void NSRectClipList(const NSRect *r, NSInteger n) { CGContextClipToRects(mw_cg(), r, (size_t)n); }
void NSEraseRect(NSRect r) { CGContextRef c = mw_cg(); CGContextSaveGState(c); CGContextSetGrayFillColor(c, 1, 1); CGContextFillRect(c, r); CGContextRestoreGState(c); }
void mw_fill_round(NSRect r, CGFloat radius, NSColor *col) {
    CGContextRef c = mw_cg();
    if (!c || !col) return;
    CGContextSaveGState(c);
    CGContextSetFillColorWithColor(c, col.CGColor);
    CGPathRef p = CGPathCreateWithRoundedRect(r, radius, radius, NULL);
    CGContextBeginPath(c); CGContextAddPath(c, p); CGContextFillPath(c);
    CGPathRelease(p);
    CGContextRestoreGState(c);
}
void mw_stroke_round(NSRect r, CGFloat radius, CGFloat width, NSColor *col) {
    CGContextRef c = mw_cg();
    if (!c || !col || width <= 0) return;
    CGContextSaveGState(c);
    CGContextSetStrokeColorWithColor(c, col.CGColor); CGContextSetLineWidth(c, width);
    CGPathRef p = CGPathCreateWithRoundedRect(NSInsetRect(r, width / 2, width / 2), fmax(0, radius - width / 2), fmax(0, radius - width / 2), NULL);
    CGContextBeginPath(c); CGContextAddPath(c, p); CGContextStrokePath(c);
    CGPathRelease(p);
    CGContextRestoreGState(c);
}

/* ======================================================================= text */
static uint32_t css_weight(NSFont *f) {
    CGFloat w = f.weight;
    return w <= -0.6 ? 200 : w <= -0.3 ? 300 : w < 0.2 ? 400 : w < 0.28 ? 500 : w < 0.35 ? 600 : w < 0.5 ? 700 : 800;
}
static NSFont *font_or_default(NSFont *f) { return f ? f : [NSFont systemFontOfSize:[NSFont systemFontSize]]; }
static MwText text_desc(NSFont *f, const char *utf8, CGFloat scale) {
    MwText t = {0};
    t.font = [f.fontName UTF8String]; t.text = utf8; t.size = (float)(f.pointSize * scale); t.weight = css_weight(f);
    t.flags = f.isFixedPitch ? UI_TEXT_MONO : 0;
    return t;
}
/* width, ascent, descent in points at the primary screen's scale (cached: layout asks for the same strings often) */
static pthread_mutex_t g_measure_mu = PTHREAD_MUTEX_INITIALIZER;
static NSMutableDictionary *g_measure_cache;
static uint64_t g_measure_gen;
void mw_draw_invalidate_measure_cache(void) {
    pthread_mutex_lock(&g_measure_mu);
    g_measure_gen++;
    [g_measure_cache removeAllObjects];
    pthread_mutex_unlock(&g_measure_mu);
}
static void measure(NSString *s, NSFont *f, CGFloat out[3]) {
    f = font_or_default(f);
    if(mw_bfont_enabled()){out[0]=mw_bfont_width(f,s);mw_bfont_metrics(f,&out[1],&out[2],NULL);return;}
    NSString *k = [NSString stringWithFormat:@"%@\x1f%g\x1f%u\x1f%@", f.fontName, f.pointSize, css_weight(f), s];
    pthread_mutex_lock(&g_measure_mu);
    uint64_t gen = g_measure_gen;
    NSArray *hit = [g_measure_cache[k] retain];
    pthread_mutex_unlock(&g_measure_mu);
    if (hit) { for (int i = 0; i < 3; i++) out[i] = [hit[i] doubleValue]; [hit release]; return; }
    CGFloat sc = mw_scale0();
    MwText t = text_desc(f, [s UTF8String], sc);
    if (ui(UI_TEXT, U(&t), 0, 0, 0, 0) != 1) { out[0] = [s length] * f.pointSize * 0.55; out[1] = f.pointSize * 0.95; out[2] = f.pointSize * 0.25; }
    else { out[0] = t.width / sc; out[1] = t.ascent / sc; out[2] = t.descent / sc; }
    NSArray *val = @[@(out[0]), @(out[1]), @(out[2])];
    pthread_mutex_lock(&g_measure_mu);
    if (g_measure_gen == gen) {
        if (!g_measure_cache) g_measure_cache = [[NSMutableDictionary alloc] init];
        else if ([g_measure_cache count] > 4000) [g_measure_cache removeAllObjects];
        g_measure_cache[k] = val;
    }
    pthread_mutex_unlock(&g_measure_mu);
}
static CGFloat width_of(NSString *s, NSFont *f) { CGFloat m[3]; measure(s, f, m); return m[0]; }
void mw_font_metrics(NSFont *f, CGFloat *ascent, CGFloat *descent) {
    CGFloat m[3]; measure(@"", f, m);
    if (ascent) *ascent = m[1];
    if (descent) *descent = m[2];
}
static CGFloat line_height(NSFont *f) { CGFloat a, d; mw_font_metrics(font_or_default(f), &a, &d); return a + d; }
static NSString *truncated(NSString *s, NSFont *f, CGFloat maxw) {
    if (width_of(s, f) <= maxw) return s;
    NSUInteger lo = 0, hi = [s length];
    while (lo < hi) { /* the longest prefix that fits with the ellipsis */
        NSUInteger mid = (lo + hi + 1) / 2;
        if (width_of([[s substringToIndex:mid] stringByAppendingString:@"…"], f) <= maxw) lo = mid; else hi = mid - 1;
    }
    return [[s substringToIndex:lo] stringByAppendingString:@"…"];
}
/* the lines a string breaks into: paragraphs at '\n', words wrapped greedily at maxw (> 0) */
static NSArray *text_lines(NSString *s, NSFont *f, CGFloat maxw, BOOL wrap, NSLineBreakMode lb) {
    NSMutableArray *out = [NSMutableArray array];
    BOOL trunc = lb == NSLineBreakByTruncatingTail || lb == NSLineBreakByTruncatingHead || lb == NSLineBreakByTruncatingMiddle;
    for (NSString *para in [s componentsSeparatedByString:@"\n"]) {
        if (!wrap || maxw <= 0 || trunc || lb == NSLineBreakByClipping) {
            [out addObject:trunc && maxw > 0 ? truncated(para, f, maxw) : para];
            continue;
        }
        NSString *line = nil;
        for (NSString *word in [para componentsSeparatedByString:@" "]) {
            NSString *cand = line ? [NSString stringWithFormat:@"%@ %@", line, word] : word;
            if (line && width_of(cand, f) > maxw) { [out addObject:line]; line = word; }
            else line = cand;
        }
        [out addObject:line ? line : @""];
    }
    return out;
}
NSSize mw_text_size_wrapped(NSString *s, NSFont *f, CGFloat maxw) {
    f = font_or_default(f);
    NSArray *lines = text_lines(s ? s : @"", f, maxw, maxw > 0, NSLineBreakByWordWrapping);
    CGFloat w = 0;
    for (NSString *l in lines) w = fmax(w, width_of(l, f));
    return NSMakeSize(ceil(w), ceil(line_height(f) * [lines count]));
}
NSSize mw_text_size(NSString *s, NSFont *f) { return mw_text_size_wrapped(s, f, 0); }
static void free_data(void *info, const void *data, size_t size) { free((void *)data); }
/* one line with its baseline's left end at p (user space), upright and on whole device pixels, in col (NULL: the
 * context's fill color) */
void mw_draw_text_line(CGContextRef c, NSString *s, NSFont *f, CGColorRef col, CGPoint p) {
    if (!c || ![s length]) return;
    if(mw_bfont_enabled()){mw_bfont_draw_text(font_or_default(f),c,s,col,p);return;}
    CGAffineTransform m = CGContextGetCTM(c);
    CGFloat sc = sqrt(fabs(m.a * m.d - m.b * m.c));
    if (sc <= 0) return;
    MwText t = text_desc(f, [s UTF8String], sc);
    if (ui(UI_TEXT, U(&t), 0, 0, 0, 0) != 1 || !t.w || !t.h) return;
    t.mask = malloc((size_t)t.w * t.h);
    ui(UI_TEXT, U(&t), 0, 0, 0, 0);
    CGPoint d = CGPointApplyAffineTransform(p, m);
    CGRect r = CGRectMake(round(d.x) - t.pad, round(d.y) - t.descent, t.w, t.h);
    CGDataProviderRef dp = CGDataProviderCreateWithData(NULL, t.mask, (size_t)t.w * t.h, free_data);
    CGImageRef img = CGImageCreate(t.w, t.h, 8, 8, t.w, NULL, kCGImageAlphaOnly, dp, NULL, false, 0);
    CGContextSaveGState(c);
    _mwCGContextSetCTM(c, CGAffineTransformIdentity);
    if (col) CGContextSetFillColorWithColor(c, col);
    CGContextDrawImage(c, r, img);
    CGContextRestoreGState(c);
    CGImageRelease(img); CGDataProviderRelease(dp);
}
static void draw_line(CGContextRef c, NSString *s, NSFont *f, NSColor *col, CGPoint p) { mw_draw_text_line(c, s, f, (col ? col : [NSColor blackColor]).CGColor, p); }
CGFloat mw_text_width(NSString *s, NSFont *f) { return width_of(s, font_or_default(f)); }
/* ---------------------------------------------------------------- glyphs (CoreText / CGContextShowGlyphs)
 * A glyph here is its UTF-16 character: fonts map characters to themselves. Each glyph's coverage mask is rendered once per
 * font, size and scale and drawn upright with the context's fill color at the text-space position (text matrix, then CTM). */
void *_mwCGContextFont(CGContextRef c); void _mwCGContextSetFont(CGContextRef c, void *f);
@interface _MWGlyph : NSObject { @public CGImageRef img; uint32_t w, h, pad; float descent; } @end
@implementation _MWGlyph - (void)dealloc { CGImageRelease(img); [super dealloc]; } @end
static _MWGlyph *glyph_mask(NSFont *f, unichar g, CGFloat sc) {
    static NSMutableDictionary *cache;
    NSString *k = [NSString stringWithFormat:@"%@\x1f%g\x1f%u", f.fontName, f.pointSize * sc, (unsigned)g];
    _MWGlyph *m = cache[k];
    if (m) return m;
    m = [[[_MWGlyph alloc] init] autorelease];
    char u8[8] = {0}; NSString *ch = [NSString stringWithCharacters:&g length:1];
    strncpy(u8, [ch UTF8String] ?: "", 7);
    MwText t = text_desc(f, u8, sc);
    if (g > ' ' && ui(UI_TEXT, U(&t), 0, 0, 0, 0) == 1 && t.w && t.h) {
        t.mask = malloc((size_t)t.w * t.h);
        ui(UI_TEXT, U(&t), 0, 0, 0, 0);
        CGDataProviderRef dp = CGDataProviderCreateWithData(NULL, t.mask, (size_t)t.w * t.h, free_data);
        m->img = CGImageCreate(t.w, t.h, 8, 8, t.w, NULL, kCGImageAlphaOnly, dp, NULL, false, 0);
        CGDataProviderRelease(dp);
        m->w = t.w; m->h = t.h; m->pad = t.pad; m->descent = t.descent;
    }
    if (!cache || [cache count] > 8000) { [cache release]; cache = [[NSMutableDictionary alloc] init]; }
    cache[k] = m;
    return m;
}
static void draw_glyphs(CGContextRef c, NSFont *f, const CGGlyph *gl, const CGPoint *pos, size_t n) {
    if (!c || !n) return;
    f = font_or_default(f);
    if(mw_bfont_enabled()){mw_bfont_draw(f,c,gl,pos,n);return;}
    CGAffineTransform tm = CGContextGetTextMatrix(c), m = CGAffineTransformConcat(tm, CGContextGetCTM(c));
    CGFloat sc = sqrt(fabs(m.a * m.d - m.b * m.c));
    if (sc <= 0) return;
    CGContextSaveGState(c);
    CGAffineTransform ctm = CGContextGetCTM(c);
    _mwCGContextSetCTM(c, CGAffineTransformIdentity);
    for (size_t i = 0; i < n; i++) {
        _MWGlyph *g = glyph_mask(f, gl[i], sc);
        if (!g->img) continue;
        CGPoint d = CGPointApplyAffineTransform(CGPointApplyAffineTransform(pos[i], tm), ctm);
        CGContextDrawImage(c, CGRectMake(round(d.x) - g->pad, round(d.y) - g->descent, g->w, g->h), g->img);
    }
    CGContextRestoreGState(c);
}
static CGFloat glyph_advance(NSFont *f, CGGlyph g) { if(mw_bfont_enabled())return mw_bfont_advance(font_or_default(f),g);return width_of([NSString stringWithCharacters:&g length:1], font_or_default(f)); }
@implementation NSFont (MWGlyphs)
- (void)getAdvancements:(NSSizeArray)adv forGlyphs:(const NSGlyph *)g count:(NSUInteger)n { for (NSUInteger i = 0; i < n; i++) adv[i] = NSMakeSize(glyph_advance(self, (CGGlyph)g[i]), 0); }
- (void)getAdvancements:(NSSizeArray)adv forCGGlyphs:(const CGGlyph *)g count:(NSUInteger)n { for (NSUInteger i = 0; i < n; i++) adv[i] = NSMakeSize(glyph_advance(self, g[i]), 0); }
- (NSSize)advancementForGlyph:(NSGlyph)g { return NSMakeSize(glyph_advance(self, (CGGlyph)g), 0); }
- (NSSize)advancementForCGGlyph:(CGGlyph)g { return NSMakeSize(glyph_advance(self, g), 0); }
- (NSRect)boundingRectForGlyph:(NSGlyph)g { if(mw_bfont_enabled())return mw_bfont_bounds(self,(CGGlyph)g);CGFloat a, d; mw_font_metrics(self, &a, &d); return NSMakeRect(0, -d, glyph_advance(self, (CGGlyph)g), a + d); }
- (NSRect)boundingRectForCGGlyph:(CGGlyph)g { return [self boundingRectForGlyph:g]; }
- (NSGlyph)glyphWithName:(NSString *)n {
    extern BOOL mw_ct_font_lookup_glyph_name(NSFont *,NSString *,CGGlyph *) __attribute__((visibility("hidden")));
    CGGlyph glyph=0;
    return mw_ct_font_lookup_glyph_name(self,n,&glyph)?(NSGlyph)glyph:(NSGlyph)-1;
}
- (void)set { _mwCGContextSetFont(mw_cg(), self); }
- (void)setInContext:(NSGraphicsContext *)c { _mwCGContextSetFont((CGContextRef)[c CGContext], self); }
@end
/* CoreText on NSFont (CTFontRef is toll-free bridged with NSFont, as on macOS); layout is in coretext.m */
CTFontRef CTFontCreateWithName(CFStringRef n, CGFloat size, const CGAffineTransform *m) {
    if (size <= 0) size = 12;
    NSFont *f = n ? [NSFont fontWithName:(NSString *)n size:size] : nil;
    if (!f) f = [(NSString *)n rangeOfString:@"Mono"].location != NSNotFound || [(NSString *)n rangeOfString:@"Menlo"].location != NSNotFound || [(NSString *)n rangeOfString:@"Courier"].location != NSNotFound
        ? [NSFont userFixedPitchFontOfSize:size] : [NSFont systemFontOfSize:size];
    return (CTFontRef)[f retain];
}
CTFontRef CTFontCreateWithFontDescriptor(CTFontDescriptorRef d, CGFloat size, const CGAffineTransform *m) { return (CTFontRef)[[NSFont fontWithDescriptor:(NSFontDescriptor *)d size:size] ?: [NSFont systemFontOfSize:size] retain]; }
CTFontRef CTFontCreateForString(CTFontRef f, CFStringRef s, CFRange r) { return (CTFontRef)[(NSFont *)f retain]; } /* every character is "in" every font */
CTFontRef CTFontCreateUIFontForLanguage(CTFontUIFontType type, CGFloat size, CFStringRef lang) {
    CGFloat s = size > 0 ? size : type == kCTFontUIFontSmallSystem || type == kCTFontUIFontSmallEmphasizedSystem || type == kCTFontUIFontToolTip ? 11
              : type == kCTFontUIFontMiniSystem || type == kCTFontUIFontMiniEmphasizedSystem ? 9 : 13;
    NSFont *f = type == kCTFontUIFontUserFixedPitch ? [NSFont userFixedPitchFontOfSize:s]
              : type == kCTFontUIFontEmphasizedSystem || type == kCTFontUIFontSmallEmphasizedSystem || type == kCTFontUIFontMiniEmphasizedSystem
                || type == kCTFontUIFontEmphasizedSystemDetail || type == kCTFontUIFontAlertHeader ? [NSFont boldSystemFontOfSize:s]
              : type == kCTFontUIFontUser ? [NSFont userFontOfSize:s] : [NSFont systemFontOfSize:s];
    return (CTFontRef)[f retain];
}
CFCharacterSetRef CTFontCopyCharacterSet(CTFontRef f) {
    if(mw_bfont_enabled())return mw_bfont_charset((NSFont*)f);
    NSMutableCharacterSet *cs = [[NSMutableCharacterSet alloc] init];
    [cs addCharactersInRange:NSMakeRange(0x20, 0xD800 - 0x20)]; [cs addCharactersInRange:NSMakeRange(0xE000, 0x10000 - 0xE000)];
    return (CFCharacterSetRef)cs;
}
bool CTFontGetGlyphsForCharacters(CTFontRef f, const UniChar ch[], CGGlyph g[], CFIndex n) {
    if(mw_bfont_enabled()){bool ok=true;for(CFIndex i=0;i<n;i++){uint32_t cp=ch[i];CFIndex first=i;
        if(cp>=0xd800&&cp<=0xdbff&&i+1<n&&ch[i+1]>=0xdc00&&ch[i+1]<=0xdfff){cp=0x10000+((cp-0xd800)<<10)+(ch[i+1]-0xdc00);g[++i]=0;}
        g[first]=mw_bfont_glyph((NSFont*)f,cp);if(!g[first])ok=false;}return ok;}
 for (CFIndex i = 0; i < n; i++) g[i] = ch[i]; return true; }
double CTFontGetAdvancesForGlyphs(CTFontRef f, CTFontOrientation orientation, const CGGlyph g[], CGSize *adv, CFIndex n) {
    double total = 0;
    for (CFIndex i = 0; i < n; i++) { CGFloat a = glyph_advance((NSFont *)f, g[i]); if (adv) adv[i] = CGSizeMake(a, 0); total += a; }
    return total;
}
CGRect CTFontGetBoundingRectsForGlyphs(CTFontRef f, CTFontOrientation o, const CGGlyph g[], CGRect *rects, CFIndex n) {
    CGRect all = CGRectNull;
    for (CFIndex i = 0; i < n; i++) { CGRect r = [(NSFont *)f boundingRectForGlyph:g[i]]; if (rects) rects[i] = r; all = CGRectUnion(all, r); }
    return all;
}
#include "coretext_optical_bounds.h"
CGRect CTFontGetOpticalBoundsForGlyphs(CTFontRef f,const CGGlyph glyphs[],CGRect *rects,CFIndex n,CFOptionFlags options) {
    if(!f||!glyphs||n<=0)return CGRectNull;
    /* Reserved options; the three bundled font faces have no optical
     * bounds table. Use actual font ascent/descent and glyph advances. */
    CGFloat a,d; mw_font_metrics((NSFont *)f,&a,&d);
    MWCTOpticalRect all={0};
    for(CFIndex i=0;i<n;i++){
        MWCTOpticalRect v=mw_ct_optical_rect(glyph_advance((NSFont *)f,glyphs[i]),a,d);
        if(rects)rects[i]=CGRectMake(v.x,v.y,v.w,v.h);
        all=i?mw_ct_optical_union(all,v):v;
    }
    return CGRectMake(all.x,all.y,all.w,all.h);
}
CGFloat CTFontGetAscent(CTFontRef f) { CGFloat a, d; mw_font_metrics((NSFont *)f, &a, &d); return a; }
CGFloat CTFontGetDescent(CTFontRef f) { CGFloat a, d; mw_font_metrics((NSFont *)f, &a, &d); return d; }
CGFloat CTFontGetLeading(CTFontRef f) { CGFloat l=0;if(mw_bfont_enabled())mw_bfont_metrics((NSFont*)f,NULL,NULL,&l);return l; }
CGFloat CTFontGetSize(CTFontRef f) { return [(NSFont *)f pointSize]; }
CGFloat CTFontGetCapHeight(CTFontRef f) { if(mw_bfont_enabled())return mw_bfont_cap_height((NSFont*)f);return [(NSFont *)f capHeight]; }
CGFloat CTFontGetXHeight(CTFontRef f) { if(mw_bfont_enabled())return mw_bfont_x_height((NSFont*)f);return [(NSFont *)f xHeight]; }
CGFloat CTFontGetUnderlinePosition(CTFontRef f) {
    CGFloat value=0;
    if (!f) return 0;
    if (mw_bfont_enabled() && mw_bfont_underline((NSFont *)f, NO, &value)) return value;
    return -CTFontGetDescent(f) / 2;
}
CGFloat CTFontGetUnderlineThickness(CTFontRef f) {
    CGFloat value=0;
    if (!f) return 0;
    if (mw_bfont_enabled() && mw_bfont_underline((NSFont *)f, YES, &value)) return value;
    return 1;
}
CFStringRef CTFontCopyPostScriptName(CTFontRef f) { return (CFStringRef)[[(NSFont *)f fontName] copy]; }
CFStringRef CTFontCopyFamilyName(CTFontRef f) { return (CFStringRef)[[(NSFont *)f familyName] copy]; }
CFStringRef CTFontCopyFullName(CTFontRef f) { return (CFStringRef)[[(NSFont *)f displayName] copy]; }
CFStringRef CTFontCopyDisplayName(CTFontRef f) { return (CFStringRef)[[(NSFont *)f displayName] copy]; }
void CTFontDrawGlyphs(CTFontRef f, const CGGlyph g[], const CGPoint pos[], size_t n, CGContextRef c) { draw_glyphs(c, (NSFont *)f, g, pos, n); }
void CGContextShowGlyphsAtPositions(CGContextRef c, const CGGlyph *g, const CGPoint *pos, size_t n) { draw_glyphs(c, _mwCGContextFont(c), g, pos, n); }
void CGContextShowGlyphsWithAdvances(CGContextRef c, const CGGlyph *g, const CGSize *adv, size_t n) {
    if (!c || !n) return;
    CGPoint *pos = malloc(n * sizeof *pos), p = CGPointZero;  /* text space, from the text position (the matrix's translation) */
    for (size_t i = 0; i < n; i++) { pos[i] = p; p.x += adv[i].width; p.y += adv[i].height; }
    draw_glyphs(c, _mwCGContextFont(c), g, pos, n);
    CGPoint end = CGPointApplyAffineTransform(p, CGContextGetTextMatrix(c));
    CGContextSetTextPosition(c, end.x, end.y);
    free(pos);
}
void CGContextShowGlyphs(CGContextRef c, const CGGlyph *g, size_t n) {
    CGSize *adv = malloc((n ? n : 1) * sizeof *adv);
    for (size_t i = 0; i < n; i++) adv[i] = CGSizeMake(glyph_advance(_mwCGContextFont(c), g[i]), 0);
    CGContextShowGlyphsWithAdvances(c, g, adv, n);
    free(adv);
}

void mw_draw_text_in(NSString *s, NSRect r, NSFont *f, NSColor *col, NSTextAlignment a, NSLineBreakMode lb, BOOL wrap, BOOL vcenter) {
    CGContextRef c = mw_cg();
    if (!c || ![s length]) return;
    f = font_or_default(f);
    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];
    NSArray *lines = text_lines(s, f, r.size.width, wrap, lb);
    CGFloat asc, desc; mw_font_metrics(f, &asc, &desc);
    CGFloat lh = asc + desc, block = lh * [lines count], top = vcenter ? (r.size.height - block) / 2 : 0;
    for (NSUInteger i = 0; i < [lines count]; i++) {
        NSString *l = lines[i];
        CGFloat w = width_of(l, f), x = r.origin.x;
        if (a == NSTextAlignmentCenter) x += (r.size.width - w) / 2;
        else if (a == NSTextAlignmentRight) x += r.size.width - w;
        CGFloat down = top + asc + lh * i; /* from the top of the rect to this baseline */
        draw_line(c, l, f, col, CGPointMake(x, flipped ? r.origin.y + down : NSMaxY(r) - down));
    }
}
typedef struct { NSFont *font; NSColor *color; NSParagraphStyle *style; } Attrs;
static Attrs attrs(NSDictionary *a) {
    Attrs t = {a[NSFontAttributeName], a[NSForegroundColorAttributeName], a[NSParagraphStyleAttributeName]};
    if (!t.font) t.font = [NSFont fontWithName:@"Helvetica" size:12];
    if (!t.color) t.color = [NSColor blackColor];
    return t;
}
static void draw_at(NSString *s, NSPoint p, NSDictionary *a) {
    Attrs t = attrs(a);
    NSSize sz = mw_text_size(s, t.font);
    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];
    NSRect r = NSMakeRect(p.x, flipped ? p.y : p.y, sz.width + 1, sz.height); /* the origin is the top-left (flipped) or bottom-left */
    mw_draw_text_in(s, r, t.font, t.color, t.style ? t.style.alignment : NSTextAlignmentLeft, NSLineBreakByClipping, NO, NO);
}
static void draw_in(NSString *s, NSRect r, NSDictionary *a) {
    Attrs t = attrs(a);
    NSLineBreakMode lb = t.style ? t.style.lineBreakMode : NSLineBreakByWordWrapping;
    mw_draw_text_in(s, r, t.font, t.color, t.style ? t.style.alignment : NSTextAlignmentLeft, lb, YES, NO);
}
static NSAttributedString *drawing_string(NSString *s,NSDictionary *a){
    return [[[NSAttributedString alloc]initWithString:s attributes:a] autorelease];
}
static NSRect bounding(NSString *s, NSSize size, NSStringDrawingOptions o, NSDictionary *a) {
    return mw_text_drawing_bounds(drawing_string(s,a),size,o);
}
@implementation NSString (AppKitDrawing)
- (NSSize)sizeWithAttributes:(NSDictionary *)a { return mw_text_size(self, attrs(a).font); }
- (void)drawAtPoint:(NSPoint)p withAttributes:(NSDictionary *)a { draw_at(self, p, a); }
- (void)drawInRect:(NSRect)r withAttributes:(NSDictionary *)a { draw_in(self, r, a); }
- (NSRect)boundingRectWithSize:(NSSize)s options:(NSStringDrawingOptions)o attributes:(NSDictionary *)a { return bounding(self, s, o, a); }
- (NSRect)boundingRectWithSize:(NSSize)s options:(NSStringDrawingOptions)o attributes:(NSDictionary *)a context:(id)c { return bounding(self, s, o, a); }
- (void)drawWithRect:(NSRect)r options:(NSStringDrawingOptions)o attributes:(NSDictionary *)a { mw_text_drawing_render(drawing_string(self,a),r,o); }
- (void)drawWithRect:(NSRect)r options:(NSStringDrawingOptions)o attributes:(NSDictionary *)a context:(id)c { mw_text_drawing_render(drawing_string(self,a),r,o); }
@end
/* attributed strings keep their runs: laid out by coretext.m */
@implementation NSAttributedString (AppKitDrawing)
- (NSSize)size { return mw_attr_size(self, 0); }
- (void)drawAtPoint:(NSPoint)p { NSSize z = mw_attr_size(self, 0); mw_attr_draw(self, NSMakeRect(p.x, p.y, z.width + 1, z.height), NO); }
- (void)drawInRect:(NSRect)r { mw_attr_draw(self, r, YES); }
static NSRect attr_bounding(NSAttributedString *s, NSSize size, NSStringDrawingOptions o) {
    return mw_text_drawing_bounds(s,size,o);
}
- (NSRect)boundingRectWithSize:(NSSize)s options:(NSStringDrawingOptions)o { return attr_bounding(self, s, o); }
- (NSRect)boundingRectWithSize:(NSSize)s options:(NSStringDrawingOptions)o context:(id)c { return attr_bounding(self, s, o); }
- (void)drawWithRect:(NSRect)r options:(NSStringDrawingOptions)o { mw_text_drawing_render(self,r,o); }
- (void)drawWithRect:(NSRect)r options:(NSStringDrawingOptions)o context:(id)c { mw_text_drawing_render(self,r,o); }
@end
/* ======================================================================= images */
NSString *const NSImageHintCTM = @"NSImageHintCTM";
NSString *const NSImageHintInterpolation = @"NSImageHintInterpolation";
NSString *const NSImageHintUserInterfaceLayoutDirection = @"NSImageHintUserInterfaceLayoutDirection";
NSString *const NSDeviceWhiteColorSpace = @"NSDeviceWhiteColorSpace";
NSString *const NSCalibratedWhiteColorSpace = @"NSCalibratedWhiteColorSpace";
@interface NSColorSpace (MWGray)
+ (NSColorSpace *)deviceGrayColorSpace;
+ (NSColorSpace *)genericGrayColorSpace;
@end
static NSSize image_pixels(NSSize size, NSGraphicsContext *context, NSDictionary *hints) {
    NSAffineTransform *hint = hints[NSImageHintCTM];
    CGAffineTransform m;
    if ([hint isKindOfClass:[NSAffineTransform class]]) m = hint.transformStruct;
    else if (context.CGContext) m = CGContextGetCTM(context.CGContext);
    else { CGFloat s = mw_scale0(); m = CGAffineTransformMakeScale(s, s); }
    /* Measure the transformed basis vectors, including flips and rotation.
     * Translation does not change the resolution of a representation. */
    CGFloat w = fabs(size.width) * sqrt(m.a * m.a + m.b * m.b);
    CGFloat h = fabs(size.height) * sqrt(m.c * m.c + m.d * m.d);
    if (!isfinite(w) || !isfinite(h) || !w || !h) return NSZeroSize;
    return NSMakeSize(ceil(w), ceil(h));
}
static void image_interpolation(CGContextRef c, NSDictionary *hints) {
    NSNumber *quality = hints[NSImageHintInterpolation];
    if ([quality isKindOfClass:[NSNumber class]] && quality.unsignedIntegerValue <= NSImageInterpolationMedium)
        CGContextSetInterpolationQuality(c, (CGInterpolationQuality)quality.unsignedIntegerValue);
}
/* Source dimensions are logical image points. Compute whole-image drawing
 * geometry and clip before rendering the chosen representation. */
static MWImageRect image_model_rect(NSRect r) {
    return (MWImageRect){r.origin.x,r.origin.y,r.size.width,r.size.height};
}
static NSRect image_ns_rect(MWImageRect r) { return NSMakeRect(r.x,r.y,r.w,r.h); }
static BOOL image_destination(CGContextRef c, NSRect *dst, NSRect src, NSSize size, BOOL flipped) {
    MWImageGeometry geometry;
    if(!mw_image_draw_geometry(&geometry,image_model_rect(*dst),image_model_rect(src),size.width,size.height,flipped))return NO;
    if(geometry.needsClip)CGContextClipToRect(c,image_ns_rect(geometry.clip));
    *dst=image_ns_rect(geometry.whole);return YES;
}
static BOOL image_point_destination(NSRect *dst,NSPoint point,NSRect src,NSSize size,BOOL legacyFlipped) {
    MWImageRect geometry;
    if(!mw_image_point_destination(&geometry,image_model_rect(src),size.width,size.height,point.x,point.y,legacyFlipped))return NO;
    *dst=image_ns_rect(geometry);return YES;
}
static void draw_image_hints(NSImage *image, NSRect rect, NSColor *tint, CGFloat alpha, BOOL respectFlipped, NSDictionary *hints);
@implementation NSImageRep
- (BOOL)draw { return NO; }
- (BOOL)drawInRect:(NSRect)r { return NO; }
- (BOOL)drawInRect:(NSRect)r fromRect:(NSRect)f operation:(NSCompositingOperation)o fraction:(CGFloat)a
    respectFlipped:(BOOL)rf hints:(NSDictionary *)h {
    CGContextRef c = mw_cg();
    if (!c || r.size.width <= 0 || r.size.height <= 0) return NO;
    CGContextSaveGState(c);
    CGContextSetBlendMode(c, mw_blend_mode(o));
    CGContextSetAlpha(c, a);
    image_interpolation(c, h);
    BOOL flipped = rf && [NSGraphicsContext currentContext].isFlipped;
    if(!image_destination(c,&r,f,self.size,flipped)){CGContextRestoreGState(c);return NO;}
    if (flipped) {
        CGContextTranslateCTM(c, r.origin.x, NSMaxY(r));
        CGContextScaleCTM(c, 1, -1);
        r.origin = NSZeroPoint;
    }
    BOOL ok = [self drawInRect:r];
    CGContextRestoreGState(c);
    return ok;
}
- (BOOL)drawAtPoint:(NSPoint)p { return [self drawInRect:NSMakeRect(p.x, p.y, self.size.width, self.size.height)]; }
- (BOOL)hasAlpha { return YES; }
- (NSInteger)bitsPerSample { return 8; }
@end
/* pixels: 8 bits per sample, RGBA (or RGB / gray), alpha premultiplied and last, like AppKit's default */
@implementation NSBitmapImageRep {
    unsigned char *_data; NSInteger _bpr, _bpp, _spp, _bps;
    BOOL _owns, _alpha; CGImageRef _cg; NSString *_spaceName;
    NSInteger _rawStorageWidth, _rawStorageHeight; BOOL _rawFormatSupported;
}
- (instancetype)initWithBitmapDataPlanes:(unsigned char **)planes pixelsWide:(NSInteger)w pixelsHigh:(NSInteger)h bitsPerSample:(NSInteger)bps
    samplesPerPixel:(NSInteger)spp hasAlpha:(BOOL)a isPlanar:(BOOL)p colorSpaceName:(NSString *)cs bytesPerRow:(NSInteger)bpr bitsPerPixel:(NSInteger)bpp {
    if (!(self = [super init])) return nil;
    if (w <= 0 || h <= 0 || p) { [self release]; return nil; }
    self.pixelsWide = w; self.pixelsHigh = h; self.size = NSMakeSize(w, h);
    // Raw sample access must use the original supplied/allocated bitmap extent,
    // not assume changing the public dimension metadata resizes its storage.
    _rawStorageWidth = w; _rawStorageHeight = h; _rawFormatSupported = YES;
    _spp = spp; _bps = bps ? bps : 8; _alpha = a; _bpp = bpp ? bpp : _bps * spp; _bpr = bpr ? bpr : (w * _bpp + 7) / 8;
    _spaceName = [(cs ?: (spp < 3 ? NSDeviceWhiteColorSpace : NSDeviceRGBColorSpace)) copy];
    if (planes && planes[0]) _data = planes[0];
    else { _data = calloc((size_t)(_bpr * h), 1); _owns = YES; }
    return self;
}
- (instancetype)initWithBitmapDataPlanes:(unsigned char **)planes pixelsWide:(NSInteger)w pixelsHigh:(NSInteger)h bitsPerSample:(NSInteger)bps
    samplesPerPixel:(NSInteger)spp hasAlpha:(BOOL)a isPlanar:(BOOL)p colorSpaceName:(NSString *)cs bitmapFormat:(NSBitmapFormat)f
    bytesPerRow:(NSInteger)bpr bitsPerPixel:(NSInteger)bpp {
    self = [self initWithBitmapDataPlanes:planes pixelsWide:w pixelsHigh:h bitsPerSample:bps samplesPerPixel:spp hasAlpha:a isPlanar:p colorSpaceName:cs bytesPerRow:bpr bitsPerPixel:bpp];
    // Other bitmap formats are not currently implemented by this class.
    // Do not advertise them through the new raw accessors merely because
    // the legacy initializer accepts the format argument.
    if (self && f != 0) _rawFormatSupported = NO;
    return self;
}
- (instancetype)_mwInitWidth:(size_t)w height:(size_t)h {
    return [self initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)w pixelsHigh:(NSInteger)h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                 isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
}
/* host pixels (BGRA premultiplied) -> RGBA premultiplied */
- (instancetype)_mwInitBGRA:(const uint8_t *)px width:(size_t)w height:(size_t)h {
    if (!(self = [self _mwInitWidth:w height:h])) return nil;
    for (size_t i = 0, n = w * h; i < n; i++) { _data[i * 4] = px[i * 4 + 2]; _data[i * 4 + 1] = px[i * 4 + 1]; _data[i * 4 + 2] = px[i * 4]; _data[i * 4 + 3] = px[i * 4 + 3]; }
    return self;
}
- (instancetype)initWithCGImage:(CGImageRef)i {
    if (!i || !(self = [self _mwInitWidth:CGImageGetWidth(i) height:CGImageGetHeight(i)])) { [self release]; return nil; }
    CGContextRef c = [self _mwNewCGContext];
    CGContextSetBlendMode(c, kCGBlendModeCopy);
    CGContextDrawImage(c, CGRectMake(0, 0, CGImageGetWidth(i), CGImageGetHeight(i)), i);
    CGContextRelease(c);
    return self;
}
- (instancetype)initWithData:(NSData *)d {
    MwImage img = {0};
    if (!d || ui(UI_IMAGE_DECODE, U([d bytes]), [d length], U(&img), 0, 0) != 1) { [self release]; return nil; }
    self = [self _mwInitBGRA:img.pixels width:img.w height:img.h];
    ui(UI_FREE, U(img.pixels), 0, 0, 0, 0);
    return self;
}
+ (instancetype)imageRepWithData:(NSData *)d { return [[[self alloc] initWithData:d] autorelease]; }
+ (NSArray *)imageRepsWithData:(NSData *)d { id r = [self imageRepWithData:d]; return r ? @[r] : @[]; }
+ (instancetype)imageRepWithContentsOfFile:(NSString *)f { return [self imageRepWithData:[NSData dataWithContentsOfFile:f]]; }
- (instancetype)initForIncrementalLoad { return [self _mwInitWidth:1 height:1]; }
- (void)dealloc { if (_owns) free(_data); CGImageRelease(_cg); [_spaceName release]; [super dealloc]; }
- (NSString *)colorSpaceName { return _spaceName; }
- (NSColorSpace *)colorSpace {
    if (_spp < 3) return [_spaceName isEqual:NSCalibratedWhiteColorSpace] ? [NSColorSpace genericGrayColorSpace] : [NSColorSpace deviceGrayColorSpace];
    return [_spaceName isEqual:NSCalibratedRGBColorSpace] ? [NSColorSpace genericRGBColorSpace] : [NSColorSpace deviceRGBColorSpace];
}
- (NSInteger)numberOfPlanes { return 1; }
- (NSInteger)bytesPerPlane { return _bpr * self.pixelsHigh; }
- (void)getBitmapDataPlanes:(unsigned char **)planes { if (planes) planes[0] = _data; }
- (unsigned char *)bitmapData { return _data; }
- (NSInteger)bytesPerRow { return _bpr; }
- (NSInteger)bitsPerPixel { return _bpp; }
- (NSInteger)samplesPerPixel { return _spp; }
- (NSInteger)bitsPerSample { return _bps; }
- (BOOL)hasAlpha { return _alpha; }
- (BOOL)isPlanar { return NO; }
- (NSBitmapFormat)bitmapFormat { return 0; }
- (uint32_t)_mwInfo { return _spp == 1 ? kCGImageAlphaNone : _alpha ? kCGImageAlphaPremultipliedLast : _bpp == 32 ? kCGImageAlphaNoneSkipLast : kCGImageAlphaNone; }
- (CGContextRef)_mwNewCGContext {
    CGColorSpaceRef cs = _spp < 3 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(_data, (size_t)self.pixelsWide, (size_t)self.pixelsHigh, (size_t)_bps, (size_t)_bpr, cs, [self _mwInfo]);
    CGColorSpaceRelease(cs);
    if (c && (self.size.width != self.pixelsWide || self.size.height != self.pixelsHigh)) /* points -> pixels */
        CGContextScaleCTM(c, self.pixelsWide / self.size.width, self.pixelsHigh / self.size.height);
    return c;
}
- (CGImageRef)CGImage { /* a snapshot of the pixels as they are now */
    CGImageRelease(_cg);
    NSData *d = [[NSData alloc] initWithBytes:_data length:(NSUInteger)(_bpr * self.pixelsHigh)];
    CGDataProviderRef p = CGDataProviderCreateWithCFData((CFTypeRef)d);
    CGColorSpaceRef cs = _spp < 3 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB();
    _cg = CGImageCreate((size_t)self.pixelsWide, (size_t)self.pixelsHigh, (size_t)_bps, (size_t)_bpp, (size_t)_bpr, cs, [self _mwInfo], p, NULL, true, 0);
    CGColorSpaceRelease(cs); CGDataProviderRelease(p); [d release];
    return _cg;
}
- (CGImageRef)CGImageForProposedRect:(NSRect *)r context:(NSGraphicsContext *)c hints:(NSDictionary *)h {
    /* The next -CGImage replaces _cg. The previous snapshot stays valid
     * through the caller's autorelease pool even after a second request. */
    CGImageRef image = [self CGImage];
    [(id)CGImageRetain(image) autorelease];
    return image;
}
// Raw pixel sample access for the existing byte-aligned 8-bit layouts.
// Coordinates count rows from the top. Alpha and color bytes are raw samples,
// including premultiplied color, rather than the unpremultiplied NSColor values.
- (unsigned char *)_mwRawPixelAtX:(NSInteger)x y:(NSInteger)y {
    if (x < 0 || y < 0 || x >= self.pixelsWide || y >= self.pixelsHigh ||
        x >= _rawStorageWidth || y >= _rawStorageHeight) {
        [NSException raise:NSRangeException format:@"Pixel (%ld,%ld) outside bitmap", (long)x, (long)y];
        return NULL;
    }
    BOOL layout = _bps == 8 && _rawFormatSupported && (
        (_spp == 1 && !_alpha && _bpp == 8) ||
        (_spp == 2 && _alpha && _bpp == 16) ||
        (_spp == 3 && !_alpha && (_bpp == 24 || _bpp == 32)) ||
        (_spp == 4 && _alpha && _bpp == 32));
    if (!layout || !_data || _bpr <= 0 || _rawStorageWidth <= 0 || _rawStorageHeight <= 0 ||
        _rawStorageWidth > _bpr / (_bpp / 8) || _rawStorageHeight > NSIntegerMax / _bpr) {
        [NSException raise:NSInvalidArgumentException format:@"Raw pixel access requires a supported 8-bit interleaved bitmap"];
        return NULL;
    }
    return _data + (NSUInteger)y * (NSUInteger)_bpr + (NSUInteger)x * (NSUInteger)(_bpp / 8);
}
- (void)getPixel:(NSUInteger [])p atX:(NSInteger)x y:(NSInteger)y {
    if (!p) { [NSException raise:NSInvalidArgumentException format:@"Missing pixel sample array"]; return; }
    const unsigned char *pixel = [self _mwRawPixelAtX:x y:y];
    if (!pixel) return;
    unsigned char values[4]; memcpy(values, pixel, (size_t)_spp);
    for (NSInteger i = 0; i < _spp; ++i) p[i] = values[i];
}
- (void)setPixel:(NSUInteger [])p atX:(NSInteger)x y:(NSInteger)y {
    if (!p) { [NSException raise:NSInvalidArgumentException format:@"Missing pixel sample array"]; return; }
    unsigned char *pixel = [self _mwRawPixelAtX:x y:y];
    if (!pixel) return;
    unsigned char values[4];
    for (NSInteger i = 0; i < _spp; ++i) {
        if (p[i] > UINT8_MAX) { [NSException raise:NSInvalidArgumentException format:@"8-bit pixel sample exceeds 255"]; return; }
        values[i] = (unsigned char)p[i];
    }
    // Validate every sample before writing; row padding and unused bytes in
    // a padded RGB pixel are not samples and remain untouched.
    memcpy(pixel, values, (size_t)_spp);
}
- (NSColor *)colorAtX:(NSInteger)x y:(NSInteger)y {
    if (x < 0 || y < 0 || x >= self.pixelsWide || y >= self.pixelsHigh || _bps != 8) return nil;
    const uint8_t *p = _data + y * _bpr + x * (_bpp / 8);
    if (_spp < 3) return [NSColor colorWithWhite:p[0] / 255.0 alpha:_alpha ? p[1] / 255.0 : 1];
    CGFloat a = _alpha ? p[3] / 255.0 : 1, k = a > 0 ? 1 / a : 0;
    return [NSColor colorWithRed:p[0] / 255.0 * k green:p[1] / 255.0 * k blue:p[2] / 255.0 * k alpha:a];
}
- (void)setColor:(NSColor *)c atX:(NSInteger)x y:(NSInteger)y {
    if (x < 0 || y < 0 || x >= self.pixelsWide || y >= self.pixelsHigh || _bps != 8 || _spp < 3) return;
    uint8_t *p = _data + y * _bpr + x * (_bpp / 8);
    CGFloat r, g, b, a; [c getRed:&r green:&g blue:&b alpha:&a];
    if (!_alpha) a = 1;
    p[0] = (uint8_t)lround(r * a * 255); p[1] = (uint8_t)lround(g * a * 255); p[2] = (uint8_t)lround(b * a * 255);
    if (_alpha) p[3] = (uint8_t)lround(a * 255);
}
/* encoded by the host (WIC) from BGRA premultiplied */
- (NSData *)representationUsingType:(NSBitmapImageFileType)t properties:(NSDictionary *)props {
    size_t w = (size_t)self.pixelsWide, h = (size_t)self.pixelsHigh;
    uint8_t *px = malloc(w * h * 4);
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) {
        const uint8_t *s = _data + y * _bpr + x * (_bpp / 8);
        uint8_t *d = px + (y * w + x) * 4;
        if (_spp < 3) { d[0] = d[1] = d[2] = s[0]; d[3] = _alpha ? s[1] : 255; }
        else { d[0] = s[2]; d[1] = s[1]; d[2] = s[0]; d[3] = _alpha ? s[3] : 255; }
    }
    MwImage img = {(uint32_t)w, (uint32_t)h, px};
    int type = t == NSBitmapImageFileTypeJPEG || t == NSBitmapImageFileTypeJPEG2000 ? UI_IMG_JPEG : t == NSBitmapImageFileTypeBMP ? UI_IMG_BMP
             : t == NSBitmapImageFileTypeTIFF ? UI_IMG_TIFF : t == NSBitmapImageFileTypeGIF ? UI_IMG_GIF : UI_IMG_PNG;
    float q = props[NSImageCompressionFactor] ? [props[NSImageCompressionFactor] floatValue] : 0.9f;
    uint64_t qbits = 0; memcpy(&qbits, &q, sizeof q);
    uint64_t size = 0;
    void *out = (void *)(uintptr_t)ui(UI_IMAGE_ENCODE, U(&img), (uint64_t)type, qbits, U(&size), 0);
    free(px);
    if (!out) return nil;
    NSData *d = [NSData dataWithBytes:out length:size];
    ui(UI_FREE, U(out), 0, 0, 0, 0);
    return d;
}
+ (NSData *)representationOfImageRepsInArray:(NSArray *)reps usingType:(NSBitmapImageFileType)t properties:(NSDictionary *)p {
    return [[reps firstObject] representationUsingType:t properties:p];
}
- (NSData *)TIFFRepresentation { return [self representationUsingType:NSBitmapImageFileTypeTIFF properties:@{}]; }
- (BOOL)drawInRect:(NSRect)r {
    CGContextRef c = mw_cg();
    if (!c) return NO;
    CGImageRef image = [self CGImage];
    if (!image) return NO;
    CGContextDrawImage(c, r, image);
    return YES;
}
- (BOOL)draw { return [self drawInRect:NSMakeRect(0, 0, self.size.width, self.size.height)]; }
@end

/* SF Symbols stand-ins: simple line drawings of the common ones, in a unit square (y up) */
static void sym_line(CGContextRef c, const CGFloat *p, int n) {
    CGContextBeginPath(c); CGContextMoveToPoint(c, p[0], p[1]);
    for (int i = 1; i < n; i++) CGContextAddLineToPoint(c, p[2 * i], p[2 * i + 1]);
    CGContextStrokePath(c);
}
static void sym_fill(CGContextRef c, const CGFloat *p, int n) {
    CGContextBeginPath(c); CGContextMoveToPoint(c, p[0], p[1]);
    for (int i = 1; i < n; i++) CGContextAddLineToPoint(c, p[2 * i], p[2 * i + 1]);
    CGContextClosePath(c); CGContextFillPath(c);
}
static void draw_symbol(CGContextRef c, NSString *name, CGRect r, NSColor *col) {
    CGFloat side = fmin(r.size.width, r.size.height);
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, r.origin.x + (r.size.width - side) / 2, r.origin.y + (r.size.height - side) / 2);
    CGContextScaleCTM(c, side, side);
    CGContextSetFillColorWithColor(c, col.CGColor); CGContextSetStrokeColorWithColor(c, col.CGColor);
    CGContextSetLineWidth(c, 0.1); CGContextSetLineCap(c, kCGLineCapRound); CGContextSetLineJoin(c, kCGLineJoinRound);
    BOOL fill = [name hasSuffix:@".fill"];
    NSString *base = fill ? [name substringToIndex:[name length] - 5] : name;
    if ([base hasPrefix:@"slider.horizontal"]) {
        CGFloat ys[3] = {0.78, 0.5, 0.22}, ks[3] = {0.62, 0.32, 0.55};
        for (int i = 0; i < 3; i++) {
            CGFloat l[4] = {0.1, ys[i], 0.9, ys[i]}; sym_line(c, l, 2);
            CGContextFillEllipseInRect(c, CGRectMake(ks[i] - 0.1, ys[i] - 0.1, 0.2, 0.2));
        }
    } else if ([base isEqualToString:@"chevron.down"]) { CGFloat l[6] = {0.2, 0.64, 0.5, 0.34, 0.8, 0.64}; sym_line(c, l, 3); }
    else if ([base isEqualToString:@"chevron.up"]) { CGFloat l[6] = {0.2, 0.36, 0.5, 0.66, 0.8, 0.36}; sym_line(c, l, 3); }
    else if ([base isEqualToString:@"chevron.left"]) { CGFloat l[6] = {0.64, 0.2, 0.34, 0.5, 0.64, 0.8}; sym_line(c, l, 3); }
    else if ([base isEqualToString:@"chevron.right"]) { CGFloat l[6] = {0.36, 0.2, 0.66, 0.5, 0.36, 0.8}; sym_line(c, l, 3); }
    else if ([base isEqualToString:@"chevron.up.chevron.down"]) {
        CGFloat a[6] = {0.32, 0.6, 0.5, 0.8, 0.68, 0.6}, b[6] = {0.32, 0.4, 0.5, 0.2, 0.68, 0.4}; sym_line(c, a, 3); sym_line(c, b, 3);
    } else if ([base hasPrefix:@"xmark"]) { CGFloat a[4] = {0.25, 0.25, 0.75, 0.75}, b[4] = {0.25, 0.75, 0.75, 0.25}; sym_line(c, a, 2); sym_line(c, b, 2); }
    else if ([base isEqualToString:@"plus"]) { CGFloat a[4] = {0.5, 0.2, 0.5, 0.8}, b[4] = {0.2, 0.5, 0.8, 0.5}; sym_line(c, a, 2); sym_line(c, b, 2); }
    else if ([base isEqualToString:@"minus"]) { CGFloat a[4] = {0.2, 0.5, 0.8, 0.5}; sym_line(c, a, 2); }
    else if ([base hasPrefix:@"checkmark"]) {
        if ([base hasSuffix:@".circle"]) {
            if (fill) { CGContextFillEllipseInRect(c, CGRectMake(0.08, 0.08, 0.84, 0.84)); CGContextSetStrokeColorWithColor(c, [NSColor whiteColor].CGColor); }
            else CGContextStrokeEllipseInRect(c, CGRectMake(0.1, 0.1, 0.8, 0.8));
            CGFloat a[6] = {0.3, 0.5, 0.45, 0.34, 0.72, 0.66}; sym_line(c, a, 3);
        } else { CGFloat a[6] = {0.2, 0.5, 0.42, 0.26, 0.82, 0.74}; sym_line(c, a, 3); }
    }
    else if ([base hasPrefix:@"play"]) { CGFloat a[6] = {0.28, 0.18, 0.28, 0.82, 0.82, 0.5}; sym_fill(c, a, 3); }
    else if ([base hasPrefix:@"pause"]) { CGContextFillRect(c, CGRectMake(0.26, 0.2, 0.16, 0.6)); CGContextFillRect(c, CGRectMake(0.58, 0.2, 0.16, 0.6)); }
    else if ([base hasPrefix:@"stop"]) { CGContextFillRect(c, CGRectMake(0.24, 0.24, 0.52, 0.52)); }
    else if ([base hasPrefix:@"gear"]) {
        CGContextSetLineWidth(c, 0.14); CGContextStrokeEllipseInRect(c, CGRectMake(0.27, 0.27, 0.46, 0.46));
        for (int i = 0; i < 8; i++) { CGFloat a = i * M_PI / 4, l[4] = {0.5 + 0.3 * cos(a), 0.5 + 0.3 * sin(a), 0.5 + 0.42 * cos(a), 0.5 + 0.42 * sin(a)}; sym_line(c, l, 2); }
    } else if ([base hasPrefix:@"speaker"]) {
        CGFloat a[12] = {0.12, 0.38, 0.3, 0.38, 0.52, 0.18, 0.52, 0.82, 0.3, 0.62, 0.12, 0.62}; sym_fill(c, a, 6);
        if ([base rangeOfString:@"slash"].location != NSNotFound) { CGFloat l[4] = {0.62, 0.36, 0.88, 0.64}; sym_line(c, l, 2); }
        else { CGContextBeginPath(c); CGContextAddArc(c, 0.52, 0.5, 0.24, -0.8, 0.8, 0); CGContextStrokePath(c); }
    } else if ([base hasPrefix:@"gamecontroller"]) {
        CGContextSetLineWidth(c, 0.09);
        CGPathRef p = CGPathCreateWithRoundedRect(CGRectMake(0.1, 0.28, 0.8, 0.44), 0.2, 0.2, NULL);
        CGContextAddPath(c, p); if (fill) CGContextFillPath(c); else CGContextStrokePath(c); CGPathRelease(p);
    } else if ([base hasPrefix:@"magnifyingglass"]) {
        CGContextStrokeEllipseInRect(c, CGRectMake(0.16, 0.36, 0.46, 0.46)); CGFloat l[4] = {0.56, 0.42, 0.84, 0.14}; sym_line(c, l, 2);
    } else if ([base hasPrefix:@"clock"]) {
        CGContextStrokeEllipseInRect(c, CGRectMake(0.12, 0.12, 0.76, 0.76)); CGFloat l[6] = {0.5, 0.72, 0.5, 0.5, 0.66, 0.4}; sym_line(c, l, 3);
    } else if ([base hasPrefix:@"ellipsis"]) {
        for (int i = 0; i < 3; i++) CGContextFillEllipseInRect(c, CGRectMake(0.14 + i * 0.28, 0.43, 0.14, 0.14));
    } else if ([base hasPrefix:@"calendar"]) {
        CGContextSetLineWidth(c, 0.08); CGContextStrokeRect(c, CGRectMake(0.14, 0.14, 0.72, 0.66)); CGContextFillRect(c, CGRectMake(0.14, 0.62, 0.72, 0.18));
        if ([base rangeOfString:@"exclamationmark"].location != NSNotFound) { CGFloat l[4] = {0.5, 0.5, 0.5, 0.32}; sym_line(c, l, 2); CGContextFillEllipseInRect(c, CGRectMake(0.46, 0.18, 0.08, 0.08)); }
    } else if ([base hasPrefix:@"flag"]) {
        CGFloat pole[4] = {0.24, 0.1, 0.24, 0.88}, f[8] = {0.24, 0.88, 0.8, 0.76, 0.24, 0.52, 0.24, 0.88};
        sym_line(c, pole, 2); if (fill) sym_fill(c, f, 3); else sym_line(c, f, 4);
    } else if ([base hasPrefix:@"trash"]) {
        CGContextSetLineWidth(c, 0.08); CGFloat b[8] = {0.24, 0.72, 0.3, 0.12, 0.7, 0.12, 0.76, 0.72}, t[4] = {0.14, 0.76, 0.86, 0.76}, h[8] = {0.38, 0.76, 0.4, 0.88, 0.6, 0.88, 0.62, 0.76};
        sym_line(c, b, 4); sym_line(c, t, 2); sym_line(c, h, 4);
    } else if ([base hasPrefix:@"pencil"]) {
        CGFloat l[4] = {0.2, 0.2, 0.78, 0.78}; CGContextSetLineWidth(c, 0.16); sym_line(c, l, 2);
    } else if ([base hasPrefix:@"link"]) {
        CGContextSetLineWidth(c, 0.08);
        CGContextTranslateCTM(c, 0.5, 0.5); CGContextRotateCTM(c, M_PI / 4); CGContextTranslateCTM(c, -0.5, -0.5);
        CGPathRef a = CGPathCreateWithRoundedRect(CGRectMake(0.1, 0.38, 0.46, 0.24), 0.12, 0.12, NULL), b = CGPathCreateWithRoundedRect(CGRectMake(0.44, 0.38, 0.46, 0.24), 0.12, 0.12, NULL);
        CGContextAddPath(c, a); CGContextAddPath(c, b); CGContextStrokePath(c); CGPathRelease(a); CGPathRelease(b);
    } else if ([base hasPrefix:@"list"] || [base hasPrefix:@"checklist"] || [base hasPrefix:@"line.horizontal.3"] || [base hasPrefix:@"text.alignleft"]) {
        BOOL bullets = [base hasPrefix:@"list"] || [base hasPrefix:@"checklist"], decr = [base rangeOfString:@"decrease"].location != NSNotFound;
        for (int i = 0; i < 3; i++) {
            CGFloat y = 0.74 - i * 0.24, x0 = bullets ? 0.36 : 0.14 + (decr ? i * 0.12 : 0), x1 = bullets ? 0.86 : 0.86 - (decr ? i * 0.12 : 0);
            CGFloat l[4] = {x0, y, x1, y}; sym_line(c, l, 2);
            if (bullets) CGContextFillEllipseInRect(c, CGRectMake(0.1, y - 0.06, 0.12, 0.12));
        }
    } else if ([base hasPrefix:@"tray"] || [base hasPrefix:@"folder"] || [base hasPrefix:@"text.below.folder"]) {
        CGContextSetLineWidth(c, 0.08);
        CGFloat t[12] = {0.1, 0.2, 0.1, 0.7, 0.36, 0.7, 0.44, 0.6, 0.9, 0.6, 0.9, 0.2};
        if ([base hasPrefix:@"tray"]) { CGFloat u[12] = {0.1, 0.5, 0.1, 0.2, 0.9, 0.2, 0.9, 0.5, 0.64, 0.5, 0.36, 0.5}; sym_line(c, u, 6); }
        else { sym_line(c, t, 6); CGFloat cl[4] = {0.9, 0.2, 0.1, 0.2}; sym_line(c, cl, 2); }
    } else if ([base hasPrefix:@"keyboard"] || [base hasPrefix:@"dock"]) {
        CGContextSetLineWidth(c, 0.08); CGContextStrokeRect(c, CGRectMake(0.1, 0.26, 0.8, 0.48));
        CGFloat l[4] = {0.3, 0.38, 0.7, 0.38}; sym_line(c, l, 2);
    } else if ([base hasPrefix:@"exclamationmark"]) {
        int n = [base hasSuffix:@".3"] ? 3 : [base hasSuffix:@".2"] ? 2 : 1;
        for (int i = 0; i < n; i++) { CGFloat x = 0.5 + (i - (n - 1) / 2.0) * 0.26, l[4] = {x, 0.84, x, 0.38}; sym_line(c, l, 2); CGContextFillEllipseInRect(c, CGRectMake(x - 0.06, 0.1, 0.12, 0.12)); }
    } else if ([base hasPrefix:@"number"] || [base hasPrefix:@"hashtag"] || [base hasPrefix:@"tag"]) {
        CGFloat a[4] = {0.4, 0.14, 0.46, 0.86}, b[4] = {0.6, 0.14, 0.66, 0.86}, h1[4] = {0.18, 0.36, 0.84, 0.36}, h2[4] = {0.18, 0.64, 0.84, 0.64};
        sym_line(c, a, 2); sym_line(c, b, 2); sym_line(c, h1, 2); sym_line(c, h2, 2);
    } else if ([base hasPrefix:@"largecircle.fill.circle"] || [base hasPrefix:@"circle.inset.filled"] || [base hasPrefix:@"record.circle"]) {
        CGContextStrokeEllipseInRect(c, CGRectMake(0.12, 0.12, 0.76, 0.76)); CGContextFillEllipseInRect(c, CGRectMake(0.3, 0.3, 0.4, 0.4));
    } else if ([base hasPrefix:@"circle"]) {
        if (fill) CGContextFillEllipseInRect(c, CGRectMake(0.12, 0.12, 0.76, 0.76)); else CGContextStrokeEllipseInRect(c, CGRectMake(0.15, 0.15, 0.7, 0.7));
    } else if ([base hasPrefix:@"square"]) {
        if (fill) CGContextFillRect(c, CGRectMake(0.15, 0.15, 0.7, 0.7)); else CGContextStrokeRect(c, CGRectMake(0.18, 0.18, 0.64, 0.64));
    } else if ([base hasPrefix:@"arrow"]) {
        CGFloat a[4] = {0.5, 0.2, 0.5, 0.8}, h[6] = {0.28, 0.58, 0.5, 0.8, 0.72, 0.58};
        CGFloat ang = [base hasPrefix:@"arrow.down"] ? M_PI : [base hasPrefix:@"arrow.left"] ? M_PI / 2 : [base hasPrefix:@"arrow.right"] ? -M_PI / 2 : 0;
        CGContextTranslateCTM(c, 0.5, 0.5); CGContextRotateCTM(c, ang); CGContextTranslateCTM(c, -0.5, -0.5);
        sym_line(c, a, 2); sym_line(c, h, 3);
    } else CGContextFillEllipseInRect(c, CGRectMake(0.35, 0.35, 0.3, 0.3)); /* anything else: a dot */
    CGContextRestoreGState(c);
}

@implementation NSImage { NSMutableArray *_reps; BOOL (^_handler)(NSRect); BOOL _hflipped; NSString *_symbol; }
static NSMutableDictionary *g_named;
+ (NSImage *)imageNamed:(NSString *)n {
    if (!n) return nil;
    NSImage *i = g_named[n];
    if (i) return i;
    NSBundle *b = [NSBundle mainBundle];
    NSString *path = [n pathExtension].length ? [b pathForResource:[n stringByDeletingPathExtension] ofType:[n pathExtension]] : nil;
    for (NSString *ext in @[@"png", @"jpg", @"jpeg", @"tiff", @"gif", @"bmp"]) if (!path) path = [b pathForResource:n ofType:ext];
    i = path ? [[[NSImage alloc] initWithContentsOfFile:path] autorelease] : mw_catalog_image(n, nil);
    if (i) { if (!g_named) g_named = [[NSMutableDictionary alloc] init]; g_named[n] = i; }
    return i;
}
+ (NSImage *)imageWithSystemSymbolName:(NSString *)n accessibilityDescription:(NSString *)d {
    NSImage *i = [[[self alloc] initWithSize:NSMakeSize(16, 16)] autorelease];
    i->_symbol = [n copy]; i.template = YES; i.accessibilityDescription = d;
    return i;
}
+ (NSImage *)imageWithSize:(NSSize)s flipped:(BOOL)f drawingHandler:(BOOL (^)(NSRect))h {
    NSImage *i = [[[self alloc] initWithSize:s] autorelease];
    i->_handler = [h copy]; i->_hflipped = f;
    return i;
}
- (instancetype)init { return [self initWithSize:NSZeroSize]; }
- (instancetype)initWithSize:(NSSize)s { if ((self = [super init])) { _size = s; _reps = [[NSMutableArray alloc] init]; } return self; }
- (instancetype)initWithData:(NSData *)d {
    NSBitmapImageRep *r = [NSBitmapImageRep imageRepWithData:d];
    if (!r) { [self release]; return nil; }
    if ((self = [self initWithSize:r.size])) [_reps addObject:r];
    return self;
}
- (instancetype)initWithContentsOfFile:(NSString *)f { return [self initWithData:[NSData dataWithContentsOfFile:f]]; }
- (instancetype)initWithContentsOfURL:(NSURL *)u { return [self initWithData:[NSData dataWithContentsOfURL:u]]; }
- (instancetype)initByReferencingFile:(NSString *)f { return [self initWithContentsOfFile:f]; }
- (instancetype)initWithCGImage:(CGImageRef)i size:(NSSize)s {
    NSBitmapImageRep *r = [[[NSBitmapImageRep alloc] initWithCGImage:i] autorelease];
    if (!r) { [self release]; return nil; }
    if (s.width <= 0 || s.height <= 0) s = r.size;
    r.size = s;
    if ((self = [self initWithSize:s])) [_reps addObject:r];
    return self;
}
- (void)dealloc { [_reps release]; [_accessibilityDescription release]; [_handler release]; [_symbol release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSString *)_mwSymbol { return _symbol; }
- (NSArray *)representations { return [[_reps copy] autorelease]; }
- (BOOL)isValid { return [_reps count] || _handler || _symbol; }
- (void)addRepresentation:(NSImageRep *)r { if (r) [_reps addObject:r]; if (_size.width <= 0 && r) _size = r.size; }
- (void)removeRepresentation:(NSImageRep *)r { [_reps removeObjectIdenticalTo:r]; }
- (NSBitmapImageRep *)_mwBitmap {
    for (id r in _reps) if ([r isKindOfClass:[NSBitmapImageRep class]]) return r;
    return nil;
}
- (NSImageRep *)bestRepresentationForRect:(NSRect)rect context:(NSGraphicsContext *)context hints:(NSDictionary *)hints {
    if (_reps.count < 2) return _reps.firstObject;
    NSSize size = rect.size.width && rect.size.height ? rect.size : _size;
    NSSize target = image_pixels(size, context, hints);
    if (!target.width || !target.height) return _reps.firstObject;
    /* Prefer exact pixels, then the smallest representation covering both
     * axes. If all fall short, minimize the required upscaling. */
    NSImageRep *best = nil;
    CGFloat bestScale = 0, bestArea = 0;
    for (NSImageRep *rep in _reps) {
        CGFloat w = rep.pixelsWide, h = rep.pixelsHigh;
        if (w <= 0 || h <= 0) continue;
        if (w == target.width && h == target.height) return rep;
        CGFloat scale = fmin(w / target.width, h / target.height);
        if ((bestScale < 1 && scale > bestScale) || (bestScale >= 1 && scale >= 1 && w * h < bestArea)) {
            best = rep; bestScale = scale; bestArea = w * h;
        }
    }
    return best ?: _reps.firstObject;
}
- (NSImageRep *)bestRepresentationForDevice:(NSDictionary *)device {
    return [self bestRepresentationForRect:NSZeroRect context:nil hints:device];
}
- (void)addRepresentations:(NSArray *)reps {
    for (NSImageRep *rep in reps) [self addRepresentation:rep];
}
/* drawn now into a bitmap of the given pixel size (symbols, drawing handlers, lockFocus contents) */
- (NSBitmapImageRep *)_mwRenderWidth:(size_t)w height:(size_t)h hints:(NSDictionary *)hints {
    if (!_size.width || !_size.height || !w || !h || w > INT32_MAX / 4 / h) return nil;
    NSBitmapImageRep *r = [[[NSBitmapImageRep alloc] _mwInitWidth:w ? w : 1 height:h ? h : 1] autorelease];
    if (!r.bitmapData) return nil;
    r.size = _size;
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithBitmapImageRep:r];
    if (!g) return nil;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:g];
    draw_image_hints(self, NSMakeRect(0, 0, _size.width, _size.height), nil, 1, YES, hints);
    [NSGraphicsContext restoreGraphicsState];
    return r;
}
- (CGImageRef)CGImageForProposedRect:(NSRect *)r context:(NSGraphicsContext *)c hints:(NSDictionary *)h {
    if (!self.isValid) return NULL;
    NSRect rect = r ? *r : NSZeroRect;
    NSImageRep *rep = [self bestRepresentationForRect:rect context:c hints:h];
    if ([rep respondsToSelector:@selector(CGImageForProposedRect:context:hints:)])
        return [(id)rep CGImageForProposedRect:r context:c hints:h];
    NSSize size = image_pixels(rect.size.width && rect.size.height ? rect.size : _size, c, h);
    if (!size.width || !size.height || size.width * size.height > INT32_MAX / 4) return NULL;
    NSBitmapImageRep *b = [self _mwRenderWidth:(size_t)size.width height:(size_t)size.height hints:h];
    return [b CGImage];
}
- (NSData *)TIFFRepresentation {
    NSBitmapImageRep *b = [self _mwBitmap];
    if (!b) b = [self _mwRenderWidth:(size_t)ceil(_size.width) height:(size_t)ceil(_size.height) hints:nil];
    return [b TIFFRepresentation];
}
- (void)lockFocus {
    CGFloat s = mw_scale0();
    NSBitmapImageRep *b = [self _mwBitmap];
    if (!b) { b = [[[NSBitmapImageRep alloc] _mwInitWidth:(size_t)ceil(_size.width * s) height:(size_t)ceil(_size.height * s)] autorelease]; b.size = _size; [_reps addObject:b]; }
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:b]];
}
- (void)unlockFocus { [NSGraphicsContext restoreGraphicsState]; }
- (BOOL)_mwDrawHandlerIn:(NSRect)r {
    if (!_handler) return NO;
    CGContextRef c = mw_cg();
    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, r.origin.x, r.origin.y);
    if (_size.width > 0 && _size.height > 0) CGContextScaleCTM(c, r.size.width / _size.width, r.size.height / _size.height);
    if (flipped != _hflipped) { CGContextTranslateCTM(c, 0, _size.height); CGContextScaleCTM(c, 1, -1); }
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext:c flipped:_hflipped];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:g];
    BOOL ok = _handler(NSMakeRect(0, 0, _size.width, _size.height));
    [NSGraphicsContext restoreGraphicsState];
    CGContextRestoreGState(c);
    return ok;
}
- (void)drawInRect:(NSRect)r { mw_draw_image(self, r, nil, 1); }
- (void)drawInRect:(NSRect)r fromRect:(NSRect)f operation:(NSCompositingOperation)o fraction:(CGFloat)a {
    [self drawInRect:r fromRect:f operation:o fraction:a respectFlipped:YES hints:nil];
}
- (void)drawAtPoint:(NSPoint)p fromRect:(NSRect)f operation:(NSCompositingOperation)o fraction:(CGFloat)a {
    NSRect dest;
    if(image_point_destination(&dest,p,f,_size,NO))[self drawInRect:dest fromRect:f operation:o fraction:a];
}
/* Deprecated compositing retains its lower-left point convention in a
 * flipped view. Delegate once using the selected source dimensions. */
- (void)compositeToPoint:(NSPoint)p fromRect:(NSRect)f operation:(NSCompositingOperation)o {
    NSRect dest;
    BOOL flipped=[[NSGraphicsContext currentContext] isFlipped];
    if(image_point_destination(&dest,p,f,_size,flipped))
        [self drawInRect:dest fromRect:f operation:o fraction:1 respectFlipped:YES hints:nil];
}
- (void)compositeToPoint:(NSPoint)p operation:(NSCompositingOperation)o { [self compositeToPoint:p fromRect:NSMakeRect(0, 0, _size.width, _size.height) operation:o]; }
- (void)drawInRect:(NSRect)r fromRect:(NSRect)f operation:(NSCompositingOperation)o fraction:(CGFloat)a respectFlipped:(BOOL)rf hints:(NSDictionary *)h {
    CGContextRef c = mw_cg();
    if (!c) return;
    CGContextSaveGState(c);
    CGContextSetBlendMode(c, mw_blend_mode(o));
    if(!image_destination(c,&r,f,_size,rf && [NSGraphicsContext currentContext].isFlipped)){CGContextRestoreGState(c);return;}
    draw_image_hints(self, r, nil, a, rf, h);
    CGContextRestoreGState(c);
}
@end
void mw_draw_image(NSImage *i, NSRect r, NSColor *tint, CGFloat alpha) {
    draw_image_hints(i, r, tint, alpha, YES, nil);
}
static void draw_image_hints(NSImage *i, NSRect r, NSColor *tint, CGFloat alpha, BOOL respectFlipped, NSDictionary *hints) {
    CGContextRef c = mw_cg();
    if (!c || !i || r.size.width <= 0 || r.size.height <= 0) return;
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    BOOL flipped = respectFlipped && context.isFlipped;
    NSColor *t = tint ? tint : [NSColor labelColor];
    CGContextSaveGState(c);
    image_interpolation(c, hints);
    CGContextSetAlpha(c, alpha);
    NSString *sym = [i _mwSymbol];
    NSImageRep *rep = [i bestRepresentationForRect:r context:context hints:hints];
    if (sym) draw_symbol(c, sym, flipped ? CGRectMake(r.origin.x, r.origin.y + r.size.height, r.size.width, -r.size.height) : r, t);
    else if ([rep isKindOfClass:[NSBitmapImageRep class]]) {
        NSBitmapImageRep *bitmap = (NSBitmapImageRep *)rep;
        CGImageRef img = [bitmap CGImage];
        if (flipped) { CGContextTranslateCTM(c, r.origin.x, NSMaxY(r)); CGContextScaleCTM(c, 1, -1); r.origin = NSZeroPoint; } /* upright */
        if (i.isTemplate) { /* the image's alpha, painted with the tint */
            size_t w = CGImageGetWidth(img), h = CGImageGetHeight(img);
            uint8_t *m = malloc(w * h);
            const uint8_t *px = [bitmap bitmapData];
            NSInteger bpr = bitmap.bytesPerRow, bpp = bitmap.bitsPerPixel / 8;
            for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) m[y * w + x] = bpp == 4 ? px[y * bpr + x * 4 + 3] : 255;
            CGDataProviderRef dp = CGDataProviderCreateWithData(NULL, m, w * h, free_data);
            CGImageRef mask = CGImageCreate(w, h, 8, 8, w, NULL, kCGImageAlphaOnly, dp, NULL, true, 0);
            CGContextSetFillColorWithColor(c, t.CGColor);
            CGContextDrawImage(c, r, mask);
            CGImageRelease(mask); CGDataProviderRelease(dp);
        } else CGContextDrawImage(c, r, img);
    } else if (rep) [rep drawInRect:r];
    else if ([i respondsToSelector:@selector(_mwDrawHandlerIn:)] && i.isValid) [i _mwDrawHandlerIn:r];
    CGContextRestoreGState(c);
}

/* ======================================================================= resizable multipart controls */
/* Repeat native-size tiles along their flexible axes, scaling only the
 * orthogonal axis. Clip once to prevent fractional end tiles or corners
 * from touching neighbouring pieces. The common bitmap path handles alpha
 * and compositing, including a caller's flipped coordinate system. */
static void draw_image_part(NSImage *image,MWImageRect area,BOOL tileX,BOOL tileY,
                            NSCompositingOperation op,CGFloat alpha,BOOL flipped) {
    CGContextRef c=mw_cg();if(!c||!image)return;
    NSSize size=image.size;MWPartTiles grid;
    if(!mw_part_tiles(area,size.width,size.height,tileX,tileY,&grid))return;
    CGContextSaveGState(c);
    @try {
        CGContextClipToRect(c,image_ns_rect(area));
        for(size_t y=0;y<grid.ny;y++)for(size_t x=0;x<grid.nx;x++)
            [image drawInRect:image_ns_rect(mw_part_tile(grid,x,y)) fromRect:NSZeroRect
             operation:op fraction:alpha respectFlipped:flipped hints:nil];
    } @finally { CGContextRestoreGState(c); }
}
void NSDrawThreePartImage(NSRect frame,NSImage *start,NSImage *center,NSImage *end,BOOL vertical,
                          NSCompositingOperation op,CGFloat alpha,BOOL flipped) {
    NSSize a=start.size,b=end.size;MWImageRect region[3];
    if(!mw_three_parts(image_model_rect(frame),vertical?a.height:a.width,vertical?b.height:b.width,vertical,region))return;
    draw_image_part(start,region[0],NO,NO,op,alpha,flipped);
    draw_image_part(center,region[1],!vertical,vertical,op,alpha,flipped);
    draw_image_part(end,region[2],NO,NO,op,alpha,flipped);
}
void NSDrawNinePartImage(NSRect frame,NSImage *topLeft,NSImage *top,NSImage *topRight,
                         NSImage *left,NSImage *center,NSImage *right,
                         NSImage *bottomLeft,NSImage *bottom,NSImage *bottomRight,
                         NSCompositingOperation op,CGFloat alpha,BOOL flipped) {
    NSSize a=topLeft.size,b=bottomRight.size;MWImageRect region[9];
    if(!mw_nine_parts(image_model_rect(frame),a.width,b.width,a.height,b.height,flipped,region))return;
    NSImage *pieces[9]={topLeft,top,topRight,left,center,right,bottomLeft,bottom,bottomRight};
    for(unsigned i=0;i<9;i++)draw_image_part(pieces[i],region[i],i%3==1,i/3==1,op,alpha,flipped);
}

/* ======================================================================= the window compositor */
extern CGImageRef mw_copy_surface_image(id object);
extern BOOL mw_blit_surface(CGContextRef c, CGRect r, CGImageRef image);
extern NSString *const kCAGravityTopLeft;
@interface CALayer (MWCompositor)
- (unsigned)autoresizingMask;
@end

/* Incoming BGRA rows are top first. Core Graphics draws upright into a
 * y-up CTM. A geometry-flipped parent changes child placement only. */
static void render_layer_image(CALayer *layer, CGContextRef c, CGRect bounds, BOOL flipped, unsigned *surfaces) {
    id contents = layer.contents;
    if (!contents || CGRectIsEmpty(bounds)) return;
    if ([contents isKindOfClass:[NSImage class]]) { mw_draw_image(contents, bounds, nil, 1); return; }
    BOOL surface = ![contents isKindOfClass:NSClassFromString(@"_MWCGImage")];
    CGImageRef image = surface ? mw_copy_surface_image(contents) : CGImageRetain((CGImageRef)contents);
    if (!image) return;
    CGRect dest = bounds;
    NSString *gravity = layer.contentsGravity;
    CGFloat width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    CGFloat scale = layer.contentsScale;
    if (!(scale > 0) || !isfinite(scale)) scale = 1;
    if ([gravity isEqual:kCAGravityTopLeft] || [gravity isEqual:kCAGravityCenter]) {
        dest.size = CGSizeMake(width / scale, height / scale);
        if ([gravity isEqual:kCAGravityTopLeft]) {
            dest.origin.y += bounds.size.height - dest.size.height;
        } else {
            dest.origin.x += (bounds.size.width - dest.size.width) / 2;
            dest.origin.y += (bounds.size.height - dest.size.height) / 2;
        }
    } else if ([gravity isEqual:kCAGravityResizeAspect] || [gravity isEqual:kCAGravityResizeAspectFill]) {
        CGFloat sx = bounds.size.width / width, sy = bounds.size.height / height;
        CGFloat factor = [gravity isEqual:kCAGravityResizeAspect] ? fmin(sx,sy) : fmax(sx,sy);
        dest.size = CGSizeMake(width * factor, height * factor);
        dest.origin.x += (bounds.size.width - dest.size.width) / 2;
        dest.origin.y += (bounds.size.height - dest.size.height) / 2;
    }
    CGContextSaveGState(c);
    _mwCGContextClipToRectAligned(c, bounds);
    if (flipped) {
        CGContextTranslateCTM(c, 0, 2 * bounds.origin.y + bounds.size.height);
        CGContextScaleCTM(c, 1, -1);
    }
    if (CGRectIntersectsRect(CGContextGetClipBoundingBox(c), dest)) {
        if (!surface || !mw_blit_surface(c, dest, image)) CGContextDrawImage(c, dest, image);
        if (surface && surfaces) ++*surfaces;
    }
    CGContextRestoreGState(c);
    CGImageRelease(image);
}

/* The view compositor already handles its root layer. Descend only into
 * explicitly attached CALayers, not each view's separate backing layer. */
static void render_sublayers(CALayer *parent, CGContextRef c, CGRect bounds,
                             BOOL flipped, CGFloat alpha, unsigned depth, unsigned *surfaces) {
    if (!parent || depth >= 128) return;
    NSArray *children = parent.sublayers;
    if (!children.count) return;
    CGFloat last = -INFINITY;
    for (CALayer *child in children) {
        if (child.zPosition < last) {
            children = [children sortedArrayUsingComparator:^NSComparisonResult(CALayer *a, CALayer *b) {
                return a.zPosition < b.zPosition ? NSOrderedAscending :
                       a.zPosition > b.zPosition ? NSOrderedDescending : NSOrderedSame;
            }];
            break;
        }
        last = child.zPosition;
    }
    for (CALayer *layer in children) {
        CGFloat opacity = layer.opacity * alpha;
        if (layer.isHidden || !(opacity > 0)) continue;
        CGRect frame = layer.frame, b = layer.bounds;
        /* Chromium uses a transparent, initially zero-sized container
         * with width/height autoresizing and a top-left child at (0,0). */
        if (frame.size.width == 0 && ([layer autoresizingMask] & 2))
            frame.size.width = b.size.width = bounds.size.width;
        if (frame.size.height == 0 && ([layer autoresizingMask] & 16))
            frame.size.height = b.size.height = bounds.size.height;
        if (flipped) frame.origin.y = 2 * bounds.origin.y + bounds.size.height - frame.origin.y - frame.size.height;
        CGContextSaveGState(c);
        CGContextTranslateCTM(c, frame.origin.x - b.origin.x, frame.origin.y - b.origin.y);
        CGContextSetAlpha(c, opacity);
        CGFloat radius = fmin(layer.cornerRadius, fmin(b.size.width, b.size.height) / 2);
        if (layer.masksToBounds) {
            if (radius > 0) {
                CGPathRef clip = CGPathCreateWithRoundedRect(b, radius, radius, NULL);
                CGContextBeginPath(c); CGContextAddPath(c, clip); CGContextClip(c); CGPathRelease(clip);
            } else _mwCGContextClipToRectAligned(c, b);
        }
        if (layer.backgroundColor) mw_fill_round(b, radius, [NSColor colorWithCGColor:layer.backgroundColor]);
        render_layer_image(layer, c, b, NO, surfaces);
        render_sublayers(layer, c, b, layer.geometryFlipped, opacity, depth + 1, surfaces);
        if (layer.borderWidth > 0 && layer.borderColor)
            mw_stroke_round(b, radius, layer.borderWidth, [NSColor colorWithCGColor:layer.borderColor]);
        CGContextRestoreGState(c);
    }
}
static void render_body(NSView *v, CGContextRef c, CGFloat alpha, CAMetalLayer **metal, unsigned *surfaces);
/* c's CTM: the superview's coordinates */
/* the cell's class comes from outside AppKit and draws something itself (the control's own -drawRect: is AppKit's) */
static BOOL mw_cell_is_custom(NSCell *cell, NSView *v) {
    static const char *appkit;
    if (!appkit) appkit = class_getImageName([NSCell class]);
    const char *im = class_getImageName(object_getClass(cell));
    if (!im || !appkit || !strcmp(im, appkit)) return NO;
    Class vc = object_getClass(v);   /* a control subclass that draws itself wins */
    return class_getMethodImplementation(vc, @selector(drawRect:)) == class_getMethodImplementation([NSControl class], @selector(drawRect:))
        || !strcmp(class_getImageName(vc) ?: "", appkit);
}
static void render_view(NSView *v, CGContextRef c, CGFloat alpha, CAMetalLayer **metal, unsigned *surfaces) {
    if (v.isHidden || v.alphaValue <= 0) return;
    CALayer *L = v.layer;
    if (L && (L.isHidden || L.opacity <= 0)) return;
    NSRect f = v.frame, b = v.bounds;
    CGContextSaveGState(c);
    if (v.superview && v.superview.isFlipped) { CGContextTranslateCTM(c, f.origin.x, f.origin.y + f.size.height); CGContextScaleCTM(c, 1, -1); }
    else CGContextTranslateCTM(c, f.origin.x, f.origin.y);
    if (v.isFlipped) { CGContextTranslateCTM(c, 0, f.size.height); CGContextScaleCTM(c, 1, -1); }
    if (b.size.width > 0 && b.size.height > 0 && (b.size.width != f.size.width || b.size.height != f.size.height))
        CGContextScaleCTM(c, f.size.width / b.size.width, f.size.height / b.size.height);
    CGContextTranslateCTM(c, -b.origin.x, -b.origin.y);
    if (v.appearance) [v.appearance performAsCurrentDrawingAppearance:^{ render_body(v, c, alpha, metal, surfaces); }];
    else render_body(v, c, alpha, metal, surfaces);
    CGContextRestoreGState(c);
}
/* c's CTM: the view's own (bounds) coordinates */
static void render_body(NSView *v, CGContextRef c, CGFloat alpha, CAMetalLayer **metal, unsigned *surfaces) {
    CALayer *L = v.layer;
    NSRect b = v.bounds;
    CGContextSaveGState(c);
    alpha *= v.alphaValue * (L ? L.opacity : 1);
    CGContextSetAlpha(c, alpha);
    CGFloat radius = L ? fmin(L.cornerRadius, fmin(b.size.width, b.size.height) / 2) : 0;
    if (radius > 0 && L.masksToBounds) {
        CGPathRef p = CGPathCreateWithRoundedRect(b, radius, radius, NULL);
        CGContextBeginPath(c); CGContextAddPath(c, p); CGContextClip(c); CGPathRelease(p);
    } else _mwCGContextClipToRectAligned(c, b);
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext:c flipped:v.isFlipped];
    [NSGraphicsContext setCurrentContext:g];
    if ([L isKindOfClass:[CAMetalLayer class]]) { if (!*metal) *metal = (CAMetalLayer *)L; }
    else {
        if (L && v.wantsUpdateLayer) [v updateLayer];
        if (L.backgroundColor) mw_fill_round(b, radius, [NSColor colorWithCGColor:L.backgroundColor]);
        if (L) render_layer_image(L, c, b, v.isFlipped, surfaces);
        NSCell *cell = [v isKindOfClass:[NSControl class]] ? [(NSControl *)v cell] : nil;
        if (cell && mw_cell_is_custom(cell, v)) {   /* a cell subclass of the app's draws its control */
            CGContextSaveGState(c);
            [cell drawWithFrame:b inView:v];
            CGContextRestoreGState(c);
            [NSGraphicsContext setCurrentContext:g];
        } else if (!(L && v.wantsUpdateLayer) && [v methodForSelector:@selector(drawRect:)] != method_getImplementation(class_getInstanceMethod([NSView class], @selector(drawRect:)))) {
            CGContextSaveGState(c);
            [v drawRect:b];
            CGContextRestoreGState(c);
            [NSGraphicsContext setCurrentContext:g];
        }
        if (L) {
            CGContextSaveGState(c);
            if (v.isFlipped) {
                CGContextTranslateCTM(c, 0, 2 * b.origin.y + b.size.height);
                CGContextScaleCTM(c, 1, -1);
            }
            render_sublayers(L, c, b, L.geometryFlipped || v.isFlipped, alpha, 0, surfaces);
            CGContextRestoreGState(c);
        }
        if (L.borderWidth > 0 && L.borderColor) mw_stroke_round(b, radius, L.borderWidth, [NSColor colorWithCGColor:L.borderColor]);
    }
    for (NSView *s in v.subviews) render_view(s, c, alpha, metal, surfaces);
    CGContextRestoreGState(c);
}
/* -[NSView cacheDisplayInRect:toBitmapImageRep:]: the view and its subviews, without the window behind them */
void mw_cache_display(NSView *v, NSRect r, NSBitmapImageRep *rep) {
    CGContextRef c = [rep _mwNewCGContext];
    if (!c || r.size.width <= 0 || r.size.height <= 0) { CGContextRelease(c); return; }
    CGContextSaveGState(c); CGContextSetBlendMode(c, kCGBlendModeClear); CGContextFillRect(c, CGRectMake(0, 0, rep.size.width, rep.size.height)); CGContextRestoreGState(c);
    CGContextScaleCTM(c, rep.size.width / r.size.width, rep.size.height / r.size.height);
    if (v.isFlipped) { CGContextTranslateCTM(c, 0, r.size.height); CGContextScaleCTM(c, 1, -1); }
    CGContextTranslateCTM(c, -r.origin.x, -r.origin.y);
    NSGraphicsContext *saved = [[NSGraphicsContext currentContext] retain];
    __block CAMetalLayer *m = nil;
    [v.effectiveAppearance performAsCurrentDrawingAppearance:^{ render_body(v, c, 1, &m, NULL); }];
    [NSGraphicsContext setCurrentContext:saved];
    [saved release];
    CGContextRelease(c);
}
/* draws a view tree into c (CTM: the view's superview coordinates); used by the compositor and cacheDisplayInRect: */
static void render_tree(NSView *v, CGContextRef c, CAMetalLayer **metal, unsigned *surfaces) {
    NSGraphicsContext *saved = [[NSGraphicsContext currentContext] retain];
    CAMetalLayer *m = nil;
    render_view(v, c, 1, metal ? metal : &m, surfaces);
    [NSGraphicsContext setCurrentContext:saved];
    [saved release];
}
void mw_render_view_into(NSView *v, CGContextRef c, CAMetalLayer **metal) {
    render_tree(v, c, metal, NULL);
}
static CAMetalLayer *find_metal(NSView *v) {
    if (v.isHidden) return nil;
    if ([v.layer isKindOfClass:[CAMetalLayer class]]) return (CAMetalLayer *)v.layer;
    for (NSView *s in v.subviews) { CAMetalLayer *m = find_metal(s); if (m) return m; }
    return nil;
}
static void render_window(NSWindow *w);
void mw_render_window(NSWindow *w) {
    static char key;
    if (w.isVisible && (w.styleMask & NSWindowStyleMaskTitled)) {   /* the title bar and the menus go with it */
        NSNumber *d = @([w.effectiveAppearance.name rangeOfString:@"Dark"].location != NSNotFound);
        if (![objc_getAssociatedObject(w, &key) isEqual:d]) { objc_setAssociatedObject(w, &key, d, OBJC_ASSOCIATION_RETAIN); ui(UI_WINDOW_SET, [w _mwId], UI_W_DARK, d.boolValue, 0, 0); }
    }
    [w.effectiveAppearance performAsCurrentDrawingAppearance:^{ render_window(w); }];
}
static void render_window(NSWindow *w) {
    NSView *root = [w _mwRootView];
    if (!root || !w.isVisible) return;
    CGFloat s = w.backingScaleFactor;
    if (mw_gl_render_window(w, root, s)) return;
    NSSize sz = root.frame.size;
    size_t pw = (size_t)lround(sz.width * s), ph = (size_t)lround(sz.height * s);
    if (!pw || !ph) return;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, pw, ph, 8, pw * 4, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    if (!c) return;
    CGContextScaleCTM(c, s, s);
    /* the content view sits at the origin of the window's content */
    CGContextTranslateCTM(c, -root.frame.origin.x, -root.frame.origin.y);
    CAMetalLayer *metal = nil;
    /* with a Metal view the other views go over its image (transparent background); otherwise the window's background */
    if (!find_metal(root)) {
        NSColor *bg = w.backgroundColor ? w.backgroundColor : [NSColor windowBackgroundColor];
        CGContextSetFillColorWithColor(c, bg.CGColor);
        CGContextFillRect(c, root.frame);
    }
    unsigned surfaces = 0;
    render_tree(root, c, &metal, &surfaces);
    const uint8_t *px = CGBitmapContextGetData(c);
    if (metal) {
        BOOL any = NO;
        for (size_t i = 3, n = pw * ph * 4; i < n && !any; i += 4) any = px[i] != 0;
        [metal _mwSetOverlay:any ? px : NULL width:pw height:ph];
    } else {
        MwImage img = {(uint32_t)pw, (uint32_t)ph, (void *)px};
        /* a borderless window that is not opaque and has a see-through background: per-pixel alpha on the host */
        BOOL clear = !w.isOpaque && !(w.styleMask & NSWindowStyleMaskTitled) && (!w.backgroundColor || w.backgroundColor.alphaComponent < 1);
        if (clear != [w _mwTransparent]) { [w _mwSetTransparent:clear]; ui(UI_WINDOW_SET, [w _mwId], UI_W_TRANSPARENT, clear, 0, 0); }
        ui(UI_PRESENT, [w _mwId], U(&img), surfaces, 0, 0);
    }
    CGContextRelease(c);
}
NSString *const NSImageCompressionFactor = @"NSImageCompressionFactor";

/* ======================================================================= UniformTypeIdentifiers (image types), ImageIO (writing) */
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
UTType *UTTypePNG, *UTTypeJPEG, *UTTypeTIFF, *UTTypeGIF, *UTTypeBMP, *UTTypeImage, *UTTypeData;
NSString *const UTTagClassFilenameExtension = @"public.filename-extension";
NSString *const UTTagClassMIMEType = @"public.mime-type";
UTType *UTTypeUTF8PlainText, *UTTypeURL, *UTTypeContent, *UTTypeHTML, *UTTypeSVG, *UTTypeInternetShortcut, *UTTypeInternetLocation;

// Compact shared table for tag lookup, preferred tags, and conformance.
// Primary types come first where multiple identifiers share a tag.
typedef struct { NSString *identifier, *ext, *mime, *parent, *other; } MWType;
static const MWType mwTypes[] = {
    {@"public.item"},
    {@"public.data", nil, @"application/octet-stream", @"public.item"},
    {@"public.content", nil, nil, @"public.item"},
    {@"public.directory", nil, nil, @"public.item"},
    {@"public.folder", nil, nil, @"public.directory"},
    {@"public.image", nil, nil, @"public.data", @"public.content"},
    {@"public.png", @"png", @"image/png", @"public.image"},
    {@"public.jpeg", @"jpeg", @"image/jpeg", @"public.image"},
    {@"public.tiff", @"tiff", @"image/tiff", @"public.image"},
    {@"com.compuserve.gif", @"gif", @"image/gif", @"public.image"},
    {@"com.microsoft.bmp", @"bmp", @"image/bmp", @"public.image"},
    {@"com.microsoft.ico", @"ico", @"image/x-icon", @"public.image"},
    {@"org.webmproject.webp", @"webp", @"image/webp", @"public.image"},
    {@"public.heic", @"heic", @"image/heic", @"public.image"},
    {@"public.heif", @"heif", @"image/heif", @"public.image"},
    {@"public.avif", @"avif", @"image/avif", @"public.image"},
    {@"public.svg-image", @"svg", @"image/svg+xml", @"public.image", @"public.xml"},
    {@"com.adobe.pdf", @"pdf", @"application/pdf", @"public.data", @"public.content"},
    {@"public.text", nil, nil, @"public.data", @"public.content"},
    {@"public.plain-text", @"txt", @"text/plain", @"public.text"},
    {@"public.utf8-plain-text", @"txt", @"text/plain", @"public.plain-text"},
    {@"public.html", @"html", @"text/html", @"public.text"},
    {@"public.css", @"css", @"text/css", @"public.text"},
    {@"public.json", @"json", @"application/json", @"public.text"},
    {@"public.xml", @"xml", @"application/xml", @"public.text"},
    {@"public.comma-separated-values-text", @"csv", @"text/csv", @"public.plain-text"},
    {@"public.rtf", @"rtf", @"application/rtf", @"public.text"},
    {@"com.netscape.javascript-source", @"js", @"text/javascript", @"public.plain-text"},
    {@"public.url", nil, nil, @"public.data"},
    {@"public.file-url", nil, nil, @"public.url"},
    {@"com.microsoft.internet-shortcut", @"url", nil, @"public.data"},
    {@"com.apple.internet-location", @"webloc", nil, @"public.data"},
    {@"public.audiovisual-content", nil, nil, @"public.data", @"public.content"},
    {@"public.audio", nil, nil, @"public.audiovisual-content"},
    {@"public.movie", nil, nil, @"public.audiovisual-content"},
    {@"public.mp3", @"mp3", @"audio/mpeg", @"public.audio"},
    {@"com.microsoft.waveform-audio", @"wav", @"audio/wav", @"public.audio"},
    {@"public.mpeg-4", @"mp4", @"video/mp4", @"public.movie"},
    {@"com.apple.quicktime-movie", @"mov", @"video/quicktime", @"public.movie"},
    {@"public.archive", nil, nil, @"public.data"},
    {@"public.zip-archive", @"zip", @"application/zip", @"public.archive"},
    {@"org.gnu.gnu-zip-archive", @"gz", @"application/gzip", @"public.archive"}
};
static const MWType *mw_ut(NSString *identifier) {
    if (!identifier) return NULL;
    for (size_t j = 0; j < sizeof(mwTypes) / sizeof(*mwTypes); ++j)
        if ([mwTypes[j].identifier isEqual:identifier]) return &mwTypes[j];
    return NULL;
}
static BOOL mw_ut_conforms(NSString *child, NSString *parent) {
    if (!child || !parent) return NO;
    if ([child isEqual:parent]) return YES;
    const MWType *t = mw_ut(child);
    return t && (mw_ut_conforms(t->parent, parent) || mw_ut_conforms(t->other, parent));
}
@implementation UTType { NSString *_id; }
+ (void)load {
    UTTypePNG = [[UTType typeWithIdentifier:@"public.png"] retain]; UTTypeJPEG = [[UTType typeWithIdentifier:@"public.jpeg"] retain];
    UTTypeTIFF = [[UTType typeWithIdentifier:@"public.tiff"] retain]; UTTypeGIF = [[UTType typeWithIdentifier:@"com.compuserve.gif"] retain];
    UTTypeBMP = [[UTType typeWithIdentifier:@"com.microsoft.bmp"] retain]; UTTypeImage = [[UTType typeWithIdentifier:@"public.image"] retain];
    UTTypeData = [[UTType typeWithIdentifier:@"public.data"] retain];
    UTTypeContent = [[UTType typeWithIdentifier:@"public.content"] retain];
    UTTypeUTF8PlainText = [[UTType typeWithIdentifier:@"public.utf8-plain-text"] retain];
    UTTypeHTML = [[UTType typeWithIdentifier:@"public.html"] retain];
    UTTypeURL = [[UTType typeWithIdentifier:@"public.url"] retain];
    UTTypeSVG = [[UTType typeWithIdentifier:@"public.svg-image"] retain];
    UTTypeInternetShortcut = [[UTType typeWithIdentifier:@"com.microsoft.internet-shortcut"] retain];
    UTTypeInternetLocation = [[UTType typeWithIdentifier:@"com.apple.internet-location"] retain];
}
+ (instancetype)typeWithIdentifier:(NSString *)i { UTType *t = [[self new] autorelease]; t->_id = [i copy]; return t; }
+ (instancetype)typeWithFilenameExtension:(NSString *)ext { return [self typeWithFilenameExtension:ext conformingToType:nil]; }
+ (instancetype)typeWithMIMEType:(NSString *)mime { return [self typeWithMIMEType:mime conformingToType:nil]; }
+ (instancetype)typeWithMIMEType:(NSString *)mime conformingToType:(UTType *)parent {
    return [self typeWithTag:mime tagClass:UTTagClassMIMEType conformingToType:parent];
}
+ (instancetype)typeWithFilenameExtension:(NSString *)ext conformingToType:(UTType *)parent {
    return [self typeWithTag:ext tagClass:UTTagClassFilenameExtension conformingToType:parent];
}
+ (instancetype)typeWithTag:(NSString *)tag tagClass:(NSString *)kind conformingToType:(UTType *)parent {
    return [[self typesWithTag:tag tagClass:kind conformingToType:parent] firstObject];
}
+ (NSArray *)typesWithTag:(NSString *)tag tagClass:(NSString *)kind conformingToType:(UTType *)parent {
    BOOL mime = [kind isEqual:UTTagClassMIMEType];
    if (!tag.length || (!mime && ![kind isEqual:UTTagClassFilenameExtension])) return @[];
    tag = tag.lowercaseString;
    if (mime) {
        if ([tag isEqual:@"application/javascript"]) tag = @"text/javascript";
        if ([tag isEqual:@"text/xml"]) tag = @"application/xml";
    } else {
        if ([tag isEqual:@"jpg"]) tag = @"jpeg";
        if ([tag isEqual:@"tif"]) tag = @"tiff";
        if ([tag isEqual:@"htm"]) tag = @"html";
    }
    NSMutableArray *items = [NSMutableArray array];
    for (size_t j = 0; j < sizeof(mwTypes) / sizeof(*mwTypes); ++j) {
        const MWType *t = &mwTypes[j];
        if ([(mime ? t->mime : t->ext) isEqual:tag] && (!parent || mw_ut_conforms(t->identifier, parent.identifier)))
            [items addObject:[self typeWithIdentifier:t->identifier]];
    }
    return items;
}
- (BOOL)conformsToType:(UTType *)other { return mw_ut_conforms(_id, other.identifier); }
- (BOOL)isDeclared { return mw_ut(_id) != NULL; }
- (BOOL)isDynamic { return [_id hasPrefix:@"dyn."]; }
- (NSString *)preferredMIMEType { const MWType *t = mw_ut(_id); return t ? t->mime : nil; }
- (NSDictionary *)tags {
    NSString *ext = self.preferredFilenameExtension, *mime = self.preferredMIMEType;
    NSMutableArray *exts = [NSMutableArray array];
    if (ext) [exts addObject:ext];
    if ([ext isEqual:@"jpeg"]) [exts addObject:@"jpg"];
    if ([ext isEqual:@"tiff"]) [exts addObject:@"tif"];
    if ([ext isEqual:@"html"]) [exts addObject:@"htm"];
    return @{UTTagClassFilenameExtension: exts, UTTagClassMIMEType: mime ? @[mime] : @[]};
}
- (void)dealloc { [_id release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSString *)identifier { return _id; }
- (NSString *)preferredFilenameExtension { const MWType *t = mw_ut(_id); return t ? t->ext : nil; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[UTType class]] && [_id isEqual:((UTType *)o)->_id]; }
- (NSUInteger)hash { return _id.hash; }
- (NSString *)description { return _id; }
@end

/* File panels use the same declared type table and public filename tags as
 * UTType lookup, rather than passing a type identifier to a host extension
 * filter. nil means unrecognized; an empty result means not restrictable by
 * the known filename extensions. Keep the preferred tag first for Save. */
NSArray *mw_dialog_extensions_for_type(UTType *type) {
    NSString *identifier = type.identifier;
    if (!mw_ut(identifier)) return nil;
    if ([identifier isEqual:@"public.item"] || [identifier isEqual:@"public.data"] ||
        [identifier isEqual:@"public.content"]) return @[];
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *ext in type.tags[UTTagClassFilenameExtension])
        if (ext.length && ![result containsObject:ext]) [result addObject:ext];
    for (size_t i = 0; i < sizeof(mwTypes) / sizeof(*mwTypes); ++i) {
        const MWType *candidate = &mwTypes[i];
        if (!candidate->ext || !mw_ut_conforms(candidate->identifier, identifier)) continue;
        UTType *t = [UTType typeWithIdentifier:candidate->identifier];
        for (NSString *ext in t.tags[UTTagClassFilenameExtension])
            if (ext.length && ![result containsObject:ext]) [result addObject:ext];
    }
    return result;
}

/* a CGImageDestinationRef is this object (CFRelease releases it); the image is encoded when finalized */
@interface _MWImageDestination : NSObject { @public NSString *_path; NSMutableData *_data; NSBitmapImageFileType _type; NSBitmapImageRep *_rep; NSDictionary *_props; } @end
@implementation _MWImageDestination
- (void)dealloc { [_path release]; [_data release]; [_rep release]; [_props release]; [super dealloc]; }
@end
CFStringRef const kCGImageDestinationLossyCompressionQuality = CFSTR("kCGImageDestinationLossyCompressionQuality");
static _MWImageDestination *mw_dest(CFStringRef type) {
    NSString *t = (NSString *)type;
    if (!t) return nil;
    _MWImageDestination *d = [_MWImageDestination new];
    d->_type = [t isEqual:@"public.jpeg"] ? NSBitmapImageFileTypeJPEG : [t isEqual:@"public.tiff"] ? NSBitmapImageFileTypeTIFF
             : [t isEqual:@"com.compuserve.gif"] ? NSBitmapImageFileTypeGIF : [t isEqual:@"com.microsoft.bmp"] ? NSBitmapImageFileTypeBMP : NSBitmapImageFileTypePNG;
    return d;
}
CGImageDestinationRef CGImageDestinationCreateWithURL(CFURLRef url, CFStringRef type, size_t count, CFDictionaryRef options) {
    NSString *path = [(NSURL *)url path];
    _MWImageDestination *d = path ? mw_dest(type) : nil;
    if (d) d->_path = [path copy];
    return (CGImageDestinationRef)d;
}
/* the encoded image is appended to data when finalized */
CGImageDestinationRef CGImageDestinationCreateWithData(CFMutableDataRef data, CFStringRef type, size_t count, CFDictionaryRef options) {
    _MWImageDestination *d = data ? mw_dest(type) : nil;
    if (d) d->_data = [(NSMutableData *)data retain];
    return (CGImageDestinationRef)d;
}
void CGImageDestinationAddImage(CGImageDestinationRef d, CGImageRef image, CFDictionaryRef properties) {
    _MWImageDestination *x = (_MWImageDestination *)d;
    if (!x || !image) return;
    [x->_rep release]; x->_rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
    NSNumber *q = [(NSDictionary *)properties objectForKey:(NSString *)kCGImageDestinationLossyCompressionQuality];
    [x->_props release]; x->_props = [(q ? @{NSImageCompressionFactor: q} : @{}) retain];
}
bool CGImageDestinationFinalize(CGImageDestinationRef d) {
    _MWImageDestination *x = (_MWImageDestination *)d;
    NSData *data = x && x->_rep ? [x->_rep representationUsingType:x->_type properties:x->_props ?: @{}] : nil;
    if (!data) return false;
    if (x->_data) { [x->_data appendData:data]; return true; }
    return [data writeToFile:x->_path atomically:YES];
}

/* a CGImageSourceRef is this object: the encoded bytes, decoded (by NSBitmapImageRep) when an image is asked for */
@interface _MWImageSource : NSObject { @public NSData *_data; NSBitmapImageRep *_rep; } @end
@implementation _MWImageSource
- (void)dealloc { [_data release]; [_rep release]; [super dealloc]; }
- (NSBitmapImageRep *)rep { if (!_rep) _rep = [[NSBitmapImageRep alloc] initWithData:_data]; return _rep; }
@end
CFStringRef const kCGImagePropertyPixelWidth = CFSTR("PixelWidth"), kCGImagePropertyPixelHeight = CFSTR("PixelHeight");
CFStringRef const kCGImageSourceThumbnailMaxPixelSize = CFSTR("kCGImageSourceThumbnailMaxPixelSize");
CFStringRef const kCGImageSourceCreateThumbnailFromImageAlways = CFSTR("kCGImageSourceCreateThumbnailFromImageAlways");
CFStringRef const kCGImageSourceCreateThumbnailFromImageIfAbsent = CFSTR("kCGImageSourceCreateThumbnailFromImageIfAbsent");
CFStringRef const kCGImageSourceCreateThumbnailWithTransform = CFSTR("kCGImageSourceCreateThumbnailWithTransform");
CFStringRef const kCGImageSourceShouldCache = CFSTR("kCGImageSourceShouldCache");
CFStringRef const kCGImageSourceShouldCacheImmediately = CFSTR("kCGImageSourceShouldCacheImmediately");
CGImageSourceRef CGImageSourceCreateWithData(CFDataRef data, CFDictionaryRef options) {
    if (!data) return NULL;
    _MWImageSource *s = [_MWImageSource new];
    s->_data = [(NSData *)data copy];
    return (CGImageSourceRef)s;
}
CGImageSourceRef CGImageSourceCreateWithURL(CFURLRef url, CFDictionaryRef options) {
    NSData *d = url ? [NSData dataWithContentsOfURL:(NSURL *)url] : nil;
    return d ? CGImageSourceCreateWithData((CFDataRef)d, options) : NULL;
}
size_t CGImageSourceGetCount(CGImageSourceRef s) { return s && [(_MWImageSource *)s rep] ? 1 : 0; }   /* ponytail: one frame */
CGImageRef CGImageSourceCreateImageAtIndex(CGImageSourceRef s, size_t i, CFDictionaryRef options) {
    NSBitmapImageRep *r = s && i == 0 ? [(_MWImageSource *)s rep] : nil;
    return r ? CGImageRetain([r CGImage]) : NULL;
}
CFDictionaryRef CGImageSourceCopyPropertiesAtIndex(CGImageSourceRef s, size_t i, CFDictionaryRef options) {
    NSBitmapImageRep *r = s && i == 0 ? [(_MWImageSource *)s rep] : nil;
    if (!r) return NULL;
    return (CFDictionaryRef)[@{(NSString *)kCGImagePropertyPixelWidth: @(r.pixelsWide), (NSString *)kCGImagePropertyPixelHeight: @(r.pixelsHigh)} retain];
}
/* the image scaled down so its longer side is at most kCGImageSourceThumbnailMaxPixelSize (never up); ponytail: no EXIF
   thumbnails or orientation, so every option to make one from the image is taken as yes */
CGImageRef CGImageSourceCreateThumbnailAtIndex(CGImageSourceRef s, size_t i, CFDictionaryRef options) {
    CGImageRef full = CGImageSourceCreateImageAtIndex(s, i, options);
    if (!full) return NULL;
    double w = CGImageGetWidth(full), h = CGImageGetHeight(full), side = w > h ? w : h;
    NSNumber *max = [(NSDictionary *)options objectForKey:(NSString *)kCGImageSourceThumbnailMaxPixelSize];
    double k = max && max.doubleValue > 0 && side > max.doubleValue ? max.doubleValue / side : 1;
    if (k == 1) return full;
    size_t tw = (size_t)(w * k + 0.5) ?: 1, th = (size_t)(h * k + 0.5) ?: 1;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, tw, th, 8, tw * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
    CGContextDrawImage(c, CGRectMake(0, 0, tw, th), full);
    CGImageRef thumb = CGBitmapContextCreateImage(c);
    CGContextRelease(c); CGColorSpaceRelease(cs); CGImageRelease(full);
    return thumb;
}
