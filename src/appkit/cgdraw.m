/* cgdraw.m — CoreGraphics 2D drawing into bitmaps: affine transforms, CGPath, CGDataProvider, CGImage and bitmap
 * CGContexts (fill, stroke, clip, images), in software.
 * Device space is y-up in pixels; memory row 0 is the top, as in CG. Paths are stored in device space (transformed by the
 * CTM when they are built, like CG). Filling: scanlines with 4 sub-rows and exact horizontal coverage (antialiased),
 * nonzero or even-odd. Strokes become consistently oriented polygons (segments, joins, caps) filled nonzero.
 * Every edge is visited per sub-row
 * (fine for UI paths; an active-edge list if huge paths show up). */
#import "internal.h"
#include "cgcolorvalues.h"
#include "cggeometrymodel.h"
#include "cgdashmodel.h"
#include "cgclipmask_model.h"
#include "cglineargradient_model.h"
#include "cgtransparency_model.h"
#include "cgseparableblend_model.h"
#include "cgvectorblend_model.h"
#include "cgradial_model.h"
#define MW_STROKE_POINT CGPoint
#include "cgstroke_model.h"
#undef MW_STROKE_POINT
#include "../pixelcopy.h"
#include "cgcurvebounds.h"
#include "cgcontrolbounds.h"
#include "cgpath_rect.h"
#include "cgbitmap_sampling.h"
#include "cgimage_mask_model.h"
#include "cgshadow_model.h"
#define MW_BEZIER_POINT CGPoint
#include "bezieredit_model.h"
#include "beziertransform_model.h"
#include "cgclipreset_model.h"
#undef MW_BEZIER_POINT
#include <limits.h>
#include <stdlib.h>
#include <string.h>

/* ======================================================================= affine transforms */
CGAffineTransform CGAffineTransformConcat(CGAffineTransform a, CGAffineTransform b) {
    CGAffineTransform r = {a.a * b.a + a.b * b.c, a.a * b.b + a.b * b.d, a.c * b.a + a.d * b.c, a.c * b.b + a.d * b.d,
                           a.tx * b.a + a.ty * b.c + b.tx, a.tx * b.b + a.ty * b.d + b.ty};
    return r;
}
CGAffineTransform CGAffineTransformInvert(CGAffineTransform t) {
    CGFloat det = t.a * t.d - t.b * t.c;
    if (det == 0) return t;
    CGAffineTransform r = {t.d / det, -t.b / det, -t.c / det, t.a / det, (t.c * t.ty - t.d * t.tx) / det, (t.b * t.tx - t.a * t.ty) / det};
    return r;
}
CGAffineTransform CGAffineTransformMakeRotation(CGFloat a) { return CGAffineTransformMake(cos(a), sin(a), -sin(a), cos(a), 0, 0); }
CGAffineTransform CGAffineTransformTranslate(CGAffineTransform t, CGFloat x, CGFloat y) { return CGAffineTransformConcat(CGAffineTransformMakeTranslation(x, y), t); }
CGAffineTransform CGAffineTransformScale(CGAffineTransform t, CGFloat x, CGFloat y) { return CGAffineTransformConcat(CGAffineTransformMakeScale(x, y), t); }
CGAffineTransform CGAffineTransformRotate(CGAffineTransform t, CGFloat a) { return CGAffineTransformConcat(CGAffineTransformMakeRotation(a), t); }
bool CGAffineTransformIsIdentity(CGAffineTransform t) { return t.a == 1 && t.b == 0 && t.c == 0 && t.d == 1 && t.tx == 0 && t.ty == 0; }
bool CGAffineTransformEqualToTransform(CGAffineTransform a, CGAffineTransform b) { return !memcmp(&a, &b, sizeof a); }
CGSize CGSizeApplyAffineTransform(CGSize s, CGAffineTransform t) { return CGSizeMake(t.a * s.width + t.c * s.height, t.b * s.width + t.d * s.height); }
CGRect CGRectApplyAffineTransform(CGRect r, CGAffineTransform t) {
    if (CGRectIsNull(r)) return r;
    r = CGRectStandardize(r);
    CGPoint p[4] = {r.origin, {r.origin.x + r.size.width, r.origin.y}, {r.origin.x, r.origin.y + r.size.height},
                    {r.origin.x + r.size.width, r.origin.y + r.size.height}};
    CGFloat x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
    for (int i = 0; i < 4; i++) {
        CGPoint q = CGPointApplyAffineTransform(p[i], t);
        x0 = fmin(x0, q.x); y0 = fmin(y0, q.y); x1 = fmax(x1, q.x); y1 = fmax(y1, q.y);
    }
    return CGRectMake(x0, y0, x1 - x0, y1 - y0);
}

/* ======================================================================= CGPath */
enum { E_MOVE=MWBezierMove, E_LINE=MWBezierLine, E_QUAD=MWBezierQuad, E_CUBIC=MWBezierCubic, E_CLOSE=MWBezierClose };
typedef MWBezierElement Elem;
@interface _MWCGPath : NSObject { @public Elem *_e; size_t _n, _cap; CGPoint _start, _cur; } @end
@implementation _MWCGPath
- (void)dealloc { free(_e); [super dealloc]; }
@end
static void pelem(_MWCGPath *p, int type, int np, const CGPoint *pts, const CGAffineTransform *t) {
    if (p->_n == p->_cap) { p->_cap = p->_cap ? p->_cap * 2 : 16; p->_e = realloc(p->_e, p->_cap * sizeof(Elem)); }
    Elem *e = &p->_e[p->_n++];
    e->type = type;
    for (int i = 0; i < np; i++) e->p[i] = t ? CGPointApplyAffineTransform(pts[i], *t) : pts[i];
    if (type == E_MOVE) p->_start = e->p[0];
    if (type == E_CLOSE) p->_cur = p->_start; else if (np) p->_cur = e->p[np - 1];
}
static BOOL popen_(_MWCGPath *p) { return p->_n && p->_e[p->_n - 1].type != E_CLOSE; } /* a current point exists */
static void pmove(_MWCGPath *p, const CGAffineTransform *t, CGFloat x, CGFloat y) {
    CGPoint q = {x, y};
    if (p->_n && p->_e[p->_n - 1].type == E_MOVE) p->_n--; /* consecutive moves: the last one wins */
    pelem(p, E_MOVE, 1, &q, t);
}
static void pline(_MWCGPath *p, const CGAffineTransform *t, CGFloat x, CGFloat y) {
    CGPoint q = {x, y};
    if (!p->_n) { pelem(p, E_MOVE, 1, &q, t); return; }
    if (p->_e[p->_n - 1].type == E_CLOSE) { CGPoint s = p->_start; pelem(p, E_MOVE, 1, &s, NULL); }
    pelem(p, E_LINE, 1, &q, t);
}
static void pcurve(_MWCGPath *p, const CGAffineTransform *t, CGPoint a, CGPoint b, CGPoint c) {
    if (!p->_n) pmove(p, t, a.x, a.y);
    else if (p->_e[p->_n - 1].type == E_CLOSE) { CGPoint s = p->_start; pelem(p, E_MOVE, 1, &s, NULL); }
    CGPoint q[3] = {a, b, c};
    pelem(p, E_CUBIC, 3, q, t);
}
static void pquad(_MWCGPath *p, const CGAffineTransform *t, CGPoint a, CGPoint b) {
    if (!p->_n) pmove(p, t, a.x, a.y);
    else if (p->_e[p->_n - 1].type == E_CLOSE) { CGPoint s = p->_start; pelem(p, E_MOVE, 1, &s, NULL); }
    CGPoint q[2] = {a, b};
    pelem(p, E_QUAD, 2, q, t);
}
static void pclosepath(_MWCGPath *p) { if (popen_(p)) pelem(p, E_CLOSE, 0, NULL, NULL); }
/* arc from angle a0 sweeping s radians (signed: + counterclockwise in y-up space); connect: line from the current point */
static void parc(_MWCGPath *p, const CGAffineTransform *t, CGFloat cx, CGFloat cy, CGFloat r, CGFloat a0, CGFloat s) {
    CGFloat x = cx + r * cos(a0), y = cy + r * sin(a0);
    if (popen_(p)) pline(p, t, x, y); else pmove(p, t, x, y);
    int n = (int)ceil(fabs(s) / (M_PI / 2) - 1e-9);
    if (n < 1) return;
    CGFloat step = s / n, k = 4.0 / 3 * tan(step / 4);
    for (int i = 0; i < n; i++) {
        CGFloat t1 = a0 + i * step, t2 = t1 + step;
        CGPoint c1 = {cx + r * (cos(t1) - k * sin(t1)), cy + r * (sin(t1) + k * cos(t1))};
        CGPoint c2 = {cx + r * (cos(t2) + k * sin(t2)), cy + r * (sin(t2) - k * cos(t2))};
        CGPoint e = {cx + r * cos(t2), cy + r * sin(t2)};
        pcurve(p, t, c1, c2, e);
    }
}
static CGFloat sweep(CGFloat a0, CGFloat a1, bool clockwise) {
    CGFloat d = a1 - a0, two = 2 * M_PI;
    if (!clockwise) { if (d >= two) return two; d = fmod(d, two); if (d < 0) d += two; }
    else { if (d <= -two) return -two; d = fmod(d, two); if (d > 0) d -= two; }
    return d;
}
static void parcto(_MWCGPath *p, const CGAffineTransform *t, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat r) {
    if (!popen_(p)) { pmove(p, t, x1, y1); return; }
    /* the current point is stored transformed: bring it back to the caller's space */
    CGPoint p0 = t ? CGPointApplyAffineTransform(p->_cur, CGAffineTransformInvert(*t)) : p->_cur;
    CGFloat ux = p0.x - x1, uy = p0.y - y1, vx = x2 - x1, vy = y2 - y1;
    CGFloat lu = hypot(ux, uy), lv = hypot(vx, vy);
    if (lu < 1e-9 || lv < 1e-9 || r <= 0) { pline(p, t, x1, y1); return; }
    ux /= lu; uy /= lu; vx /= lv; vy /= lv;
    CGFloat cosang = ux * vx + uy * vy, ang = acos(fmax(-1, fmin(1, cosang)));
    if (ang < 1e-6 || fabs(ang - M_PI) < 1e-6) { pline(p, t, x1, y1); return; }
    CGFloat d = r / tan(ang / 2), bx = ux + vx, by = uy + vy, lb = hypot(bx, by), h = r / sin(ang / 2);
    CGFloat cx = x1 + bx / lb * h, cy = y1 + by / lb * h;
    CGFloat t1x = x1 + ux * d, t1y = y1 + uy * d, t2x = x1 + vx * d, t2y = y1 + vy * d;
    CGFloat a0 = atan2(t1y - cy, t1x - cx), a1 = atan2(t2y - cy, t2x - cx), s = a1 - a0;
    while (s > M_PI) s -= 2 * M_PI;
    while (s < -M_PI) s += 2 * M_PI;
    pline(p, t, t1x, t1y);
    parc(p, t, cx, cy, r, a0, s);
}
static const CGFloat KAPPA = 0.5522847498307936;
static void pcorner(_MWCGPath *p, const CGAffineTransform *t, CGPoint from, CGPoint corner, CGPoint to) {
    pcurve(p, t, CGPointMake(from.x + (corner.x - from.x) * KAPPA, from.y + (corner.y - from.y) * KAPPA),
           CGPointMake(to.x + (corner.x - to.x) * KAPPA, to.y + (corner.y - to.y) * KAPPA), to);
}
static void prect(_MWCGPath *p, const CGAffineTransform *t, CGRect r) {
    r = CGRectStandardize(r);
    CGFloat x0 = r.origin.x, y0 = r.origin.y, x1 = x0 + r.size.width, y1 = y0 + r.size.height;
    pmove(p, t, x0, y0); pline(p, t, x1, y0); pline(p, t, x1, y1); pline(p, t, x0, y1); pclosepath(p);
}
static void prounded(_MWCGPath *p, const CGAffineTransform *t, CGRect r, CGFloat rx, CGFloat ry) {
    r = CGRectStandardize(r);
    rx = fmin(fmax(rx, 0), r.size.width / 2); ry = fmin(fmax(ry, 0), r.size.height / 2);
    if (rx <= 0 || ry <= 0) { prect(p, t, r); return; }
    CGFloat x0 = r.origin.x, y0 = r.origin.y, x1 = x0 + r.size.width, y1 = y0 + r.size.height;
    pmove(p, t, x0 + rx, y0);
    pline(p, t, x1 - rx, y0); pcorner(p, t, CGPointMake(x1 - rx, y0), CGPointMake(x1, y0), CGPointMake(x1, y0 + ry));
    pline(p, t, x1, y1 - ry); pcorner(p, t, CGPointMake(x1, y1 - ry), CGPointMake(x1, y1), CGPointMake(x1 - rx, y1));
    pline(p, t, x0 + rx, y1); pcorner(p, t, CGPointMake(x0 + rx, y1), CGPointMake(x0, y1), CGPointMake(x0, y1 - ry));
    pline(p, t, x0, y0 + ry); pcorner(p, t, CGPointMake(x0, y0 + ry), CGPointMake(x0, y0), CGPointMake(x0 + rx, y0));
    pclosepath(p);
}
static void pellipse(_MWCGPath *p, const CGAffineTransform *t, CGRect r) {
    r = CGRectStandardize(r);
    CGFloat x0 = r.origin.x, y0 = r.origin.y, x1 = x0 + r.size.width, y1 = y0 + r.size.height, mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
    pmove(p, t, x1, my);
    pcorner(p, t, CGPointMake(x1, my), CGPointMake(x1, y1), CGPointMake(mx, y1));
    pcorner(p, t, CGPointMake(mx, y1), CGPointMake(x0, y1), CGPointMake(x0, my));
    pcorner(p, t, CGPointMake(x0, my), CGPointMake(x0, y0), CGPointMake(mx, y0));
    pcorner(p, t, CGPointMake(mx, y0), CGPointMake(x1, y0), CGPointMake(x1, my));
    pclosepath(p);
}
static void pappend(_MWCGPath *p, const CGAffineTransform *t, _MWCGPath *o) {
    for (size_t i = 0; i < o->_n; i++) {
        Elem *e = &o->_e[i];
        switch (e->type) {
        case E_MOVE: pmove(p, t, e->p[0].x, e->p[0].y); break;
        case E_LINE: pline(p, t, e->p[0].x, e->p[0].y); break;
        case E_QUAD: pquad(p, t, e->p[0], e->p[1]); break;
        case E_CUBIC: pcurve(p, t, e->p[0], e->p[1], e->p[2]); break;
        case E_CLOSE: pclosepath(p); break;
        }
    }
}
#define P(x) ((_MWCGPath *)(x))
CGMutablePathRef CGPathCreateMutable(void) { return (CGMutablePathRef)[[_MWCGPath alloc] init]; }
CGPathRef CGPathCreateWithRect(CGRect r, const CGAffineTransform *t) { CGMutablePathRef p = CGPathCreateMutable(); prect(P(p), t, r); return p; }
CGPathRef CGPathCreateWithEllipseInRect(CGRect r, const CGAffineTransform *t) { CGMutablePathRef p = CGPathCreateMutable(); pellipse(P(p), t, r); return p; }
CGPathRef CGPathCreateWithRoundedRect(CGRect r, CGFloat rx, CGFloat ry, const CGAffineTransform *t) { CGMutablePathRef p = CGPathCreateMutable(); prounded(P(p), t, r, rx, ry); return p; }
CGMutablePathRef CGPathCreateMutableCopy(CGPathRef o) { CGMutablePathRef p = CGPathCreateMutable(); if (o) pappend(P(p), NULL, P(o)); return p; }
CGPathRef CGPathCreateCopy(CGPathRef o) { return CGPathCreateMutableCopy(o); }
CGMutablePathRef CGPathCreateMutableCopyByTransformingPath(CGPathRef src, const CGAffineTransform *t) {
    if (!src) return NULL;
    CGMutablePathRef dst = CGPathCreateMutable();
    if (dst) pappend(P(dst), t, P(src));
    return dst;
}
CGPathRef CGPathCreateCopyByTransformingPath(CGPathRef src, const CGAffineTransform *t) {
    return CGPathCreateMutableCopyByTransformingPath(src, t);
}
static int ppointcount(int type) {
    return type == E_CUBIC ? 3 : type == E_QUAD ? 2 : type == E_CLOSE ? 0 : 1;
}
bool CGPathEqualToPath(CGPathRef a, CGPathRef b) {
    if (a == b) return true;
    if (!a || !b || P(a)->_n != P(b)->_n) return false;
    for (size_t i = 0; i < P(a)->_n; i++) {
        const Elem *x = &P(a)->_e[i], *y = &P(b)->_e[i];
        if (x->type != y->type) return false;
        for (int j = 0; j < ppointcount(x->type); j++)
            if (x->p[j].x != y->p[j].x || x->p[j].y != y->p[j].y) return false;
    }
    return true;
}
CGPathRef CGPathRetain(CGPathRef p) { if (p) [(id)p retain]; return p; }
void CGPathRelease(CGPathRef p) { if (p) [(id)p release]; }
void CGPathMoveToPoint(CGMutablePathRef p, const CGAffineTransform *t, CGFloat x, CGFloat y) { pmove(P(p), t, x, y); }
void CGPathAddLineToPoint(CGMutablePathRef p, const CGAffineTransform *t, CGFloat x, CGFloat y) { pline(P(p), t, x, y); }
void CGPathAddCurveToPoint(CGMutablePathRef p, const CGAffineTransform *t, CGFloat ax, CGFloat ay, CGFloat bx, CGFloat by, CGFloat x, CGFloat y) {
    pcurve(P(p), t, CGPointMake(ax, ay), CGPointMake(bx, by), CGPointMake(x, y));
}
void CGPathAddQuadCurveToPoint(CGMutablePathRef p, const CGAffineTransform *t, CGFloat cx, CGFloat cy, CGFloat x, CGFloat y) { pquad(P(p), t, CGPointMake(cx, cy), CGPointMake(x, y)); }
void CGPathAddArc(CGMutablePathRef p, const CGAffineTransform *t, CGFloat x, CGFloat y, CGFloat r, CGFloat a0, CGFloat a1, bool cw) { parc(P(p), t, x, y, r, a0, sweep(a0, a1, cw)); }
void CGPathAddRelativeArc(CGMutablePathRef p, const CGAffineTransform *t, CGFloat x, CGFloat y, CGFloat r, CGFloat a0, CGFloat d) { parc(P(p), t, x, y, r, a0, d); }
void CGPathAddArcToPoint(CGMutablePathRef p, const CGAffineTransform *t, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat r) { parcto(P(p), t, x1, y1, x2, y2, r); }
void CGPathAddRect(CGMutablePathRef p, const CGAffineTransform *t, CGRect r) { prect(P(p), t, r); }
void CGPathAddRects(CGMutablePathRef p, const CGAffineTransform *t, const CGRect *r, size_t n) { for (size_t i = 0; i < n; i++) prect(P(p), t, r[i]); }
void CGPathAddRoundedRect(CGMutablePathRef p, const CGAffineTransform *t, CGRect r, CGFloat rx, CGFloat ry) { prounded(P(p), t, r, rx, ry); }
void CGPathAddEllipseInRect(CGMutablePathRef p, const CGAffineTransform *t, CGRect r) { pellipse(P(p), t, r); }
void CGPathAddLines(CGMutablePathRef p, const CGAffineTransform *t, const CGPoint *pts, size_t n) {
    for (size_t i = 0; i < n; i++) { if (i) pline(P(p), t, pts[i].x, pts[i].y); else pmove(P(p), t, pts[i].x, pts[i].y); }
}
void CGPathAddPath(CGMutablePathRef p, const CGAffineTransform *t, CGPathRef o) { if (o) pappend(P(p), t, P(o)); }
void CGPathCloseSubpath(CGMutablePathRef p) { pclosepath(P(p)); }
bool CGPathIsEmpty(CGPathRef p) { return !p || !P(p)->_n; }
static MWPathRectPoint prect_vertex(const void *elements, size_t n) {
    CGPoint p=((const Elem *)elements)[n].p[0];
    return (MWPathRectPoint){p.x,p.y};
}
bool CGPathIsRect(CGPathRef path, CGRect *rect) {
    if(!path || !P(path)->_n)return false;
    const _MWCGPath *p=P(path);
    if(p->_e[0].type!=E_MOVE)return false;
    size_t n=p->_n;
    bool closed=p->_e[n-1].type==E_CLOSE;
    if(closed)--n;
    /* Exactly one polygonal subpath. A curve or another move is not a
     * rectangle even if it has the same bounding box. */
    for(size_t k=1;k<n;k++)if(p->_e[k].type!=E_LINE)return false;
    MWPathRect r;
    if(!mw_path_rect(p->_e,n,closed,prect_vertex,&r))return false;
    if(rect)*rect=CGRectMake(r.x,r.y,r.w,r.h);
    return true;
}
CGPoint CGPathGetCurrentPoint(CGPathRef p) { return p && P(p)->_n ? P(p)->_cur : CGPointZero; }
/* Internal AppKit bridge for ordinary NSBezierPath element editing. No
 * conversion of cubic control points or changes to command types. */
__attribute__((visibility("hidden"))) size_t mw_appkit_path_count(CGPathRef p) {
    return p ? P(p)->_n : 0;
}
__attribute__((visibility("hidden"))) bool mw_appkit_path_element(CGPathRef p,size_t i,int *kind,CGPoint *points){
    return p && mw_bezier_inspect(P(p)->_e,P(p)->_n,i,kind,points);
}
__attribute__((visibility("hidden"))) bool mw_appkit_path_set_element(CGMutablePathRef p,size_t i,const CGPoint *points){
    if(!p||!mw_bezier_replace(P(p)->_e,P(p)->_n,i,points))return false;
    return mw_bezier_tail(P(p)->_e,P(p)->_n,&P(p)->_start,&P(p)->_cur);
}
/* Checked output growth for ordinary derived paths. A failure discards
 * the candidate rather than mutating the source or returning a partial
 * flattened path. */
static bool mw_appkit_transform_emit(void *ctx,int type,const CGPoint *points,unsigned n){
    _MWCGPath *p=ctx;
    if(p->_n>=1048576)return false;
    for(unsigned j=0;j<n;j++)if(!mw_bezier_finite(points[j]))return false;
    if(p->_n==p->_cap){
        size_t cap=p->_cap?p->_cap*2:16;
        Elem *next=realloc(p->_e,cap*sizeof *next);if(!next)return false;
        p->_e=next;p->_cap=cap;
    }
    pelem(p,type,(int)n,points,NULL);return true;
}
__attribute__((visibility("hidden"))) CGMutablePathRef mw_appkit_path_flatten(CGPathRef p,double tolerance){
    if(!p)return NULL;
    _MWCGPath *out=[[_MWCGPath alloc]init];if(!out)return NULL;
    if(!mw_bezier_flatten(P(p)->_e,P(p)->_n,tolerance,mw_appkit_transform_emit,out)){[out release];return NULL;}
    return (CGMutablePathRef)out;
}
__attribute__((visibility("hidden"))) CGMutablePathRef mw_appkit_path_reverse(CGPathRef p){
    if(!p)return NULL;
    _MWCGPath *out=[[_MWCGPath alloc]init];if(!out)return NULL;
    if(!mw_bezier_reverse(P(p)->_e,P(p)->_n,mw_appkit_transform_emit,out)){[out release];return NULL;}
    return (CGMutablePathRef)out;
}


static CGRect pbounds(_MWCGPath *p, const CGAffineTransform *t) {
    if (!p->_n) return CGRectNull;
    MWControlAffine affine;
    if(t) affine=(MWControlAffine){t->a,t->b,t->c,t->d,t->tx,t->ty};
    MWControlBounds b=mw_control_bounds_start();
    for(size_t i=0;i<p->_n;i++) {
        const Elem *e=&p->_e[i];
        int np=ppointcount(e->type);
        for(int k=0;k<np;k++)
            mw_control_bounds_add(&b,e->p[k].x,e->p[k].y,t?&affine:NULL);
    }
    return CGRectMake(b.x0,b.y0,b.x1-b.x0,b.y1-b.y0);
}
CGRect CGPathGetBoundingBox(CGPathRef p) { return p ? pbounds(P(p),NULL) : CGRectNull; }
CGRect CGPathGetPathBoundingBox(CGPathRef path) {
    if (!path || !P(path)->_n) return CGRectNull;
    CGFloat x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
    CGPoint cur = {0,0}, start = cur;
    for (size_t i = 0; i < P(path)->_n; i++) {
        const Elem *e = &P(path)->_e[i];
        switch (e->type) {
        case E_MOVE:
            start = cur = e->p[0];
            mw_bound_point(cur.x, &x0, &x1); mw_bound_point(cur.y, &y0, &y1);
            break;
        case E_LINE:
            cur = e->p[0];
            mw_bound_point(cur.x, &x0, &x1); mw_bound_point(cur.y, &y0, &y1);
            break;
        case E_QUAD:
            mw_quad_bounds(cur.x, e->p[0].x, e->p[1].x, &x0, &x1);
            mw_quad_bounds(cur.y, e->p[0].y, e->p[1].y, &y0, &y1);
            cur = e->p[1];
            break;
        case E_CUBIC:
            mw_cubic_bounds(cur.x, e->p[0].x, e->p[1].x, e->p[2].x, &x0, &x1);
            mw_cubic_bounds(cur.y, e->p[0].y, e->p[1].y, e->p[2].y, &y0, &y1);
            cur = e->p[2];
            break;
        case E_CLOSE:
            cur = start; /* both endpoints of the closing line are already included */
            break;
        }
    }
    return CGRectMake(x0,y0,x1-x0,y1-y0);
}

/* ---------------------------------------------------------------- flattening into polylines */
typedef struct { CGPoint *p; size_t n, cap; } Poly;
typedef struct { Poly *v; size_t n, cap; char *closed; } Polys;
static void poly_pt(Poly *l, CGPoint q) {
    if (l->n && fabs(l->p[l->n - 1].x - q.x) < 1e-9 && fabs(l->p[l->n - 1].y - q.y) < 1e-9) return;
    if (l->n == l->cap) { l->cap = l->cap ? l->cap * 2 : 16; l->p = realloc(l->p, l->cap * sizeof(CGPoint)); }
    l->p[l->n++] = q;
}
static Poly *polys_new(Polys *s) {
    if (s->n == s->cap) { s->cap = s->cap ? s->cap * 2 : 8; s->v = realloc(s->v, s->cap * sizeof(Poly)); s->closed = realloc(s->closed, s->cap); }
    memset(&s->v[s->n], 0, sizeof(Poly)); s->closed[s->n] = 0;
    return &s->v[s->n++];
}
static void polys_free(Polys *s) { for (size_t i = 0; i < s->n; i++) free(s->v[i].p); free(s->v); free(s->closed); }
static int segs(CGFloat len) { int n = (int)ceil(sqrt(len)) + 1; return n > 256 ? 256 : n; }
/* tf: maps path points (device, y-up) into the rasterizer's space (pixels, y-down) */
static void flatten(_MWCGPath *p, CGAffineTransform tf, Polys *out) {
    Poly *cur = NULL;
    CGPoint last = {0, 0};
    for (size_t i = 0; i < p->_n; i++) {
        Elem *e = &p->_e[i];
        if (e->type == E_MOVE) { cur = polys_new(out); last = CGPointApplyAffineTransform(e->p[0], tf); poly_pt(cur, last); continue; }
        if (!cur) { cur = polys_new(out); poly_pt(cur, last); }
        if (e->type == E_CLOSE) { out->closed[cur - out->v] = 1; if (cur->n) last = cur->p[0]; cur = NULL; continue; }
        CGPoint a = last, b = CGPointApplyAffineTransform(e->p[0], tf);
        if (e->type == E_LINE) { poly_pt(cur, b); last = b; continue; }
        CGPoint c = CGPointApplyAffineTransform(e->p[1], tf);
        if (e->type == E_QUAD) {
            int n = segs(hypot(b.x - a.x, b.y - a.y) + hypot(c.x - b.x, c.y - b.y));
            for (int k = 1; k <= n; k++) {
                CGFloat t = (CGFloat)k / n, u = 1 - t;
                poly_pt(cur, CGPointMake(u * u * a.x + 2 * u * t * b.x + t * t * c.x, u * u * a.y + 2 * u * t * b.y + t * t * c.y));
            }
            last = c; continue;
        }
        CGPoint d = CGPointApplyAffineTransform(e->p[2], tf);
        int n = segs(hypot(b.x - a.x, b.y - a.y) + hypot(c.x - b.x, c.y - b.y) + hypot(d.x - c.x, d.y - c.y));
        for (int k = 1; k <= n; k++) {
            CGFloat t = (CGFloat)k / n, u = 1 - t;
            poly_pt(cur, CGPointMake(u * u * u * a.x + 3 * u * u * t * b.x + 3 * u * t * t * c.x + t * t * t * d.x,
                                     u * u * u * a.y + 3 * u * u * t * b.y + 3 * u * t * t * c.y + t * t * t * d.y));
        }
        last = d;
    }
}

/* ---------------------------------------------------------------- edges and coverage */
typedef struct { float x0, y0, x1, y1; int dir; } Edge;
typedef struct { Edge *e; size_t n, cap; float minx, miny, maxx, maxy; } Edges;
static void edge(Edges *E, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1) {
    if (y0 == y1 || !isfinite(x0) || !isfinite(x1) || !isfinite(y0) || !isfinite(y1)) return;
    int dir = 1;
    if (y0 > y1) { CGFloat t = x0; x0 = x1; x1 = t; t = y0; y0 = y1; y1 = t; dir = -1; }
    if (E->n == E->cap) { E->cap = E->cap ? E->cap * 2 : 64; E->e = realloc(E->e, E->cap * sizeof(Edge)); }
    E->e[E->n++] = (Edge){(float)x0, (float)y0, (float)x1, (float)y1, dir};
    if (E->n == 1) { E->minx = fminf(x0, x1); E->maxx = fmaxf(x0, x1); E->miny = y0; E->maxy = y1; }
    else { E->minx = fminf(E->minx, fminf(x0, x1)); E->maxx = fmaxf(E->maxx, fmaxf(x0, x1)); E->miny = fminf(E->miny, y0); E->maxy = fmaxf(E->maxy, y1); }
}
static void edges_poly(Edges *E, const CGPoint *p, size_t n, BOOL reverse) { /* closed polygon */
    for (size_t i = 0; i < n; i++) {
        CGPoint a = p[i], b = p[(i + 1) % n];
        if (reverse) edge(E, b.x, b.y, a.x, a.y); else edge(E, a.x, a.y, b.x, b.y);
    }
}
/* every polygon of a stroke goes in with the same orientation, so overlaps add up under the nonzero rule */
static void edges_oriented(Edges *E, const CGPoint *p, size_t n) {
    int orientation=mw_stroke_orientation(p,n);
    if(orientation)edges_poly(E,p,n,orientation<0);
}

/* ======================================================================= CGColorSpace extras, CGDataProvider, CGImage */
@interface _MWCGDataProvider : NSObject {
@public void *_info; const uint8_t *_data; size_t _size; CGDataProviderReleaseDataCallback _rel; NSData *_obj;
} @end
@implementation _MWCGDataProvider
- (void)dealloc { if (_rel) _rel(_info, _data, _size); [_obj release]; [super dealloc]; }
@end
CGDataProviderRef CGDataProviderCreateWithData(void *info, const void *data, size_t size, CGDataProviderReleaseDataCallback rel) {
    _MWCGDataProvider *p = [[_MWCGDataProvider alloc] init];
    p->_info = info; p->_data = data; p->_size = size; p->_rel = rel;
    return (CGDataProviderRef)p;
}
CGDataProviderRef CGDataProviderCreateWithCFData(CFTypeRef d) {
    _MWCGDataProvider *p = [[_MWCGDataProvider alloc] init];
    p->_obj = [(NSData *)d copy]; p->_data = [p->_obj bytes]; p->_size = [p->_obj length];
    return (CGDataProviderRef)p;
}
CFTypeRef CGDataProviderCopyData(CGDataProviderRef p) { _MWCGDataProvider *x = (id)p; return x ? (CFTypeRef)[[NSData alloc] initWithBytes:x->_data length:x->_size] : NULL; }
CGDataProviderRef CGDataProviderRetain(CGDataProviderRef p) { if (p) [(id)p retain]; return p; }
void CGDataProviderRelease(CGDataProviderRef p) { if (p) [(id)p release]; }

/* pixel layout of a bitmap (context or image): bytes per pixel and the byte offset of r, g, b, a (-1: absent) */
typedef struct { int bpp, off[4]; BOOL gray, premul, ok; } Fmt;
static Fmt fmt_of(size_t bpc, size_t bitsPerPixel, uint32_t info, size_t comps) {
    Fmt f = {0, {-1, -1, -1, -1}, NO, YES, NO};
    uint32_t alpha = info & kCGBitmapAlphaInfoMask, order = info & kCGBitmapByteOrderMask;
    if (bpc != 8) return f;
    f.premul = alpha != kCGImageAlphaLast && alpha != kCGImageAlphaFirst;
    if (bitsPerPixel == 8) {
        f.bpp = 1; f.ok = YES;
        if (alpha == kCGImageAlphaOnly) f.off[3] = 0; else { f.gray = YES; f.off[0] = f.off[1] = f.off[2] = 0; }
        return f;
    }
    if (bitsPerPixel == 16 && comps == 1) { f.bpp = 2; f.ok = YES; f.gray = YES; f.off[0] = f.off[1] = f.off[2] = 0; f.off[3] = 1; return f; }
    if (bitsPerPixel == 24) { f.bpp = 3; f.ok = YES; f.off[0] = 0; f.off[1] = 1; f.off[2] = 2; return f; }
    if (bitsPerPixel != 32) return f;
    f.bpp = 4; f.ok = YES;
    /* big-endian order: First = A R G B, Last = R G B A; 32Little reverses the bytes */
    BOOL first = alpha == kCGImageAlphaPremultipliedFirst || alpha == kCGImageAlphaFirst || alpha == kCGImageAlphaNoneSkipFirst;
    BOOL has = alpha != kCGImageAlphaNone && alpha != kCGImageAlphaNoneSkipFirst && alpha != kCGImageAlphaNoneSkipLast;
    int pos[4]; /* r g b a in big-endian order */
    if (first) { pos[3] = 0; pos[0] = 1; pos[1] = 2; pos[2] = 3; } else { pos[0] = 0; pos[1] = 1; pos[2] = 2; pos[3] = 3; }
    for (int i = 0; i < 4; i++) f.off[i] = order == kCGBitmapByteOrder32Little ? 3 - pos[i] : pos[i];
    if (!has) f.off[3] = -1;
    return f;
}
static inline void px_load(const Fmt *f, const uint8_t *p, float c[4]) { /* -> premultiplied rgba 0..1 */
    float a = f->off[3] >= 0 ? p[f->off[3]] / 255.f : 1;
    if (f->off[0] < 0) { c[0] = c[1] = c[2] = 0; c[3] = a; return; }
    float k = f->premul ? 1 : a;
    c[0] = p[f->off[0]] / 255.f * k; c[1] = p[f->off[1]] / 255.f * k; c[2] = p[f->off[2]] / 255.f * k; c[3] = a;
}
static inline uint8_t u8(float v) { return v <= 0 ? 0 : v >= 1 ? 255 : (uint8_t)(v * 255 + 0.5f); }
static inline void px_store(const Fmt *f, uint8_t *p, const float c[4]) {
    if (f->off[3] >= 0) p[f->off[3]] = u8(c[3]);
    if (f->off[0] < 0) return;
    if (f->gray) { p[f->off[0]] = u8(0.299f * c[0] + 0.587f * c[1] + 0.114f * c[2]); return; }
    p[f->off[0]] = u8(c[0]); p[f->off[1]] = u8(c[1]); p[f->off[2]] = u8(c[2]);
}

@interface _MWCGImage : NSObject {
@public size_t _w, _h, _bpc, _bpp, _bpr; uint32_t _info; Fmt _f; BOOL _mask, _interpolate, _appliedMask; CGColorRenderingIntent _intent; _MWCGDataProvider *_prov; CGColorSpaceRef _cs; const uint8_t *_px;
} @end
@implementation _MWCGImage
- (void)dealloc { [_prov release]; if (_cs) [(id)_cs release]; [super dealloc]; }
@end
size_t CGColorSpaceGetNumberOfComponents(CGColorSpaceRef s);
CGImageRef CGImageCreate(size_t w, size_t h, size_t bpc, size_t bpp, size_t bpr, CGColorSpaceRef cs, CGBitmapInfo info,
                         CGDataProviderRef prov, const CGFloat *decode, bool interpolate, CGColorRenderingIntent intent) {
    if (!prov || !w || !h) return NULL;
    _MWCGImage *i = [[_MWCGImage alloc] init];
    i->_w = w; i->_h = h; i->_bpc = bpc; i->_bpp = bpp; i->_bpr = bpr; i->_info = info;
    i->_prov = [(id)prov retain]; i->_px = i->_prov->_data;
    i->_cs = cs ? (CGColorSpaceRef)[(id)cs retain] : NULL;
    i->_f = fmt_of(bpc, bpp, info, cs ? CGColorSpaceGetNumberOfComponents(cs) : 3);
    i->_mask = (info & kCGBitmapAlphaInfoMask) == kCGImageAlphaOnly;
    i->_interpolate = interpolate;
    i->_intent = intent;
    if (!i->_f.ok) NSLog(@"scion: CGImage format not supported (%zu bpc, %zu bpp, info 0x%x): drawn as nothing", bpc, bpp, info);
    return (CGImageRef)i;
}
static void free_data(void *info, const void *data, size_t size) { free((void *)data); }
/* Check the image's actual logical crop within its retained provider.
 * These are ordinary caller-provided image bytes; never read row padding
 * or a region outside the provider. */
static bool valid_image_pixels(_MWCGImage *i) {
    if(!i||!i->_prov||!i->_px||!i->_prov->_data||!i->_f.ok||i->_bpc!=8||
       i->_w>INT_MAX||i->_h>INT_MAX||i->_f.bpp<=0)return false;
    uintptr_t base=(uintptr_t)i->_prov->_data,p=(uintptr_t)i->_px;
    if(p<base)return false;
    return mw_image_layout_valid(i->_w,i->_h,(size_t)i->_f.bpp,i->_bpr,p-base,i->_prov->_size);
}
CGImageRef CGImageMaskCreate(size_t w, size_t h, size_t bpc, size_t bpp, size_t bpr, CGDataProviderRef prov, const CGFloat *decode, bool interpolate) {
    _MWCGImage *i = (id)CGImageCreate(w, h, bpc, bpp, bpr, NULL, kCGImageAlphaOnly, prov, decode, interpolate, 0);
    /* The ordinary 8-bit stencil renderer stores coverage, already
     * inverted from mask sample values. Decode endpoints are applied once. */
    if (i && bpc == 8 && bpp == 8) {
        if(!valid_image_pixels(i)||(decode&&(!isfinite(decode[0])||!isfinite(decode[1])||
            decode[0]<0||decode[0]>1||decode[1]<0||decode[1]>1))){[i release];return NULL;}
        uint8_t *inv = malloc(w * h);
        if(!inv){[i release];return NULL;}
        for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) {
            uint8_t v=i->_px[y*bpr+x];
            inv[y*w+x]=decode?mw_image_stencil8(v,decode[0],decode[1]):mw_mask_inverse8(v);
        }
        [i->_prov release];
        i->_prov = (id)CGDataProviderCreateWithData(NULL, inv, w * h, free_data);
        i->_px = inv; i->_bpr = w;
    }
    return (CGImageRef)i;
}
/* Result samples are owned and premultiplied in the source's ordinary
 * represented RGB or gray color model; no retained foreign pixel pointer. */
static size_t maskable_components(_MWCGImage *s) {
    if(!valid_image_pixels(s)||s->_mask||s->_appliedMask||!s->_cs||s->_f.off[0]<0)return 0;
    size_t n=CGColorSpaceGetNumberOfComponents(s->_cs);
    if(n==1&&s->_f.gray)return 1;
    if(n==3&&!s->_f.gray&&s->_f.off[1]>=0&&s->_f.off[2]>=0)return 3;
    return 0;
}
static CGImageRef finish_masked_image(_MWCGImage *s,uint8_t *out,size_t stride,size_t n) {
    CGDataProviderRef p=CGDataProviderCreateWithData(NULL,out,stride*s->_h,free_data);
    if(!p){free(out);return NULL;}
    _MWCGImage *i=(id)CGImageCreate(s->_w,s->_h,8,(n+1)*8,stride,s->_cs,
                    kCGImageAlphaPremultipliedLast,p,NULL,s->_interpolate,s->_intent);
    CGDataProviderRelease(p);
    if(i)i->_appliedMask=YES;
    return (CGImageRef)i;
}
static uint8_t *new_masked_pixels(_MWCGImage *s,size_t n,size_t *stride) {
    if(s->_w>SIZE_MAX/(n+1))return NULL;
    *stride=s->_w*(n+1);
    if(s->_h>SIZE_MAX/(*stride))return NULL;
    return malloc((*stride)*s->_h);
}
static void texel(const void *image,int u,int v,float out[4]);
CGImageRef CGImageCreateWithMask(CGImageRef src,CGImageRef mask) {
    _MWCGImage *s=(id)src,*m=(id)mask;
    size_t n=maskable_components(s);
    if(!n||!valid_image_pixels(m)||m->_appliedMask)return NULL;
    if(m->_mask) { if(m->_bpp!=8||m->_f.off[3]<0)return NULL; }
    else if(!m->_cs||CGColorSpaceGetNumberOfComponents(m->_cs)!=1||!m->_f.gray||
            m->_f.off[3]>=0||m->_bpp!=8)return NULL;
    size_t stride;uint8_t *out=new_masked_pixels(s,n,&stride);if(!out)return NULL;
    Fmt f=fmt_of(8,(n+1)*8,kCGImageAlphaPremultipliedLast,n);
    bool nearest=!m->_interpolate;
    for(size_t y=0;y<s->_h;y++)for(size_t x=0;x<s->_w;x++){
        float rgba[4],coverage[4];
        px_load(&s->_f,s->_px+y*s->_bpr+x*s->_f.bpp,rgba);
        mw_bitmap_sample(m,texel,(x+.5)*(double)m->_w/s->_w,
                         (y+.5)*(double)m->_h/s->_h,nearest,coverage);
        mw_image_apply_alpha(rgba,m->_mask?coverage[3]:coverage[0]);
        px_store(&f,out+y*stride+x*(n+1),rgba);
    }
    return finish_masked_image(s,out,stride,n);
}
CGImageRef CGImageCreateWithMaskingColors(CGImageRef src,const CGFloat *components) {
    _MWCGImage *s=(id)src;size_t n=maskable_components(s);
    if(!n||s->_f.off[3]>=0||!mw_image_key_bounds(components,n))return NULL;
    size_t stride;uint8_t *out=new_masked_pixels(s,n,&stride);if(!out)return NULL;
    Fmt f=fmt_of(8,(n+1)*8,kCGImageAlphaPremultipliedLast,n);
    for(size_t y=0;y<s->_h;y++)for(size_t x=0;x<s->_w;x++){
        const uint8_t *p=s->_px+y*s->_bpr+x*s->_f.bpp;float rgba[4]={0};
        if(!mw_image_key_matches(p,s->_f.off,components,n))px_load(&s->_f,p,rgba);
        px_store(&f,out+y*stride+x*(n+1),rgba);
    }
    return finish_masked_image(s,out,stride,n);
}
CGImageRef CGImageCreateWithImageInRect(CGImageRef src, CGRect r) {
    _MWCGImage *s = (id)src;
    if (!s) return NULL;
    r = CGRectIntegral(CGRectIntersection(CGRectStandardize(r), CGRectMake(0, 0, s->_w, s->_h)));
    if (CGRectIsEmpty(r) || !s->_f.ok) return NULL;
    _MWCGImage *i = (id)CGImageCreate((size_t)r.size.width, (size_t)r.size.height, s->_bpc, s->_bpp, s->_bpr, s->_cs, s->_info, (CGDataProviderRef)s->_prov, NULL, s->_interpolate, s->_intent);
    i->_px = s->_px + (size_t)r.origin.y * s->_bpr + (size_t)r.origin.x * s->_f.bpp;
    i->_mask = s->_mask; i->_appliedMask=s->_appliedMask;
    return (CGImageRef)i;
}
CGImageRef CGImageCreateCopy(CGImageRef i) { return i ? (CGImageRef)[(id)i retain] : NULL; }
CGImageRef CGImageCreateCopyWithColorSpace(CGImageRef image, CGColorSpaceRef cs) {
    _MWCGImage *s = (id)image;
    if (!s || s->_mask || !s->_cs || !cs ||
        CGColorSpaceGetNumberOfComponents(s->_cs) != CGColorSpaceGetNumberOfComponents(cs)) return NULL;
    // Reinterpret existing samples without converting them. Preserve the
    // original provider and the actual image pointer: a cropped image may
    // start partway through a padded row of its retained provider.
    _MWCGImage *i = [[_MWCGImage alloc] init];
    if (!i) return NULL;
    i->_w = s->_w; i->_h = s->_h; i->_bpc = s->_bpc; i->_bpp = s->_bpp; i->_bpr = s->_bpr;
    i->_info = s->_info; i->_f = s->_f; i->_mask = s->_mask; i->_appliedMask=s->_appliedMask; i->_interpolate = s->_interpolate; i->_intent = s->_intent;
    i->_prov = [s->_prov retain]; i->_px = s->_px;
    i->_cs = CGColorSpaceRetain(cs);
    return (CGImageRef)i;
}
CGImageRef CGImageRetain(CGImageRef i) { if (i) [(id)i retain]; return i; }
void CGImageRelease(CGImageRef i) { if (i) [(id)i release]; }
#define I(x) ((_MWCGImage *)(x))
size_t CGImageGetWidth(CGImageRef i) { return i ? I(i)->_w : 0; }
size_t CGImageGetHeight(CGImageRef i) { return i ? I(i)->_h : 0; }
size_t CGImageGetBytesPerRow(CGImageRef i) { return i ? I(i)->_bpr : 0; }
size_t CGImageGetBitsPerPixel(CGImageRef i) { return i ? I(i)->_bpp : 0; }
size_t CGImageGetBitsPerComponent(CGImageRef i) { return i ? I(i)->_bpc : 0; }
CGBitmapInfo CGImageGetBitmapInfo(CGImageRef i) { return i ? I(i)->_info : 0; }
CGImageAlphaInfo CGImageGetAlphaInfo(CGImageRef i) { return i ? I(i)->_info & kCGBitmapAlphaInfoMask : 0; }
CGDataProviderRef CGImageGetDataProvider(CGImageRef i) { return i ? (CGDataProviderRef)I(i)->_prov : NULL; }
CGColorSpaceRef CGImageGetColorSpace(CGImageRef i) { return i ? I(i)->_cs : NULL; }
bool CGImageIsMask(CGImageRef i) { return i && I(i)->_mask; }
bool CGImageGetShouldInterpolate(CGImageRef i) { return i && I(i)->_interpolate; }
/* Metadata survives image creation, cropping, and color-space relabeling.
 * This does not assert that the current 8-bit renderer performs ICC/gamut
 * mapping. Image masks have the documented default intent. */
CGColorRenderingIntent CGImageGetRenderingIntent(CGImageRef i) {
    return i && !I(i)->_mask ? I(i)->_intent : kCGRenderingIntentDefault;
}

/* Immutable ordinary gradient with owned normalized stop components and
 * retained represented color space. */
@interface _MWCGGradient : NSObject {
@public CGColorSpaceRef space; MWGradientStop *stops; size_t count;
} @end
@implementation _MWCGGradient
- (void)dealloc { CGColorSpaceRelease(space); free(stops); [super dealloc]; }
@end
CGGradientRef CGGradientCreateWithColorComponents(CGColorSpaceRef space,const CGFloat *components,
                                                  const CGFloat *locations,size_t count){
    size_t n=CGColorSpaceGetNumberOfComponents(space);
    if(!space||!components||count<2||(n!=1&&n!=3)||count>SIZE_MAX/sizeof(MWGradientStop))return NULL;
    _MWCGGradient *g=[[_MWCGGradient alloc] init];if(!g)return NULL;
    g->stops=malloc(count*sizeof *g->stops);
    if(!g->stops||!mw_gradient_stops(g->stops,components,locations,count,n)){[g release];return NULL;}
    g->count=count;g->space=CGColorSpaceRetain(space);return (CGGradientRef)g;
}
CGGradientRef CGGradientRetain(CGGradientRef g){if(g)[(id)g retain];return g;}
void CGGradientRelease(CGGradientRef g){if(g)[(id)g release];}

/* ======================================================================= CGContext */
typedef struct GState {
    CGAffineTransform ctm;
    float fill[4], stroke[4];          /* straight rgba */
    CGColorSpaceRef fillSpace, strokeSpace; /* explicit spaces, owned by this state */
    size_t fillComponents, strokeComponents; /* implicit device models when space is NULL */
    CGFloat alpha, lw, miter;
    double shadowDX, shadowDY, shadowBlur; float shadow[4]; /* straight RGBA */
    NSData *dash; CGFloat dashPhase;  /* immutable user-space dash pattern */
    int cap, join, blend, interp;
    BOOL aa;
    int cx0, cy0, cx1, cy1;            /* clip box, pixels (y down), half-open */
    uint8_t *mask;                     /* clip coverage (w * h), NULL = the box only */
    CGAffineTransform textm;           /* text matrix and position (glyphs: draw.m) */
    int textmode;
    NSFont *font;                     /* owned per saved graphics state */
    CGFloat fontSize;
    BOOL shouldSubpixelPosition, shouldSubpixelQuantize;
    struct GState *prev;
} GState;
typedef struct CGGroup {
    uint8_t *pixels, *parentData;
    size_t parentStride;
    Fmt parentFormat;
    GState *drawing;
    struct CGGroup *prev;
} CGGroup;
@interface _MWCGContext : NSObject {
@public uint8_t *_data; size_t _w, _h, _bpr, _bpc, _bitsPP; uint32_t _info; Fmt _f; BOOL _owns; BOOL _allowsAntialiasing, _allowsSubpixelPosition, _allowsSubpixelQuantize; GState *_gs; _MWCGPath *_path; CGColorSpaceRef _cs;
    uint8_t *_baseData; size_t _baseStride; CGGroup *_groups; unsigned _failedGroupDepth;
} @end
@implementation _MWCGContext
- (void)dealloc {
    while (_gs) {
        GState *p = _gs->prev; [_gs->font release]; [_gs->dash release];
        CGColorSpaceRelease(_gs->fillSpace); CGColorSpaceRelease(_gs->strokeSpace);
        free(_gs->mask); free(_gs); _gs = p;
    }
    [_path release];
    CGColorSpaceRelease(_cs);
    while (_groups) { CGGroup *p = _groups->prev; free(_groups->pixels); free(_groups); _groups = p; }
    if (_owns) free(_baseData);
    [super dealloc];
}
@end
#define C(x) ((_MWCGContext *)(x))

CGContextRef CGBitmapContextCreate(void *data, size_t w, size_t h, size_t bpc, size_t bpr, CGColorSpaceRef cs, uint32_t info) {
    size_t comps = cs ? CGColorSpaceGetNumberOfComponents(cs) : 0;
    uint32_t alpha = info & kCGBitmapAlphaInfoMask;
    size_t bitsPP = alpha == kCGImageAlphaOnly ? bpc : comps == 1 ? bpc * (alpha == kCGImageAlphaNone ? 1 : 2) : bpc * 4;
    Fmt f = fmt_of(bpc, bitsPP, info, comps ? comps : 1);
    if (!w || !h || !f.ok || (comps == 3 && f.bpp != 4)) { NSLog(@"scion: CGBitmapContextCreate: format not supported (%zu bpc, info 0x%x)", bpc, info); return NULL; }
    _MWCGContext *c = [[_MWCGContext alloc] init];
    c->_w = w; c->_h = h; c->_bpc = bpc; c->_bitsPP = bitsPP; c->_info = info; c->_f = f;
    // Preserve the caller's declared space through snapshots and the context
    // lifetime. Alpha-only samples have no color space. Keep the existing
    // effective DeviceRGB interpretation of legacy nil-space RGB bitmaps.
    c->_cs = alpha == kCGImageAlphaOnly ? NULL : cs ? CGColorSpaceRetain(cs) : CGColorSpaceCreateDeviceRGB();
    c->_bpr = bpr ? bpr : w * f.bpp;
    if (data) c->_data = data; else { c->_data = calloc(c->_bpr, h); c->_owns = YES; }
    if (!c->_data) { /* out of memory: no context (drawing into it would write through NULL) */
        fprintf(stderr, "scion: CGBitmapContextCreate: out of memory for %zux%zu\n", w, h);
        [c release]; return NULL;
    }
    c->_baseData = c->_data; c->_baseStride = c->_bpr;
    GState *g = calloc(1, sizeof *g);
    if (!g) { [c release]; return NULL; }
    g->ctm = CGAffineTransformIdentity; g->fill[3] = g->stroke[3] = 1; g->alpha = 1; g->lw = 1; g->miter = 10; g->aa = YES;
    g->fillComponents = g->strokeComponents = 1; /* initial device gray, opaque black */
    g->cx1 = (int)w; g->cy1 = (int)h; g->textm = CGAffineTransformIdentity;
    g->fontSize=12; g->shouldSubpixelPosition=YES; g->shouldSubpixelQuantize=YES;
    c->_allowsAntialiasing=YES; c->_allowsSubpixelPosition=YES; c->_allowsSubpixelQuantize=YES;
    c->_gs = g;
    c->_path = [[_MWCGPath alloc] init];
    return (CGContextRef)c;
}
void *CGBitmapContextGetData(CGContextRef c) { return c ? C(c)->_baseData : NULL; }
size_t CGBitmapContextGetWidth(CGContextRef c) { return c ? C(c)->_w : 0; }
size_t CGBitmapContextGetHeight(CGContextRef c) { return c ? C(c)->_h : 0; }
size_t CGBitmapContextGetBytesPerRow(CGContextRef c) { return c ? C(c)->_baseStride : 0; }
size_t CGBitmapContextGetBitsPerComponent(CGContextRef c) { return c ? C(c)->_bpc : 0; }
size_t CGBitmapContextGetBitsPerPixel(CGContextRef c) { return c ? C(c)->_bitsPP : 0; }
CGBitmapInfo CGBitmapContextGetBitmapInfo(CGContextRef c) { return c ? C(c)->_info : 0; }
CGImageAlphaInfo CGBitmapContextGetAlphaInfo(CGContextRef c) { return c ? C(c)->_info & kCGBitmapAlphaInfoMask : kCGImageAlphaNone; }
CGColorSpaceRef CGBitmapContextGetColorSpace(CGContextRef c) { return c ? C(c)->_cs : NULL; }
CGImageRef CGBitmapContextCreateImage(CGContextRef c) {
    if (!c) return NULL;
    _MWCGContext *x = C(c);
    NSData *d = [[NSData alloc] initWithBytes:x->_baseData length:x->_baseStride * x->_h];
    CGDataProviderRef p = CGDataProviderCreateWithCFData((CFTypeRef)d);
    [d release];
    CGImageRef i = CGImageCreate(x->_w, x->_h, x->_bpc, x->_bitsPP, x->_baseStride, x->_cs, x->_info, p, NULL, true, 0);
    CGDataProviderRelease(p);
    return i;
}
CGContextRef CGContextRetain(CGContextRef c) { if (c) [(id)c retain]; return c; }
void CGContextRelease(CGContextRef c) { if (c) [(id)c release]; }
void CGContextFlush(CGContextRef c) { }
void CGContextSynchronize(CGContextRef c) { }

/* ---------------------------------------------------------------- graphics state */
static GState *save_state(_MWCGContext *x) {
    GState *g = malloc(sizeof *g); if (!g) return NULL;
    *g = *x->_gs;
    if (g->mask) {
        if (x->_w > SIZE_MAX / x->_h) { free(g); return NULL; }
        size_t n = x->_w * x->_h;
        g->mask = malloc(n);
        if (!g->mask) { free(g); return NULL; }
        memcpy(g->mask, x->_gs->mask, n);
    }
    [g->font retain]; [g->dash retain];
    CGColorSpaceRetain(g->fillSpace); CGColorSpaceRetain(g->strokeSpace);
    g->prev = x->_gs; x->_gs = g; return g;
}
static void restore_state(_MWCGContext *x) {
    GState *g = x->_gs; x->_gs = g->prev;
    [g->font release]; [g->dash release];
    CGColorSpaceRelease(g->fillSpace); CGColorSpaceRelease(g->strokeSpace);
    free(g->mask); free(g);
}
void CGContextSaveGState(CGContextRef c) { if (c) save_state(C(c)); }
void CGContextRestoreGState(CGContextRef c) {
    if (!c || !C(c)->_gs->prev) return;
    _MWCGContext *x = C(c);
    if (x->_groups && x->_gs == x->_groups->drawing) return;
    restore_state(x);
}
#define G (C(c)->_gs)
/* The allow gate belongs to the CGContext, whereas shouldAntialias is
 * graphics state and is restored by CGContextRestoreGState. */
static BOOL ctx_antialias(_MWCGContext *x) {
    return x->_allowsAntialiasing && x->_gs->aa;
}
/* text state (the glyphs are drawn by draw.m) */
void CGContextSetTextMatrix(CGContextRef c, CGAffineTransform t) { if (c) G->textm = t; }
CGAffineTransform CGContextGetTextMatrix(CGContextRef c) { return c ? G->textm : CGAffineTransformIdentity; }
/* the text position is the text matrix's translation, as in CG */
void CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y) { if (c) { G->textm.tx = x; G->textm.ty = y; } }
CGPoint CGContextGetTextPosition(CGContextRef c) { return c ? CGPointMake(G->textm.tx, G->textm.ty) : CGPointZero; }
void CGContextSetTextDrawingMode(CGContextRef c, CGTextDrawingMode m) { if (c) G->textmode = (int)m; }
void CGContextSetCharacterSpacing(CGContextRef c, CGFloat s) { }
/* CGContext keeps face and point size independently. NSFont's AppKit
 * setter supplies both; the CGFont bridge supplies only the face. */
void CGContextSetFont(CGContextRef c, CGFontRef f) {
    if (!c) return;
    NSFont *font=[(NSFont*)f retain]; [G->font release]; G->font=font;
}
void CGContextSetFontSize(CGContextRef c, CGFloat s) { if(c && isfinite(s) && s>0) G->fontSize=s; }
void *_mwCGContextFont(CGContextRef c) {
    if(!c)return NULL;
    if(!G->font)return [NSFont systemFontOfSize:G->fontSize];
    if(G->font.pointSize==G->fontSize)return G->font;
    return [NSFont fontWithDescriptor:G->font.fontDescriptor size:G->fontSize] ?: G->font;
}
void _mwCGContextSetFont(CGContextRef c, void *f) {
    CGContextSetFont(c,(CGFontRef)f);
    if(f)CGContextSetFontSize(c,[(NSFont*)f pointSize]);
}
/* Allows flags are context attributes, whereas Should flags are saved state. */
void CGContextSetAllowsFontSubpixelPositioning(CGContextRef c, bool f) { if(c)C(c)->_allowsSubpixelPosition=f; }
void CGContextSetShouldSubpixelPositionFonts(CGContextRef c, bool f) { if(c)G->shouldSubpixelPosition=f; }
void CGContextSetAllowsFontSubpixelQuantization(CGContextRef c, bool f) { if(c)C(c)->_allowsSubpixelQuantize=f; }
void CGContextSetShouldSubpixelQuantizeFonts(CGContextRef c, bool f) { if(c)G->shouldSubpixelQuantize=f; }
/* Quantize the glyph origin in device space, not its outline. The software
 * renderer uses grayscale coverage, not display-specific LCD components. */
CGAffineTransform _mwCGContextFontOrigin(CGContextRef c, CGAffineTransform m) {
    if(!c)return m;
    CGFloat det=G->ctm.a*G->ctm.d-G->ctm.b*G->ctm.c;
    if(!isfinite(det)||det==0)return m;
    BOOL subpixel=ctx_antialias(C(c)) && G->shouldSubpixelPosition && C(c)->_allowsSubpixelPosition;
    CGFloat step=subpixel ? ((G->shouldSubpixelQuantize && C(c)->_allowsSubpixelQuantize)?4:0) : 1;
    if(!step)return m;
    CGPoint q=CGPointApplyAffineTransform(CGPointMake(m.tx,m.ty),G->ctm);
    if(!isfinite(q.x)||!isfinite(q.y))return m;
    CGPoint p=CGPointApplyAffineTransform(CGPointMake(round(q.x*step)/step,round(q.y*step)/step),CGAffineTransformInvert(G->ctm));
    m.tx=p.x;m.ty=p.y;return m;
}
void CGContextConcatCTM(CGContextRef c, CGAffineTransform t) { if (c) G->ctm = CGAffineTransformConcat(t, G->ctm); }
void CGContextTranslateCTM(CGContextRef c, CGFloat x, CGFloat y) { CGContextConcatCTM(c, CGAffineTransformMakeTranslation(x, y)); }
void CGContextScaleCTM(CGContextRef c, CGFloat x, CGFloat y) { CGContextConcatCTM(c, CGAffineTransformMakeScale(x, y)); }
void CGContextRotateCTM(CGContextRef c, CGFloat a) { CGContextConcatCTM(c, CGAffineTransformMakeRotation(a)); }
CGAffineTransform CGContextGetCTM(CGContextRef c) { return c ? G->ctm : CGAffineTransformIdentity; }
void _mwCGContextSetCTM(CGContextRef c, CGAffineTransform t) { if (c) G->ctm = t; }
CGAffineTransform CGContextGetUserSpaceToDeviceSpaceTransform(CGContextRef c) { return CGContextGetCTM(c); }
CGSize CGContextConvertSizeToDeviceSpace(CGContextRef c, CGSize s) { return CGSizeApplyAffineTransform(s, CGContextGetCTM(c)); }
CGSize CGContextConvertSizeToUserSpace(CGContextRef c, CGSize s) { return CGSizeApplyAffineTransform(s, CGAffineTransformInvert(CGContextGetCTM(c))); }
CGPoint CGContextConvertPointToDeviceSpace(CGContextRef c, CGPoint p) { return CGPointApplyAffineTransform(p, CGContextGetCTM(c)); }
CGPoint CGContextConvertPointToUserSpace(CGContextRef c, CGPoint p) { return CGPointApplyAffineTransform(p, CGAffineTransformInvert(CGContextGetCTM(c))); }
CGRect CGContextConvertRectToDeviceSpace(CGContextRef c, CGRect r) { return CGRectApplyAffineTransform(r, CGContextGetCTM(c)); }
CGRect CGContextConvertRectToUserSpace(CGContextRef c, CGRect r) { return CGRectApplyAffineTransform(r, CGAffineTransformInvert(CGContextGetCTM(c))); }
static void setc(float *d, CGFloat r, CGFloat g, CGFloat b, CGFloat a) { d[0] = r; d[1] = g; d[2] = b; d[3] = a; }
/* Keep fill and stroke spaces independently in graphics state. Device
 * convenience calls need no allocated space object; explicit and CGColor
 * spaces are retained. Existing rendering keeps its RGB/gray working model. */
static BOOL set_color_space(CGColorSpaceRef *slot, size_t *count, CGColorSpaceRef space) {
    size_t n = CGColorSpaceGetNumberOfComponents(space);
    if (n != 1 && n != 3) return NO;
    if (*slot != space) {
        CGColorSpaceRetain(space); CGColorSpaceRelease(*slot); *slot = space;
    }
    *count = n;
    return YES;
}
static void set_device_space(CGColorSpaceRef *slot, size_t *count, size_t n) {
    CGColorSpaceRelease(*slot); *slot = NULL; *count = n;
}
static void setcg(float *d, CGColorSpaceRef *slot, size_t *count, CGColorRef col) {
    if (col && set_color_space(slot,count,CGColorGetColorSpace(col)) &&
        mw_cg_components_to_rgba(d,CGColorGetComponents(col),*count)) return;
    setc(d, 0, 0, 0, col ? 1 : 0);
}
void CGContextSetRGBFillColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (c) { set_device_space(&G->fillSpace,&G->fillComponents,3); setc(G->fill,r,g,b,a); }
}
void CGContextSetRGBStrokeColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    if (c) { set_device_space(&G->strokeSpace,&G->strokeComponents,3); setc(G->stroke,r,g,b,a); }
}
void CGContextSetGrayFillColor(CGContextRef c, CGFloat w, CGFloat a) {
    if (c) { set_device_space(&G->fillSpace,&G->fillComponents,1); setc(G->fill,w,w,w,a); }
}
void CGContextSetGrayStrokeColor(CGContextRef c, CGFloat w, CGFloat a) {
    if (c) { set_device_space(&G->strokeSpace,&G->strokeComponents,1); setc(G->stroke,w,w,w,a); }
}
void CGContextSetFillColorWithColor(CGContextRef c, CGColorRef k) {
    if (c) setcg(G->fill,&G->fillSpace,&G->fillComponents,k);
}
void CGContextSetStrokeColorWithColor(CGContextRef c, CGColorRef k) {
    if (c) setcg(G->stroke,&G->strokeSpace,&G->strokeComponents,k);
}
void CGContextSetFillColor(CGContextRef c, const CGFloat *k) {
    if (c && k) mw_cg_components_to_rgba(G->fill,k,G->fillComponents);
}
void CGContextSetStrokeColor(CGContextRef c, const CGFloat *k) {
    if (c && k) mw_cg_components_to_rgba(G->stroke,k,G->strokeComponents);
}
void CGContextSetFillColorSpace(CGContextRef c, CGColorSpaceRef s) {
    if (c && set_color_space(&G->fillSpace,&G->fillComponents,s)) setc(G->fill,0,0,0,1);
}
void CGContextSetStrokeColorSpace(CGContextRef c, CGColorSpaceRef s) {
    if (c && set_color_space(&G->strokeSpace,&G->strokeComponents,s)) setc(G->stroke,0,0,0,1);
}
void CGContextSetAlpha(CGContextRef c, CGFloat a) { if (c) G->alpha = fmax(0, fmin(1, a)); }
void CGContextSetLineWidth(CGContextRef c, CGFloat w) { if (c) G->lw = fmax(0, w); }
void CGContextSetLineCap(CGContextRef c, CGLineCap k) { if (c) G->cap = k; }
void CGContextSetLineJoin(CGContextRef c, CGLineJoin j) { if (c) G->join = j; }
void CGContextSetMiterLimit(CGContextRef c, CGFloat m) { if (c) G->miter = m; }
void CGContextSetLineDash(CGContextRef c, CGFloat phase, const CGFloat *l, size_t n) {
    if (!c) return;
    NSData *dash = nil;
    if (n) {
        if (n > SIZE_MAX/sizeof(CGFloat) || !isfinite(phase) || !mw_dash_period(l,n)) return;
        dash = [[NSData alloc] initWithBytes:l length:n*sizeof(CGFloat)];
        if (!dash) return;
    }
    [G->dash release]; G->dash = dash; G->dashPhase = n ? phase : 0;
}
void CGContextSetShouldAntialias(CGContextRef c, bool f) { if (c) G->aa = f; }
__attribute__((visibility("hidden"))) bool _mwCGContextShouldAntialias(CGContextRef c) { return c ? G->aa : true; }
void CGContextSetAllowsAntialiasing(CGContextRef c, bool f) { if (c) C(c)->_allowsAntialiasing = f; }
void CGContextSetShouldSmoothFonts(CGContextRef c, bool f) { }
void CGContextSetAllowsFontSmoothing(CGContextRef c, bool f) { }
void CGContextSetInterpolationQuality(CGContextRef c, CGInterpolationQuality q) { if (c) G->interp = q; }
CGInterpolationQuality CGContextGetInterpolationQuality(CGContextRef c) { return c ? G->interp : 0; }
void CGContextSetBlendMode(CGContextRef c, CGBlendMode m) { if (c) G->blend = m; }
__attribute__((visibility("hidden"))) CGBlendMode _mwCGContextBlendMode(CGContextRef c) { return c ? G->blend : kCGBlendModeNormal; }
/* Quartz offset/blur are in default user space, independent of custom
 * CTM. The software surface's rows run downwards. */
void CGContextSetShadow(CGContextRef c, CGSize o, CGFloat b) {
    if(!c||!isfinite(o.width)||!isfinite(o.height)||!isfinite(b))return;
    G->shadowDX=o.width;G->shadowDY=-o.height;G->shadowBlur=fmax(0,b);
    setc(G->shadow,0,0,0,1./3.);
}
void CGContextSetShadowWithColor(CGContextRef c, CGSize o, CGFloat b, CGColorRef k) {
    if(!c)return;
    if(!k){G->shadow[3]=0;return;}
    if(!isfinite(o.width)||!isfinite(o.height)||!isfinite(b))return;
    size_t n=CGColorGetNumberOfComponents(k);
    if(n!=2&&n!=4)return;
    if(!mw_cg_components_to_rgba(G->shadow,CGColorGetComponents(k),n-1))return;
    G->shadowDX=o.width;G->shadowDY=-o.height;G->shadowBlur=fmax(0,b);
}
static bool shadow_enabled(_MWCGContext *x) {
    return x->_gs->shadow[3]>0&&x->_gs->alpha>0&&x->_gs->blend!=kCGBlendModeClear;
}
void CGContextSetFlatness(CGContextRef c, CGFloat f) { }

/* ---------------------------------------------------------------- the current path (device space) */
void CGContextBeginPath(CGContextRef c) { if (c) C(c)->_path->_n = 0; }
void CGContextClosePath(CGContextRef c) { if (c) pclosepath(C(c)->_path); }
void CGContextMoveToPoint(CGContextRef c, CGFloat x, CGFloat y) { if (c) pmove(C(c)->_path, &G->ctm, x, y); }
void CGContextAddLineToPoint(CGContextRef c, CGFloat x, CGFloat y) { if (c) pline(C(c)->_path, &G->ctm, x, y); }
void CGContextAddCurveToPoint(CGContextRef c, CGFloat ax, CGFloat ay, CGFloat bx, CGFloat by, CGFloat x, CGFloat y) {
    if (c) pcurve(C(c)->_path, &G->ctm, CGPointMake(ax, ay), CGPointMake(bx, by), CGPointMake(x, y));
}
void CGContextAddQuadCurveToPoint(CGContextRef c, CGFloat cx, CGFloat cy, CGFloat x, CGFloat y) { if (c) pquad(C(c)->_path, &G->ctm, CGPointMake(cx, cy), CGPointMake(x, y)); }
void CGContextAddArc(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, CGFloat a0, CGFloat a1, int cw) { if (c) parc(C(c)->_path, &G->ctm, x, y, r, a0, sweep(a0, a1, cw)); }
void CGContextAddArcToPoint(CGContextRef c, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat r) { if (c) parcto(C(c)->_path, &G->ctm, x1, y1, x2, y2, r); }
void CGContextAddRect(CGContextRef c, CGRect r) { if (c) prect(C(c)->_path, &G->ctm, r); }
void CGContextAddRects(CGContextRef c, const CGRect *r, size_t n) { for (size_t i = 0; i < n; i++) CGContextAddRect(c, r[i]); }
void CGContextAddEllipseInRect(CGContextRef c, CGRect r) { if (c) pellipse(C(c)->_path, &G->ctm, r); }
void CGContextAddPath(CGContextRef c, CGPathRef p) { if (c && p) pappend(C(c)->_path, &G->ctm, P(p)); }
void CGContextAddLines(CGContextRef c, const CGPoint *pts, size_t n) { if (c) CGPathAddLines((CGMutablePathRef)C(c)->_path, &G->ctm, pts, n); }
bool CGContextIsPathEmpty(CGContextRef c) { return !c || !C(c)->_path->_n; }
CGPoint CGContextGetPathCurrentPoint(CGContextRef c) { return c && C(c)->_path->_n ? CGContextConvertPointToUserSpace(c, C(c)->_path->_cur) : CGPointZero; }
CGRect CGContextGetPathBoundingBox(CGContextRef c) {
    if(!c)return CGRectNull;
    /* The path is stored in device space. Recover each actual control
     * point in current user space before taking its bounds: transforming
     * the device-space AABB instead overestimates rotated/sheared paths. */
    CGAffineTransform inv=CGAffineTransformInvert(G->ctm);
    return pbounds(C(c)->_path,&inv);
}
CGPathRef CGContextCopyPath(CGContextRef c) {
    if (!c) return NULL;
    CGAffineTransform inv = CGAffineTransformInvert(G->ctm);
    CGMutablePathRef p = CGPathCreateMutable(); pappend(P(p), &inv, C(c)->_path); return p;
}

/* ---------------------------------------------------------------- rasterizing */
static CGAffineTransform to_pixels(_MWCGContext *x) { return CGAffineTransformMake(1, 0, 0, -1, 0, (CGFloat)x->_h); } /* device y-up -> rows */
typedef struct Paint Paint;
struct Paint {
    void (*at)(const Paint *, int x, int y, float out[4]); /* premultiplied source at a pixel; NULL = solid */
    float solid[4];
    _MWCGImage *img; CGAffineTransform inv; BOOL nearest; float tint[4];
    const _MWCGGradient *gradient; MWGradientProjection projection;
    const uint8_t *groupPixels; size_t groupW,groupH;
};
enum { S = 4 }; /* sub-rows per pixel row */
typedef void (*Sink)(_MWCGContext *, int y, int x0, int x1, const float *cov, void *ctx);
/* coverage of the shape (edges, pixel space) row by row, inside the clip box */
static void raster(_MWCGContext *x, Edges *E, BOOL eo, BOOL aa, Sink sink, void *ctx) {
    GState *g = x->_gs;
    if (!E->n || x->_failedGroupDepth) return;
    double ly=fmax(floor(E->miny),g->cy0),hy=fmin(ceil(E->maxy),g->cy1);
    double lx=fmax(floor(E->minx),g->cx0),hx=fmin(ceil(E->maxx)+1,g->cx1);
    if(!isfinite(ly)||!isfinite(hy)||!isfinite(lx)||!isfinite(hx)||ly>=hy||lx>=hx||hx-lx>INT_MAX-2)return;
    int y0=(int)ly,y1=(int)hy,x0=(int)lx,x1=(int)hx;
    float *cov = calloc((size_t)(x1 - x0 + 2), sizeof(float));
    size_t cap = 64; struct X { float x; int d; } *xs = malloc(cap * sizeof *xs);
    if(!cov||!xs){free(cov);free(xs);return;}
    int subs = aa ? S : 1;
    Edge *a = &E->e[0], *b = &E->e[1];
    if (E->n == 2 && a->x0 == a->x1 && b->x0 == b->x1 && a->y0 == b->y0 && a->y1 == b->y1) {
        /* an axis-aligned rectangle (backgrounds, NSRectFill): exact coverage without scanning */
        float xa = fminf(a->x0, b->x0), xb = fmaxf(a->x0, b->x0), ya = a->y0, yb = a->y1;
        if (!aa) { xa = roundf(xa); xb = roundf(xb); ya = roundf(ya); yb = roundf(yb); }
        float *h = malloc((size_t)(x1 - x0) * sizeof(float));
        if(!h){free(xs);free(cov);return;}
        for (int i = x0; i < x1; i++) h[i - x0] = fmaxf(0, fminf(i + 1, xb) - fmaxf(i, xa));
        for (int y = y0; y < y1; y++) {
            float v = fmaxf(0, fminf(y + 1, yb) - fmaxf(y, ya));
            if (v <= 0) continue;
            for (int i = x0; i < x1; i++) cov[i - x0] = h[i - x0] * v;
            sink(x, y, x0, x1, cov, ctx);
        }
        free(h); free(xs); free(cov);
        return;
    }
    for (int y = y0; y < y1; y++) {
        int lo = x1, hi = x0;
        for (int s = 0; s < subs; s++) {
            float sy = y + (s + 0.5f) / subs;
            size_t n = 0;
            for (size_t i = 0; i < E->n; i++) {
                Edge *e = &E->e[i];
                if (sy < e->y0 || sy >= e->y1) continue;
                if(n==cap){
                    if(cap>SIZE_MAX/(2*sizeof *xs)){free(xs);free(cov);return;}
                    size_t nextCap=cap*2;struct X *next=realloc(xs,nextCap*sizeof *xs);
                    if(!next){free(xs);free(cov);return;}xs=next;cap=nextCap;
                }
                xs[n].x = e->x0 + (sy - e->y0) * (e->x1 - e->x0) / (e->y1 - e->y0); xs[n].d = e->dir; n++;
            }
            for (size_t i = 1; i < n; i++) { struct X t = xs[i]; size_t j = i; while (j && xs[j - 1].x > t.x) { xs[j] = xs[j - 1]; j--; } xs[j] = t; }
            int wind = 0;
            for (size_t i = 0; i + 1 < n; i++) {
                wind += xs[i].d;
                BOOL in = eo ? (wind & 1) : wind != 0;
                if (!in) continue;
                double a = xs[i].x, b = xs[i + 1].x;
                if (!aa) { a = round(a); b = round(b); }
                a = fmax(a, x0); b = fmin(b, x1);
                if (!isfinite(a)||!isfinite(b)||a >= b) continue;
                int ia = (int)floor(a), ib = (int)floor(b);
                float w = 1.f / subs;
                if (ia == ib) cov[ia - x0] += (b - a) * w;
                else {
                    cov[ia - x0] += (ia + 1 - a) * w;
                    for (int k = ia + 1; k < ib; k++) cov[k - x0] += w;
                    if (ib < x1) cov[ib - x0] += (b - ib) * w;
                }
                if (ia < lo) lo = ia;
                if (ib + 1 > hi) hi = ib + 1 > x1 ? x1 : ib + 1;
            }
        }
        if (lo < hi) { sink(x, y, lo, hi, cov + (lo - x0), ctx); memset(cov + (lo - x0), 0, (size_t)(hi - lo) * sizeof(float)); }
    }
    free(xs); free(cov);
}
_Static_assert((int)kCGBlendModeMultiply==MWBlendMultiply&&(int)kCGBlendModeScreen==MWBlendScreen&&
    (int)kCGBlendModeOverlay==MWBlendOverlay&&(int)kCGBlendModeDarken==MWBlendDarken&&
    (int)kCGBlendModeLighten==MWBlendLighten&&(int)kCGBlendModeColorDodge==MWBlendColorDodge&&
    (int)kCGBlendModeColorBurn==MWBlendColorBurn&&(int)kCGBlendModeSoftLight==MWBlendSoftLight&&
    (int)kCGBlendModeHardLight==MWBlendHardLight&&(int)kCGBlendModeDifference==MWBlendDifference&&
    (int)kCGBlendModeExclusion==MWBlendExclusion,"CoreGraphics separable mode values");
static void blend_sink(_MWCGContext *x, int y, int x0, int x1, const float *cov, void *ctx) {
    if (x->_failedGroupDepth) return;
    const Paint *p = ctx;
    GState *g = x->_gs;
    uint8_t *row = x->_data + (size_t)y * x->_bpr;
    const uint8_t *m = g->mask ? g->mask + (size_t)y * x->_w : NULL;
    for (int i = x0; i < x1; i++) {
        float c = cov[i - x0];
        if (c <= 0.002f) continue;
        if (c > 1) c = 1;
        if (m) { c *= m[i] / 255.f; if (c <= 0) continue; }
        float s[4], d[4];
        if (p->at) p->at(p, i, y, s); else memcpy(s, p->solid, sizeof s);
        uint8_t *px = row + (size_t)i * x->_f.bpp;
        px_load(&x->_f, px, d);
        if (g->blend == kCGBlendModeClear) for (int k = 0; k < 4; k++) d[k] *= 1 - c;
        else if (g->blend == kCGBlendModeCopy) { float a = c * g->alpha; for (int k = 0; k < 4; k++) d[k] = s[k] * a + d[k] * (1 - c); }
        else if(g->blend>=kCGBlendModeHue && g->blend<=kCGBlendModeLuminosity) mw_vector_source_over(g->blend,s,d,g->alpha,c);
        else if(mw_blend_is_separable(g->blend)) mw_blend_source_over(g->blend,s,d,g->alpha,c);
        else if (g->blend >= kCGBlendModeSourceIn && g->blend <= kCGBlendModePlusLighter && g->blend != kCGBlendModePlusDarker) {
            /* Porter-Duff on premultiplied S (source x alpha) and D, then the coverage lerps from D to the result */
            float S[4], sa, da = d[3];
            for (int k = 0; k < 4; k++) S[k] = s[k] * g->alpha;
            sa = S[3];
            for (int k = 0; k < 4; k++) {
                float r;
                switch (g->blend) {
                case kCGBlendModeSourceIn: r = S[k] * da; break;
                case kCGBlendModeSourceOut: r = S[k] * (1 - da); break;
                case kCGBlendModeSourceAtop: r = S[k] * da + d[k] * (1 - sa); break;
                case kCGBlendModeDestinationOver: r = S[k] * (1 - da) + d[k]; break;
                case kCGBlendModeDestinationIn: r = d[k] * sa; break;
                case kCGBlendModeDestinationOut: r = d[k] * (1 - sa); break;
                case kCGBlendModeDestinationAtop: r = S[k] * (1 - da) + d[k] * sa; break;
                case kCGBlendModeXOR: r = S[k] * (1 - da) + d[k] * (1 - sa); break;
                default: r = fminf(1, S[k] + d[k]); break;   /* plus lighter */
                }
                d[k] += c * (r - d[k]);
            }
        } else {
            mw_group_source_over(s,d,(float)g->alpha,c);
        }
        px_store(&x->_f, px, d);
    }
}
/* Capture only coverage times source alpha, without painting destination
 * pixels. The destination clip is applied later to the translated shadow. */
typedef struct { MWShadowBounds b; float *alpha; const Paint *paint; } ShadowCapture;
static void shadow_capture_sink(_MWCGContext *x,int y,int x0,int x1,const float *cov,void *opaque){
    ShadowCapture *cap=opaque;const Paint *p=cap->paint;
    if(y<cap->b.y||y>=cap->b.y+cap->b.h)return;
    for(int i=x0;i<x1;i++){
        if(i<cap->b.x||i>=cap->b.x+cap->b.w||cov[i-x0]<=0)continue;
        float rgba[4];
        if(p->at)p->at(p,i,y,rgba);else memcpy(rgba,p->solid,sizeof rgba);
        size_t k=(size_t)(y-cap->b.y)*cap->b.w+(i-cap->b.x);
        cap->alpha[k]=fmaxf(0,fminf(1,cov[i-x0]*rgba[3]));
    }
}
static void draw_shadow(_MWCGContext *x,Edges *E,BOOL eo,BOOL aa,const Paint *source){
    if(!shadow_enabled(x)||x->_failedGroupDepth||!E->n)return;
    GState *g=x->_gs;unsigned radius=mw_shadow_radius(g->shadowBlur);
    MWShadowBounds b;
    if(!mw_shadow_bounds(E->minx,E->miny,E->maxx,E->maxy,g->cx0,g->cy0,g->cx1,g->cy1,
                         g->shadowDX,g->shadowDY,radius,&b))return;
    size_t n=(size_t)b.w*b.h;
    float *mask=calloc(n,sizeof *mask);if(!mask)return;
    float *tmp=radius?malloc(n*sizeof *tmp):NULL;
    if(radius&&!tmp){free(mask);return;}
    ShadowCapture cap={b,mask,source};
    int old[4]={g->cx0,g->cy0,g->cx1,g->cy1};
    g->cx0=b.x;g->cy0=b.y;g->cx1=b.x+b.w;g->cy1=b.y+b.h;
    raster(x,E,eo,aa,shadow_capture_sink,&cap);
    g->cx0=old[0];g->cy0=old[1];g->cx1=old[2];g->cy1=old[3];
    if(radius)for(int k=0;k<3;k++){
        mw_shadow_box(mask,tmp,b.w,b.h,radius,false);
        mw_shadow_box(tmp,mask,b.w,b.h,radius,true);
    }
    free(tmp);
    double l=fmax(g->cx0,floor(b.x+g->shadowDX)-1),r=fmin(g->cx1,ceil(b.x+b.w+g->shadowDX)+1);
    double t=fmax(g->cy0,floor(b.y+g->shadowDY)-1),bot=fmin(g->cy1,ceil(b.y+b.h+g->shadowDY)+1);
    if(l<r&&t<bot){
        Paint p={0};p.solid[3]=g->shadow[3];
        for(int k=0;k<3;k++)p.solid[k]=g->shadow[k]*p.solid[3];
        for(int y=(int)t;y<(int)bot;y++)for(int i=(int)l;i<(int)r;i++){
            float cov=mw_shadow_sample(mask,b,i-g->shadowDX,y-g->shadowDY);
            if(cov>.002f)blend_sink(x,y,i,i+1,&cov,&p);
        }
    }
    free(mask);
}
static void paint_raster(_MWCGContext *x,Edges *E,BOOL eo,BOOL aa,Paint *p){
    draw_shadow(x,E,eo,aa,p);
    raster(x,E,eo,aa,blend_sink,p);
}
static void shadow_group_at(const Paint *p,int x,int y,float out[4]){
    memset(out,0,4*sizeof *out);
    if(x>=0&&y>=0&&(size_t)x<p->groupW&&(size_t)y<p->groupH)
        out[3]=p->groupPixels[4*((size_t)y*p->groupW+x)+3]/255.f;
}
/* Each isolated group accumulates ordinary paints in a separate
 * premultiplied RGBA surface. The inherited alpha, blend and fractional clip
 * are used once, when the completed group is composited to its parent. */
static void clip_rect(_MWCGContext *x, CGRect r);
static void begin_group(CGContextRef c, const CGRect *r) {
    if (!c) return;
    _MWCGContext *x = C(c);
    if (x->_failedGroupDepth) { x->_failedGroupDepth++; return; }
    CGGroup *layer = calloc(1,sizeof *layer);
    GState *composite = layer ? save_state(x) : NULL;
    if (!composite) { free(layer); x->_failedGroupDepth++; return; }
    if (r) {
        if (isfinite(r->origin.x) && isfinite(r->origin.y) &&
            isfinite(r->size.width) && isfinite(r->size.height)) clip_rect(x,*r);
        else { composite->cx1=composite->cx0; composite->cy1=composite->cy0; }
    }
    GState *drawing = save_state(x);
    if (!drawing) { restore_state(x); free(layer); x->_failedGroupDepth++; return; }
    size_t stride=0, bytes=0;
    if (drawing->cx0<drawing->cx1 && drawing->cy0<drawing->cy1 &&
        mw_group_surface_size(x->_w,x->_h,&stride,&bytes)) layer->pixels=calloc(1,bytes);
    layer->parentData=x->_data; layer->parentStride=x->_bpr; layer->parentFormat=x->_f;
    layer->drawing=drawing; layer->prev=x->_groups; x->_groups=layer;
    drawing->alpha=1; drawing->blend=kCGBlendModeNormal; drawing->shadow[3]=0;
    if (drawing->mask) mw_group_inner_clip(drawing->mask,x->_w*x->_h);
    if (layer->pixels) {
        x->_data=layer->pixels; x->_bpr=stride;
        x->_f=fmt_of(8,32,kCGImageAlphaPremultipliedLast,3);
    } else { drawing->cx1=drawing->cx0; drawing->cy1=drawing->cy0; }
}
void CGContextBeginTransparencyLayer(CGContextRef c, CFDictionaryRef aux) { begin_group(c,NULL); }
void CGContextBeginTransparencyLayerWithRect(CGContextRef c, CGRect r, CFDictionaryRef aux) { begin_group(c,&r); }
void CGContextEndTransparencyLayer(CGContextRef c) {
    if (!c) return;
    _MWCGContext *x=C(c);
    if (x->_failedGroupDepth) { x->_failedGroupDepth--; return; }
    CGGroup *layer=x->_groups; if (!layer) return;
    while (x->_gs!=layer->drawing) restore_state(x);
    restore_state(x); /* the inherited composite state, optionally bounded */
    x->_groups=layer->prev;
    x->_data=layer->parentData; x->_bpr=layer->parentStride; x->_f=layer->parentFormat;
    GState *g=x->_gs;
    if (layer->pixels) {
        if(shadow_enabled(x)){
            Paint source={0};source.at=shadow_group_at;source.groupPixels=layer->pixels;
            source.groupW=x->_w;source.groupH=x->_h;
            CGPoint q[4]={{g->cx0,g->cy0},{g->cx1,g->cy0},{g->cx1,g->cy1},{g->cx0,g->cy1}};
            Edges E={0}; edges_poly(&E,q,4,NO);
            draw_shadow(x,&E,NO,NO,&source);free(E.e);
        }
        const float coverage=1;
        for (int y=g->cy0;y<g->cy1;y++) for (int i=g->cx0;i<g->cx1;i++) {
            const uint8_t *v=layer->pixels+4*((size_t)y*x->_w+i);
            if (!v[3] && (g->blend==kCGBlendModeNormal ||
                (g->blend>=kCGBlendModeMultiply && g->blend<=kCGBlendModeLuminosity))) continue;
            Paint p={0};
            for(int k=0;k<4;k++) p.solid[k]=v[k]/255.f;
            blend_sink(x,y,i,i+1,&coverage,&p);
        }
    }
    restore_state(x); /* state at Begin */
    free(layer->pixels); free(layer);
}
static void solid(Paint *p, const float *col) {
    memset(p, 0, sizeof *p);
    p->solid[0] = col[0] * col[3]; p->solid[1] = col[1] * col[3]; p->solid[2] = col[2] * col[3]; p->solid[3] = col[3];
}
static void edges_of_path(_MWCGContext *x, _MWCGPath *path, Edges *E) {
    Polys ps = {0};
    flatten(path, to_pixels(x), &ps);
    for (size_t i = 0; i < ps.n; i++) if (ps.v[i].n > 2) edges_poly(E, ps.v[i].p, ps.v[i].n, NO);
    polys_free(&ps);
}
/* Split flattened polylines into painted runs. Each original subpath
 * starts at the requested phase; a run crossing a vertex remains one
 * polyline, so the ordinary join geometry (not two caps) is used there.
 * The output remains in pixel coordinates, but interval lengths are
 * measured relative to the current user-space transform. */
static BOOL same_poly_point(CGPoint a,CGPoint b) {
    return fabs(a.x-b.x)<1e-9 && fabs(a.y-b.y)<1e-9;
}
static CGPoint dash_point(CGPoint a,CGPoint b,CGFloat t) {
    if(t<=0)return a; if(t>=1)return b;
    return CGPointMake(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t);
}
static BOOL dash_polys(Polys *ps,const CGFloat *lengths,size_t count,CGFloat phase,CGAffineTransform map) {
    if (!count) return YES;
    CGFloat det=map.a*map.d-map.b*map.c;
    if(!isfinite(det)||det==0) return YES; /* no invertible user metric */
    CGAffineTransform inv=CGAffineTransformInvert(map);
    Polys out={0}; size_t fragments=0;
    for(size_t k=0;k<ps->n;k++) {
        Poly *l=&ps->v[k]; size_t n=l->n; BOOL closed=ps->closed[k];
        if(closed&&n>2&&same_poly_point(l->p[0],l->p[n-1])) n--;
        if(!n)continue;
        MWDashCursor d;
        if(!mw_dash_begin(&d,lengths,count,phase))goto fail;
        size_t first=out.n; size_t run=SIZE_MAX;
        if(n==1) {
            if(d.paint)poly_pt(polys_new(&out),l->p[0]);
            continue;
        }
        size_t nseg=closed?n:n-1;
        for(size_t i=0;i<nseg;i++) {
            CGPoint a=l->p[i],b=l->p[(i+1)%n];
            CGFloat len=mw_dash_user_length(b.x-a.x,b.y-a.y,inv.a,inv.b,inv.c,inv.d);
            if(!isfinite(len))goto fail;
            if(len<=0)continue;
            for(CGFloat pos=0;pos<len;) {
                if(++fragments>100000)goto fail; /* avoid unbounded tiny intervals */
                bool paint,ended;
                CGFloat step=mw_dash_take(&d,len-pos,&paint,&ended);
                CGFloat next=step==len-pos?len:pos+step;
                if(step>0&&next<=pos)goto fail; /* unrepresentably small fragment */
                if(paint) {
                    if(run==SIZE_MAX){run=out.n;polys_new(&out);}
                    poly_pt(&out.v[run],dash_point(a,b,pos/len));
                    poly_pt(&out.v[run],dash_point(a,b,next/len));
                }
                if(ended)run=SIZE_MAX;
                pos=next;
            }
        }
        /* When ink crosses the closing seam, concatenate the last and
         * first runs in geometric order and keep the seam as a join. */
        if(closed&&out.n>first) {
            size_t last=out.n-1;
            Poly *head=&out.v[first], *tail=&out.v[last];
            if(head->n&&tail->n&&same_poly_point(head->p[0],l->p[0])&&
               same_poly_point(tail->p[tail->n-1],l->p[0])) {
                if(first==last) {
                    if(head->n>2)out.closed[first]=1;
                } else if(head->n>1&&tail->n>1) {
                    for(size_t j=1;j<head->n;j++)poly_pt(tail,head->p[j]);
                    free(head->p); *head=*tail; out.n--;
                }
            }
        }
    }
    polys_free(ps); *ps=out; return YES;
fail:
    polys_free(&out); return NO;
}
/* Public paths use original user coordinates; the optional C API
 * transform is applied to converted elements being added to the output
 * path. No-dash copy preserves original curve elements exactly. */
CGPathRef CGPathCreateCopyByDashingPath(CGPathRef path,const CGAffineTransform *t,
                                        CGFloat phase,const CGFloat *lengths,size_t count) {
    if(!path)return NULL;
    if(!count)return CGPathCreateCopyByTransformingPath(path,t);
    if(!isfinite(phase)||!mw_dash_period(lengths,count))return NULL;
    Polys ps={0};flatten(P(path),CGAffineTransformIdentity,&ps);
    if(!dash_polys(&ps,lengths,count,phase,CGAffineTransformIdentity)){
        polys_free(&ps);return NULL;
    }
    CGMutablePathRef out=CGPathCreateMutable();
    if(out)for(size_t k=0;k<ps.n;k++){
        Poly *l=&ps.v[k];if(!l->n)continue;
        pmove(P(out),t,l->p[0].x,l->p[0].y);
        if(l->n==1)pline(P(out),t,l->p[0].x,l->p[0].y);
        else {
            size_t n=l->n;
            if(ps.closed[k]&&same_poly_point(l->p[0],l->p[n-1]))n--;
            for(size_t i=1;i<n;i++)pline(P(out),t,l->p[i].x,l->p[i].y);
        }
        if(ps.closed[k])pclosepath(P(out));
    }
    polys_free(&ps);return out;
}
/* Shared ordinary polygon outlines give nonzero union of consistently
 * oriented caps, join wedges and segment rectangles. */
static void emit_stroke_edges(void *context,const CGPoint *p,size_t n){
    edges_oriented((Edges *)context,p,n);
}
typedef struct { _MWCGPath *out; const CGAffineTransform *transform; } StrokePathOutput;
static void emit_stroke_path(void *context,const CGPoint *p,size_t n){
    StrokePathOutput *o=context;int orientation=mw_stroke_orientation(p,n);
    if(!orientation)return;
    pmove(o->out,o->transform,p[0].x,p[0].y);
    for(size_t i=1;i<n;i++){
        CGPoint q=p[orientation<0?n-i:i];
        pline(o->out,o->transform,q.x,q.y);
    }
    pclosepath(o->out);
}
_Static_assert((int)kCGLineCapButt==MWStrokeButt&&(int)kCGLineCapRound==MWStrokeRoundCap&&
               (int)kCGLineCapSquare==MWStrokeSquare&&(int)kCGLineJoinMiter==MWStrokeMiter&&
               (int)kCGLineJoinRound==MWStrokeRoundJoin&&(int)kCGLineJoinBevel==MWStrokeBevel,
               "CoreGraphics cap/join enum values");
CGPathRef CGPathCreateCopyByStrokingPath(CGPathRef path,const CGAffineTransform *t,
                                        CGFloat width,CGLineCap cap,CGLineJoin join,CGFloat miter) {
    if(!path||!isfinite(width)||width<=0||!isfinite(miter))return NULL;
    CGMutablePathRef out=CGPathCreateMutable();if(!out)return NULL;
    Polys ps={0};flatten(P(path),CGAffineTransformIdentity,&ps);
    StrokePathOutput o={P(out),t};
    for(size_t k=0;k<ps.n;k++)
        mw_stroke_polyline(ps.v[k].p,ps.v[k].n,ps.closed[k],width/2,cap,join,miter,&o,emit_stroke_path);
    polys_free(&ps);return out;
}
static BOOL stroke_context_polys(_MWCGContext *x,_MWCGPath *path,CGFloat hw,
                                 void *context,MWStrokeEmit emit){
    GState *g=x->_gs;Polys ps={0};
    flatten(path,to_pixels(x),&ps);
    if(g->dash&&!dash_polys(&ps,[g->dash bytes],[g->dash length]/sizeof(CGFloat),
                         g->dashPhase,CGAffineTransformConcat(g->ctm,to_pixels(x)))){
        polys_free(&ps);return NO;
    }
    for(size_t k=0;k<ps.n;k++)
        mw_stroke_polyline(ps.v[k].p,ps.v[k].n,ps.closed[k],hw,g->cap,g->join,g->miter,context,emit);
    polys_free(&ps);return YES;
}
static void stroke_edges(_MWCGContext *x,_MWCGPath *path,CGFloat hw,Edges *E){
    stroke_context_polys(x,path,hw,E,emit_stroke_edges);
}
static CGFloat line_scale(GState *g) { return sqrt(fabs(g->ctm.a * g->ctm.d - g->ctm.b * g->ctm.c)); }
/* Build a nonzero fillable outline in the context's stored device
 * coordinates. Use exactly the same pixel-space geometry as StrokePath,
 * including the current dash/width/cap/join parameters and hairline rule.
 * No paint, clip change, or graphics-state save/restore occurs. */
void CGContextReplacePathWithStrokedPath(CGContextRef c){
    if(!c)return;
    _MWCGContext *x=C(c);GState *g=x->_gs;
    _MWCGPath *out=[[_MWCGPath alloc] init];if(!out)return;
    CGFloat hw=g->lw*line_scale(g)/2;if(hw<=0)hw=.5;
    CGAffineTransform pixels_to_device=to_pixels(x); /* y flip is its own inverse */
    StrokePathOutput output={out,&pixels_to_device};
    stroke_context_polys(x,x->_path,hw,&output,emit_stroke_path);
    [x->_path release];x->_path=out;
}

static void do_fill(_MWCGContext *x, _MWCGPath *path, BOOL eo, const float *col) {
    Edges E = {0};
    edges_of_path(x, path, &E);
    Paint p; solid(&p, col);
    paint_raster(x,&E,eo,ctx_antialias(x),&p);
    free(E.e);
}
static void do_stroke(_MWCGContext *x, _MWCGPath *path) {
    Edges E = {0};
    CGFloat hw = x->_gs->lw * line_scale(x->_gs) / 2;
    if (hw <= 0) hw = 0.5; /* lineWidth 0: the thinnest line the device can draw */
    stroke_edges(x, path, hw, &E);
    Paint p; solid(&p, x->_gs->stroke);
    paint_raster(x,&E,NO,ctx_antialias(x),&p);
    free(E.e);
}
void CGContextDrawPath(CGContextRef c, CGPathDrawingMode m) {
    if (!c) return;
    _MWCGContext *x = C(c);
    if (m == kCGPathFill || m == kCGPathFillStroke) do_fill(x, x->_path, NO, G->fill);
    if (m == kCGPathEOFill || m == kCGPathEOFillStroke) do_fill(x, x->_path, YES, G->fill);
    if (m == kCGPathStroke || m == kCGPathFillStroke || m == kCGPathEOFillStroke) do_stroke(x, x->_path);
    x->_path->_n = 0;
}
void CGContextFillPath(CGContextRef c) { CGContextDrawPath(c, kCGPathFill); }
void CGContextEOFillPath(CGContextRef c) { CGContextDrawPath(c, kCGPathEOFill); }
void CGContextStrokePath(CGContextRef c) { CGContextDrawPath(c, kCGPathStroke); }
/* the rect helpers keep the current path (CG builds them on the side) */
static void with_path(CGContextRef c, void (^build)(_MWCGPath *), CGPathDrawingMode m) {
    if (!c) return;
    _MWCGPath *saved = C(c)->_path;
    C(c)->_path = [[_MWCGPath alloc] init];
    build(C(c)->_path);
    CGContextDrawPath(c, m);
    [C(c)->_path release];
    C(c)->_path = saved;
}
void CGContextFillRect(CGContextRef c, CGRect r) {
    if (!c) return;
    _MWCGContext *x = C(c);
    if (x->_failedGroupDepth) return;
    if (!shadow_enabled(x) && x->_f.bpp == 4 && !G->mask && G->alpha == 1 && G->fill[3] == 1 &&
        G->blend == kCGBlendModeNormal && G->ctm.b == 0 && G->ctm.c == 0) {
        CGRect d = CGRectApplyAffineTransform(r, G->ctm);
        double l = d.origin.x, t = x->_h - d.origin.y - d.size.height;
        double rr = l + d.size.width, bb = t + d.size.height;
        if (fabs(l-round(l)) < 1e-6 && fabs(t-round(t)) < 1e-6 &&
            fabs(rr-round(rr)) < 1e-6 && fabs(bb-round(bb)) < 1e-6) {
            int x0 = (int)fmax(round(l), G->cx0), x1 = (int)fmin(round(rr), G->cx1);
            int y0 = (int)fmax(round(t), G->cy0), y1 = (int)fmin(round(bb), G->cy1);
            if (x0 < x1 && y0 < y1) {
                uint8_t bytes[4] = {0, 0, 0, 255}; uint32_t pixel;
                px_store(&x->_f, bytes, G->fill);
                memcpy(&pixel, bytes, 4);
                struct mw_pixel_fill fill = {(uintptr_t)(x->_data + (size_t)y0 * x->_bpr + (size_t)x0 * 4),
                    x->_bpr, x1 - x0, y1 - y0, pixel};
                if (ui(MW_PIXEL_FILL, U(&fill), 0, 0, 0, 0) == 1) return;
            } else return;
        }
    }
    with_path(c, ^(_MWCGPath *p) { prect(p, &G->ctm, r); }, kCGPathFill);
}
void CGContextFillRects(CGContextRef c, const CGRect *r, size_t n) { with_path(c, ^(_MWCGPath *p) { for (size_t i = 0; i < n; i++) prect(p, &G->ctm, r[i]); }, kCGPathFill); }
void CGContextStrokeRect(CGContextRef c, CGRect r) { with_path(c, ^(_MWCGPath *p) { prect(p, &G->ctm, r); }, kCGPathStroke); }
void CGContextStrokeRectWithWidth(CGContextRef c, CGRect r, CGFloat w) {
    if (!c) return;
    CGFloat old = G->lw; G->lw = w; CGContextStrokeRect(c, r); G->lw = old;
}
void CGContextFillEllipseInRect(CGContextRef c, CGRect r) { with_path(c, ^(_MWCGPath *p) { pellipse(p, &G->ctm, r); }, kCGPathFill); }
void CGContextStrokeEllipseInRect(CGContextRef c, CGRect r) { with_path(c, ^(_MWCGPath *p) { pellipse(p, &G->ctm, r); }, kCGPathStroke); }
void CGContextStrokeLineSegments(CGContextRef c, const CGPoint *pts, size_t n) {
    with_path(c, ^(_MWCGPath *p) { for (size_t i = 0; i + 1 < n; i += 2) { pmove(p, &G->ctm, pts[i].x, pts[i].y); pline(p, &G->ctm, pts[i + 1].x, pts[i + 1].y); } }, kCGPathStroke);
}
void CGContextClearRect(CGContextRef c, CGRect r) {
    if (!c) return;
    int old = G->blend; G->blend = kCGBlendModeClear;
    float k[4] = {0, 0, 0, 1};
    _MWCGPath *p = [[_MWCGPath alloc] init]; prect(p, &G->ctm, r);
    do_fill(C(c), p, NO, k);
    [p release];
    G->blend = old;
}

/* ---------------------------------------------------------------- clipping */
static void mask_sink(_MWCGContext *x, int y, int x0, int x1, const float *cov, void *ctx) {
    uint8_t *m = (uint8_t *)ctx + (size_t)y * x->_w;
    for (int i = x0; i < x1; i++) m[i] = u8(cov[i - x0]);
}
static void clip_path(_MWCGContext *x, _MWCGPath *path, BOOL eo) {
    GState *g = x->_gs;
    Edges E = {0};
    edges_of_path(x, path, &E);
    if (!E.n) { g->cx1 = g->cx0; g->cy1 = g->cy0; free(E.e); return; } /* empty path: nothing is drawable */
    /* an axis-aligned rectangle on whole pixels only shrinks the clip box */
    BOOL box = E.n == 2 && E.e[0].x0 == E.e[0].x1 && E.e[1].x0 == E.e[1].x1 && E.minx == floorf(E.minx) && E.maxx == floorf(E.maxx) &&
               E.miny == floorf(E.miny) && E.maxy == floorf(E.maxy);
    if (!box) {
        uint8_t *m = calloc(x->_w, x->_h);
        raster(x, &E, eo, ctx_antialias(x), mask_sink, m);
        if (g->mask) for (size_t i = 0, n = x->_w * x->_h; i < n; i++) m[i] = (uint8_t)((m[i] * g->mask[i] + 127) / 255);
        free(g->mask); g->mask = m;
    }
    g->cx0 = (int)fmaxf(g->cx0, floorf(E.minx)); g->cy0 = (int)fmaxf(g->cy0, floorf(E.miny));
    g->cx1 = (int)fminf(g->cx1, ceilf(E.maxx)); g->cy1 = (int)fminf(g->cy1, ceilf(E.maxy));
    if (g->cx1 < g->cx0) g->cx1 = g->cx0;
    if (g->cy1 < g->cy0) g->cy1 = g->cy0;
    free(E.e);
}
void CGContextClip(CGContextRef c) { if (c) { clip_path(C(c), C(c)->_path, NO); C(c)->_path->_n = 0; } }
/* Reset only clip state; the current path, transform, paint and state-stack
 * remain untouched. A transparency group cannot reset outside its
 * inherited composite bounds/mask (fractional coverage applied once at End). */
void CGContextResetClip(CGContextRef c){
    if(!c)return;
    _MWCGContext *x=C(c);if(x->_failedGroupDepth)return;
    GState *g=x->_gs;uint8_t *mask=NULL;MWClipResetBox inherited={0,0,0,0};
    bool group=x->_groups!=NULL,drawable=true;
    if(group){
        GState *base=x->_groups->drawing->prev;
        inherited=(MWClipResetBox){base->cx0,base->cy0,base->cx1,base->cy1};
        drawable=x->_groups->pixels!=NULL;
        if(drawable&&base->mask){
            if(x->_w>SIZE_MAX/x->_h)return;
            size_t n=x->_w*x->_h;mask=malloc(n);if(!mask)return;
            mw_clip_reset_binary(base->mask,mask,n);
        }
    }
    MWClipResetBox b=mw_clip_reset_box((int)x->_w,(int)x->_h,group,drawable,inherited);
    free(g->mask);g->mask=mask;g->cx0=b.x0;g->cy0=b.y0;g->cx1=b.x1;g->cy1=b.y1;
}

void CGContextEOClip(CGContextRef c) { if (c) { clip_path(C(c), C(c)->_path, YES); C(c)->_path->_n = 0; } }
/* Rectangle clipping uses its own geometry; the public operations also
 * clear the context's current path, as explicitly specified by Quartz. */
static void clip_rect(_MWCGContext *x, CGRect r) {
    _MWCGPath *p = [[_MWCGPath alloc] init];
    prect(p, &x->_gs->ctm, r); clip_path(x, p, NO); [p release];
}
void CGContextClipToRect(CGContextRef c, CGRect r) {
    if (!c) return;
    clip_rect(C(c), r);
    C(c)->_path->_n = 0;
}
void CGContextClipToRects(CGContextRef c, const CGRect *r, size_t n) {
    if (!c) return;
    _MWCGPath *p = [[_MWCGPath alloc] init];
    for (size_t i = 0; i < n; i++) prect(p, &G->ctm, r[i]);
    clip_path(C(c), p, NO); [p release];
    C(c)->_path->_n = 0;
}
CGRect CGContextGetClipBoundingBox(CGContextRef c) {
    if (!c) return CGRectNull;
    _MWCGContext *x = C(c);
    CGRect dev = CGRectMake(G->cx0, (CGFloat)x->_h - G->cy1, G->cx1 - G->cx0, G->cy1 - G->cy0);
    return CGContextConvertRectToUserSpace(c, dev);
}

/* ---------------------------------------------------------------- images */
/* Software compositor frames are typically already at the backing scale.
 * Blit a private BGRA snapshot directly when the target uses identical
 * pixels. Other formats, transforms, masks and opacity use the rasterizer. */
BOOL mw_blit_surface(CGContextRef c, CGRect r, CGImageRef image) {
    _MWCGContext *target = C(c);
    _MWCGImage *source = I(image);
    uint32_t format = kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little;
    if (!target || !source || target->_groups || target->_failedGroupDepth || shadow_enabled(target) || target->_info != format || source->_info != format ||
        target->_bitsPP != 32 || source->_bpp != 32 || source->_mask ||
        target->_bpr < target->_w * 4 || source->_bpr < source->_w * 4) return NO;
    GState *g = target->_gs;
    if (g->mask || g->alpha != 1 || g->blend != kCGBlendModeNormal) return NO;
    CGAffineTransform t = g->ctm;
    if (t.b || t.c || t.a * r.size.width != source->_w || t.d * r.size.height != source->_h) return NO;
    CGFloat x = t.tx + t.a * r.origin.x;
    CGFloat y = (CGFloat)target->_h - t.ty - t.d * (r.origin.y + r.size.height);
    if (x != round(x) || y != round(y) || fabs(x) > 1000000 || fabs(y) > 1000000) return NO;
    int left = (int)x, top = (int)y;
    int lo = left < g->cx0 ? g->cx0 : left, hi = left + (int)source->_w;
    int first = top < g->cy0 ? g->cy0 : top, last = top + (int)source->_h;
    if (hi > g->cx1) hi = g->cx1;
    if (last > g->cy1) last = g->cy1;
    if (lo >= hi || first >= last) return YES;
    for (int row = first; row < last; ++row) {
        const uint8_t *src = source->_px + (size_t)(row - top) * source->_bpr + (lo - left) * 4;
        uint8_t *dst = target->_data + (size_t)row * target->_bpr + lo * 4;
        for (int col = lo; col < hi; ++col, src += 4, dst += 4) {
            unsigned inverse = 255 - src[3];
            if (!inverse) memcpy(dst, src, 4);
            else if (inverse < 255) for (int k = 0; k < 4; ++k) {
                unsigned value = src[k] + (dst[k] * inverse + 127) / 255;
                dst[k] = value > 255 ? 255 : (uint8_t)value;
            }
        }
    }
    return YES;
}
static void texel(const void *image, int u, int v, float out[4]) {
    const _MWCGImage *i = image;
    if (u < 0) u = 0; if (v < 0) v = 0;
    if (u >= (int)i->_w) u = (int)i->_w - 1; if (v >= (int)i->_h) v = (int)i->_h - 1;
    px_load(&i->_f, i->_px + (size_t)v * i->_bpr + (size_t)u * i->_f.bpp, out);
}
static void image_at(const Paint *p, int x, int y, float out[4]) {
    CGPoint q = CGPointApplyAffineTransform(CGPointMake(x + 0.5, y + 0.5), p->inv);
    const _MWCGImage *i = p->img;
    mw_bitmap_sample(i, texel, q.x, q.y, p->nearest, out);
    if (i->_mask) { float a = out[3]; for (int k = 0; k < 4; k++) out[k] = p->tint[k] * a; } /* masks paint the fill color */
}
void CGContextDrawImage(CGContextRef c, CGRect r, CGImageRef img) {
    _MWCGImage *i = (id)img;
    if (!c || !i || !i->_f.ok || r.size.width == 0 || r.size.height == 0) return;
    _MWCGContext *x = C(c);
    if (x->_failedGroupDepth) return;
    /* image pixel (u, v from the top) -> user space -> device -> pixel rows */
    CGAffineTransform m = CGAffineTransformMake(r.size.width / i->_w, 0, 0, -r.size.height / i->_h, r.origin.x, r.origin.y + r.size.height);
    m = CGAffineTransformConcat(CGAffineTransformConcat(m, G->ctm), to_pixels(x));
    /* Opaque, pixel-aligned images can be copied directly. This is common
       for framebuffer presentation and avoids the floating-point rasterizer. */
    if (!shadow_enabled(x) && i->_f.bpp == 4 && x->_f.bpp == 4 && i->_f.off[3] < 0 && !i->_mask &&
        !G->mask && G->alpha == 1 && G->blend == kCGBlendModeNormal &&
        fabs(m.a - 1) < 1e-6 && fabs(fabs(m.d) - 1) < 1e-6 && m.b == 0 && m.c == 0 &&
        fabs(m.tx - round(m.tx)) < 1e-6 && fabs(m.ty - round(m.ty)) < 1e-6) {
        int ox = (int)round(m.tx), oy = (int)round(m.ty);
        BOOL flip = m.d < 0;
        if (flip) oy -= (int)i->_h;
        int x0 = (int)fmax(ox, G->cx0), x1 = (int)fmin(ox + (double)i->_w, G->cx1);
        int y0 = (int)fmax(oy, G->cy0), y1 = (int)fmin(oy + (double)i->_h, G->cy1);
        if (x0 >= x1 || y0 >= y1) return;
        size_t row = flip ? i->_h - 1 - (y0 - oy) : (size_t)(y0 - oy);
        struct mw_pixel_copy copy = {
            (uintptr_t)(i->_px + row * i->_bpr + (size_t)(x0 - ox) * 4),
            (uintptr_t)(x->_data + (size_t)y0 * x->_bpr + (size_t)x0 * 4),
            flip ? -(int64_t)i->_bpr : (int64_t)i->_bpr, x->_bpr, x1 - x0, y1 - y0,
            {i->_f.off[0], i->_f.off[1], i->_f.off[2]},
            {x->_f.off[0], x->_f.off[1], x->_f.off[2], x->_f.off[3]}
        };
        if (ui(MW_PIXEL_COPY, U(&copy), 0, 0, 0, 0) == 1) return;
    }
    Paint p = {0};
    p.at = image_at; p.img = i; p.inv = CGAffineTransformInvert(m);
    p.nearest = mw_bitmap_nearest(i->_interpolate, G->interp == kCGInterpolationNone);
    /* a 1:1 axis-aligned blit on whole pixels samples exactly */
    if (fabs(fabs(m.a) - 1) < 1e-6 && fabs(fabs(m.d) - 1) < 1e-6 && m.b == 0 && m.c == 0 && m.tx == round(m.tx) && m.ty == round(m.ty)) p.nearest = YES;
    p.tint[0] = G->fill[0] * G->fill[3]; p.tint[1] = G->fill[1] * G->fill[3]; p.tint[2] = G->fill[2] * G->fill[3]; p.tint[3] = G->fill[3];
    Edges E = {0};
    CGPoint q[4] = {CGPointApplyAffineTransform(CGPointMake(0, 0), m), CGPointApplyAffineTransform(CGPointMake(i->_w, 0), m),
                    CGPointApplyAffineTransform(CGPointMake(i->_w, i->_h), m), CGPointApplyAffineTransform(CGPointMake(0, i->_h), m)};
    edges_poly(&E, q, 4, NO);
    paint_raster(x,&E,NO,ctx_antialias(x),&p);
    free(E.e);
}

/* Periodic software sampling covers the clip once, independent of the
 * number of tiles. Neighbours wrap across tile edges for bilinear sampling;
 * ordinary DrawImage still clamps. */
static void tile_texel(const void *image, int u, int v, float out[4]) {
    const _MWCGImage *i = image;
    texel(image, mw_bitmap_wrap_index(u,(int)i->_w),
          mw_bitmap_wrap_index(v,(int)i->_h), out);
}
static void tiled_image_at(const Paint *p, int x, int y, float out[4]) {
    CGPoint q = CGPointApplyAffineTransform(CGPointMake(x+0.5, y+0.5), p->inv);
    const _MWCGImage *i = p->img;
    if (!mw_bitmap_sample_tiled(i, tile_texel, (int)i->_w, (int)i->_h,
                                q.x, q.y, p->nearest, out)) {
        memset(out, 0, 4 * sizeof(float));
        return;
    }
    if (i->_mask) {
        float a = out[3];
        for (int k = 0; k < 4; ++k) out[k] = p->tint[k] * a;
    }
}
static BOOL finite_transform(CGAffineTransform m) {
    return isfinite(m.a) && isfinite(m.b) && isfinite(m.c) &&
           isfinite(m.d) && isfinite(m.tx) && isfinite(m.ty);
}
static void gradient_at(const Paint *p,int x,int y,float out[4]){
    double t=mw_gradient_t(p->projection,(MWGradientPoint){x+.5,y+.5});
    mw_gradient_sample(p->gradient->stops,p->gradient->count,t,out);
}
void CGContextDrawLinearGradient(CGContextRef c,CGGradientRef gradient,CGPoint start,CGPoint end,
                                  CGGradientDrawingOptions options){
    _MWCGGradient *gradientObject=(id)gradient;
    if(!c||!gradientObject||gradientObject->count<2)return;
    _MWCGContext *x=C(c);GState *g=x->_gs;
    if(g->cx0>=g->cx1||g->cy0>=g->cy1)return;
    CGAffineTransform map=CGAffineTransformConcat(g->ctm,to_pixels(x));
    double determinant=map.a*map.d-map.b*map.c;
    if(!finite_transform(map)||!isfinite(determinant)||determinant==0)return;
    CGAffineTransform inv=CGAffineTransformInvert(map);
    Paint p={0};p.at=gradient_at;p.gradient=gradientObject;
    if(!finite_transform(inv)||!mw_gradient_project(start.x,start.y,end.x,end.y,
            inv.a,inv.b,inv.c,inv.d,inv.tx,inv.ty,&p.projection))return;
    /* Unextended regions are geometrically excluded (transparent source
     * samples would still clear in Copy mode). */
    MWGradientPoint points[8]={{g->cx0,g->cy0},{g->cx1,g->cy0},
        {g->cx1,g->cy1},{g->cx0,g->cy1}},scratch[8];
    size_t n=4;
    if(!(options&kCGGradientDrawsBeforeStartLocation)){
        n=mw_gradient_halfspace(points,n,scratch,p.projection,0,true);
        memcpy(points,scratch,n*sizeof *points);
    }
    if(!(options&kCGGradientDrawsAfterEndLocation)){
        n=mw_gradient_halfspace(points,n,scratch,p.projection,1,false);
        memcpy(points,scratch,n*sizeof *points);
    }
    if(n<3)return;
    CGPoint q[8];for(size_t k=0;k<n;k++)q[k]=CGPointMake(points[k].x,points[k].y);
    Edges E={0};edges_poly(&E,q,n,NO);
    paint_raster(x,&E,NO,ctx_antialias(x),&p);free(E.e);
}

/* Pixel-center sampling or 2x2 subpixel coverage. Omitted parts of the
 * cone never enter blend_sink, including in Copy and Clear modes. */
void CGContextDrawRadialGradient(CGContextRef c,CGGradientRef gradient,CGPoint start,CGFloat r0,
                                 CGPoint end,CGFloat r1,CGGradientDrawingOptions options){
    _MWCGGradient *grad=(id)gradient;
    if(!c||!grad||grad->count<2||!isfinite(r0)||!isfinite(r1)||r0<0||r1<0)return;
    _MWCGContext *ctx=C(c);GState *g=ctx->_gs;
    CGAffineTransform m=CGAffineTransformConcat(g->ctm,to_pixels(ctx));
    double det=m.a*m.d-m.b*m.c;
    if(det==0||!isfinite(det)||!finite_transform(m))return;
    CGAffineTransform inv=CGAffineTransformInvert(m);if(!finite_transform(inv))return;
    double dx=end.x-start.x,dy=end.y-start.y;
    if(!isfinite(dx)||!isfinite(dy)||(dx==0&&dy==0&&r0==r1))return;
    int n=ctx_antialias(ctx)?2:1;
    for(int y=g->cy0;y<g->cy1;y++)for(int x=g->cx0;x<g->cx1;x++){
        int hits=0;Paint p={0};
        for(int j=0;j<n;j++)for(int i=0;i<n;i++){
            CGPoint q=CGPointApplyAffineTransform(CGPointMake(x+(i+.5)/n,y+(j+.5)/n),inv);
            double t;if(!mw_radial_t(q.x-start.x,q.y-start.y,dx,dy,r0,r1,options,&t))continue;
            float rgba[4];mw_gradient_sample(grad->stops,grad->count,t,rgba);hits++;
            for(int k=0;k<4;k++)p.solid[k]+=rgba[k];
        }
        if(hits){float coverage=(float)hits/(n*n);
            for(int k=0;k<4;k++)p.solid[k]/=hits;
            blend_sink(ctx,y,x,x+1,&coverage,&p);}
    }
}

/* Clip against an ordinary byte-valued DeviceGray image or image mask.
 * Source sampling uses the same software bitmap model as DrawImage.
 * Image-mask samples were inverted at construction; grayscale image
 * samples directly describe alpha. The new mask is stored in graphics
 * state and never paints destination pixels. */
typedef struct {
    uint8_t *mask; const _MWCGImage *image; CGAffineTransform inv; BOOL nearest;
    int x0,y0,x1,y1;
} ImageClip;
static void image_clip_sink(_MWCGContext *x,int y,int x0,int x1,const float *cov,void *context){
    ImageClip *p=context;GState *g=x->_gs;size_t row=(size_t)y*x->_w;
    for(int i=x0;i<x1;i++){
        CGPoint q=CGPointApplyAffineTransform(CGPointMake(i+.5,y+.5),p->inv);
        if(!isfinite(q.x)||!isfinite(q.y))continue;
        float rgba[4];
        /* Clamp continuously before index conversion; this is equivalent
         * to the sampler's repeated edge texels, including partially
         * covered pixels whose centres are just outside the rectangle. */
        q.x=fmax(.5,fmin(q.x,p->image->_w-.5));
        q.y=fmax(.5,fmin(q.y,p->image->_h-.5));
        mw_bitmap_sample(p->image,texel,q.x,q.y,p->nearest,rgba);
        double sample=p->image->_mask?rgba[3]:rgba[0];
        uint8_t old=g->mask?g->mask[row+i]:255;
        uint8_t value=mw_clip_mask_intersection(old,cov[i-x0],sample);
        p->mask[row+i]=value;
        if(value){
            if(i<p->x0)p->x0=i;if(i>=p->x1)p->x1=i+1;
            if(y<p->y0)p->y0=y;if(y>=p->y1)p->y1=y+1;
        }
    }
}
static void empty_image_clip(GState *g){
    free(g->mask);g->mask=NULL;g->cx1=g->cx0;g->cy1=g->cy0;
}
void CGContextClipToMask(CGContextRef c,CGRect rect,CGImageRef mask){
    _MWCGImage *i=I(mask);
    if(!c||!i||!i->_f.ok||!i->_w||!i->_h||i->_w>INT_MAX||i->_h>INT_MAX)return;
    if(i->_bpc!=8||i->_bpp!=8||i->_f.bpp!=1)return;
    if(!i->_mask&&(!i->_cs||CGColorSpaceGetNumberOfComponents(i->_cs)!=1||
                   !i->_f.gray||i->_f.off[3]>=0||
                   (i->_info&kCGBitmapAlphaInfoMask)!=kCGImageAlphaNone))return;
    _MWCGContext *x=C(c);GState *g=x->_gs;
    if(g->cx0>=g->cx1||g->cy0>=g->cy1)return;
    if(CGRectIsNull(rect))return;
    rect=CGRectStandardize(rect);
    if(!isfinite(rect.origin.x)||!isfinite(rect.origin.y)||
       !isfinite(rect.size.width)||!isfinite(rect.size.height))return;
    if(rect.size.width==0||rect.size.height==0){empty_image_clip(g);return;}
    CGAffineTransform m=CGAffineTransformMake(rect.size.width/i->_w,0,0,
        -rect.size.height/i->_h,rect.origin.x,rect.origin.y+rect.size.height);
    m=CGAffineTransformConcat(CGAffineTransformConcat(m,g->ctm),to_pixels(x));
    CGFloat det=m.a*m.d-m.b*m.c;
    if(!finite_transform(m)||!isfinite(det))return;
    if(det==0){empty_image_clip(g);return;}
    CGAffineTransform inv=CGAffineTransformInvert(m);if(!finite_transform(inv))return;
    CGPoint q[4]={CGPointApplyAffineTransform(CGPointZero,m),
        CGPointApplyAffineTransform(CGPointMake(i->_w,0),m),
        CGPointApplyAffineTransform(CGPointMake(i->_w,i->_h),m),
        CGPointApplyAffineTransform(CGPointMake(0,i->_h),m)};
    for(int k=0;k<4;k++)if(!isfinite(q[k].x)||!isfinite(q[k].y)||
        fabs(q[k].x)>INT_MAX/2.0||fabs(q[k].y)>INT_MAX/2.0)return;
    Edges E={0};edges_poly(&E,q,4,NO);
    if(!E.n||E.maxx<=g->cx0||E.minx>=g->cx1||E.maxy<=g->cy0||E.miny>=g->cy1){
        free(E.e);empty_image_clip(g);return;
    }
    uint8_t *next=calloc(x->_w,x->_h);if(!next){free(E.e);return;}
    ImageClip p={next,i,inv,mw_bitmap_nearest(i->_interpolate,g->interp==kCGInterpolationNone),
                 g->cx1,g->cy1,g->cx0,g->cy0};
    raster(x,&E,NO,ctx_antialias(x),image_clip_sink,&p);free(E.e);
    if(p.x0>=p.x1||p.y0>=p.y1){free(next);empty_image_clip(g);return;}
    free(g->mask);g->mask=next;
    g->cx0=p.x0;g->cy0=p.y0;g->cx1=p.x1;g->cy1=p.y1;
}

void CGContextDrawTiledImage(CGContextRef c, CGRect r, CGImageRef image) {
    _MWCGImage *i = I(image);
    if (!c || !i || !i->_f.ok || !i->_w || !i->_h || i->_w > INT_MAX || i->_h > INT_MAX ||
        !isfinite(r.origin.x) || !isfinite(r.origin.y) ||
        !isfinite(r.size.width) || !isfinite(r.size.height) ||
        r.size.width <= 0 || r.size.height <= 0) return;
    _MWCGContext *x = C(c);
    if (G->cx0 >= G->cx1 || G->cy0 >= G->cy1) return;

    /* Same source top-left to user-space transform as DrawImage. The
     * inverse CTM maps pixel centres to the unbounded repeating image. */
    CGAffineTransform m = CGAffineTransformMake(r.size.width / i->_w, 0, 0,
            -r.size.height / i->_h, r.origin.x, r.origin.y + r.size.height);
    m = CGAffineTransformConcat(CGAffineTransformConcat(m,G->ctm),to_pixels(x));
    CGFloat determinant = m.a * m.d - m.b * m.c;
    if (!finite_transform(m) || !isfinite(determinant) || determinant == 0) return;
    Paint p = {0};
    p.at = tiled_image_at; p.img = i; p.inv = CGAffineTransformInvert(m);
    if (!finite_transform(p.inv)) return;
    p.nearest = mw_bitmap_nearest(i->_interpolate,G->interp == kCGInterpolationNone);
    p.tint[0] = G->fill[0] * G->fill[3]; p.tint[1] = G->fill[1] * G->fill[3];
    p.tint[2] = G->fill[2] * G->fill[3]; p.tint[3] = G->fill[3];

    /* Clip extent is in device pixel rows. Existing paint logic applies
     * the fractional clip mask and global alpha/blend. No current-path
     * change and no new clip or saved state. */
    CGPoint q[4] = {{G->cx0,G->cy0},{G->cx1,G->cy0},
                    {G->cx1,G->cy1},{G->cx0,G->cy1}};
    for (int k = 0; k < 4; ++k) {
        CGPoint mapped = CGPointApplyAffineTransform(q[k],p.inv);
        if (!isfinite(mapped.x) || !isfinite(mapped.y)) return;
    }
    Edges E = {0};
    edges_poly(&E,q,4,NO);
    paint_raster(x,&E,NO,ctx_antialias(x),&p);
    free(E.e);
}

/* ---------------------------------------------------------------- path queries */
bool CGPathContainsPoint(CGPathRef p, const CGAffineTransform *t, CGPoint pt, bool eo) {
    if (!p) return false;
    /* The public transform maps the queried point into path coordinates,
     * not the path into the query's coordinates. This also handles singular
     * transforms without needing an inverse or distorting the path. */
    if (t) pt = CGPointApplyAffineTransform(pt, *t);
    if (!isfinite(pt.x) || !isfinite(pt.y)) return false;
    Polys ps = {0};
    flatten(P(p), CGAffineTransformIdentity, &ps);
    int wind = 0;
    for (size_t k = 0; k < ps.n; k++) {
        Poly *l = &ps.v[k];
        for (size_t i = 0; i < l->n && l->n > 2; i++) {
            CGPoint a = l->p[i], b = l->p[(i + 1) % l->n];
            if ((a.y <= pt.y) != (b.y <= pt.y)) {
                CGFloat x = a.x + (pt.y - a.y) * (b.x - a.x) / (b.y - a.y);
                if (x > pt.x) wind += b.y > a.y ? 1 : -1;
            }
        }
    }
    polys_free(&ps);
    return eo ? (wind & 1) : wind != 0;
}
/* Public context hit testing operates on its explicitly closed subpaths.
 * Keep the stored device-space path unchanged. Reuse the ordinary fill and
 * stroke geometry, not a paint operation or pixel readback. */
static _MWCGPath *closed_path_copy(_MWCGPath *source) {
    _MWCGPath *out = [[_MWCGPath alloc] init];
    size_t begin = 0;
    for (size_t i=0;i<source->_n;i++) {
        const Elem *e = &source->_e[i];
        if (e->type == E_MOVE) begin = i;
        if (e->type != E_CLOSE) continue;
        for (size_t j=begin;j<=i;j++) {
            const Elem *part = &source->_e[j];
            pelem(out,part->type,ppointcount(part->type),part->p,NULL);
        }
        begin = i+1;
    }
    return out;
}
bool CGContextPathContainsPoint(CGContextRef c, CGPoint pt, CGPathDrawingMode mode) {
    if (!c || !isfinite(pt.x) || !isfinite(pt.y)) return false;
    BOOL fill = mode == kCGPathFill || mode == kCGPathEOFill ||
                mode == kCGPathFillStroke || mode == kCGPathEOFillStroke;
    BOOL stroke = mode == kCGPathStroke || mode == kCGPathFillStroke || mode == kCGPathEOFillStroke;
    BOOL eo = mode == kCGPathEOFill || mode == kCGPathEOFillStroke;
    if (!fill && !stroke) return false;
    _MWCGContext *x = C(c);
    _MWCGPath *closed = closed_path_copy(x->_path);
    BOOL found = NO;
    if (closed->_n) {
        /* Current CTM maps the supplied user-space point to the stored
         * path, including when the CTM changed after path construction. */
        if (fill) found = CGPathContainsPoint((CGPathRef)closed,&G->ctm,pt,eo);
        if (!found && stroke) {
            CGPoint dev = CGPointApplyAffineTransform(pt,G->ctm);
            CGPoint sample = CGPointApplyAffineTransform(dev,to_pixels(x));
            if (isfinite(sample.x) && isfinite(sample.y)) {
                CGFloat hw = G->lw * line_scale(G) / 2;
                if (hw <= 0) hw = 0.5;
                if (isfinite(hw)) {
                    Edges E = {0};
                    stroke_edges(x,closed,hw,&E);
                    /* The ordinary stroke outline consists of consistently
                     * oriented polygons; their nonzero winding is the
                     * painted-region predicate. Clip and paint alpha do not
                     * enter a path query. */
                    int winding = 0;
                    for (size_t i=0;i<E.n;i++) {
                        const Edge *e=&E.e[i];
                        winding += e->dir * mw_cg_winding_edge(e->x0,e->y0,e->x1,e->y1,sample.x,sample.y);
                    }
                    found = winding != 0;
                    free(E.e);
                }
            }
        }
    }
    [closed release];
    return found;
}
void CGPathApply(CGPathRef p, void *info, CGPathApplierFunction f) {
    if (!p || !f) return;
    for (size_t i = 0; i < P(p)->_n; i++) {
        Elem *e = &P(p)->_e[i];
        CGPathElement el = {(CGPathElementType)e->type, e->p};
        f(info, &el);
    }
}
/* Block application shares the existing ordered public path traversal.
 * The block is synchronous and not stored. As with CGPathApply, callers
 * must not mutate the traversed path while inspecting its elements. */
static void mw_path_apply_block(void *context,const CGPathElement *element) {
    void (^block)(const CGPathElement *)=(void (^)(const CGPathElement *))context;
    block(element);
}
void CGPathApplyWithBlock(CGPathRef p,void (^block)(const CGPathElement *)) {
    if(!p||!block)return;
    CGPathRetain(p);
    @try { CGPathApply(p,(void *)block,mw_path_apply_block); }
    @finally { CGPathRelease(p); }
}
/* view clipping: the box only (no mask), on whole device pixels; rotated CTMs fall back to a path clip */
void _mwCGContextClipToRectAligned(CGContextRef c, CGRect r) {
    if (!c) return;
    GState *g = G;
    /* Private view clipping preserves the path, as does its aligned branch. */
    if (g->ctm.b != 0 || g->ctm.c != 0) { clip_rect(C(c), r); return; }
    CGRect d = CGRectApplyAffineTransform(r, g->ctm);
    int h = (int)C(c)->_h;
    int x0 = (int)lround(d.origin.x), x1 = (int)lround(d.origin.x + d.size.width);
    int y0 = h - (int)lround(d.origin.y + d.size.height), y1 = h - (int)lround(d.origin.y);
    if (x0 > g->cx0) g->cx0 = x0; if (y0 > g->cy0) g->cy0 = y0;
    if (x1 < g->cx1) g->cx1 = x1; if (y1 < g->cy1) g->cy1 = y1;
    if (g->cx1 < g->cx0) g->cx1 = g->cx0;
    if (g->cy1 < g->cy0) g->cy1 = g->cy0;
}

/* ======================================================================= reusable ordinary CGLayer */
@interface _MWCGLayer : NSObject {
@public CGContextRef context; CGSize size;
} @end
@implementation _MWCGLayer
- (void)dealloc { CGContextRelease(context); [super dealloc]; }
@end
CGLayerRef CGLayerCreateWithContext(CGContextRef parent,CGSize size,CFDictionaryRef aux){
    if(!parent)return NULL;
    CGColorSpaceRef cs=CGBitmapContextGetColorSpace(parent);
    size_t n=CGColorSpaceGetNumberOfComponents(cs),w,h;
    CGColorSpaceRef fallback=NULL;
    if(n!=1&&n!=3){fallback=CGColorSpaceCreateDeviceRGB();cs=fallback;n=3;}
    if(!cs||!mw_layer_dimensions(size.width,size.height,n,&w,&h)){CGColorSpaceRelease(fallback);return NULL;}
    CGContextRef c=CGBitmapContextCreate(NULL,w,h,8,0,cs,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(fallback);
    if(!c)return NULL;
    /* Logical size, represented color space and ordinary raster defaults;
     * no inherited transient clip, parent transform, shadow or blend. */
    CGContextScaleCTM(c,w/size.width,h/size.height);
    CGContextSetInterpolationQuality(c,CGContextGetInterpolationQuality(parent));
    _MWCGLayer *layer=[[_MWCGLayer alloc]init];
    if(!layer){CGContextRelease(c);return NULL;}
    layer->size=size;layer->context=c;return (CGLayerRef)layer;
}
CGLayerRef CGLayerRetain(CGLayerRef l){if(l)[(id)l retain];return l;}
void CGLayerRelease(CGLayerRef l){if(l)[(id)l release];}
CGContextRef CGLayerGetContext(CGLayerRef l){return l?((_MWCGLayer*)l)->context:NULL;}
CGSize CGLayerGetSize(CGLayerRef l){return l?((_MWCGLayer*)l)->size:CGSizeZero;}
void CGContextDrawLayerInRect(CGContextRef c,CGRect rect,CGLayerRef l){
    if(!c||!l||!isfinite(rect.origin.x)||!isfinite(rect.origin.y)||
       !isfinite(rect.size.width)||!isfinite(rect.size.height)||rect.size.width==0||rect.size.height==0)return;
    CGImageRef snapshot=CGBitmapContextCreateImage(CGLayerGetContext(l));
    if(!snapshot)return;
    CGContextDrawImage(c,rect,snapshot);CGImageRelease(snapshot);
}
void CGContextDrawLayerAtPoint(CGContextRef c,CGPoint origin,CGLayerRef l){
    if(l){CGSize size=CGLayerGetSize(l);CGContextDrawLayerInRect(c,CGRectMake(origin.x,origin.y,size.width,size.height),l);}
}
