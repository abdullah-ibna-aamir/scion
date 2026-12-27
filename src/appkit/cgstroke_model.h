/* Ordinary stroke outline geometry shared by bitmap stroke and public
 * fillable path copies. Polygonal curve/circle approximations retained. */
#pragma once
#include <stddef.h>
#include <stdbool.h>
#include <math.h>
#ifdef MW_STROKE_POINT
typedef MW_STROKE_POINT MWStrokePoint;
#else
typedef struct { double x,y; } MWStrokePoint;
#endif
typedef void (*MWStrokeEmit)(void *,const MWStrokePoint *,size_t);
enum { MWStrokeButt=0,MWStrokeRoundCap=1,MWStrokeSquare=2 };
enum { MWStrokeMiter=0,MWStrokeRoundJoin=1,MWStrokeBevel=2 };
static inline int mw_stroke_orientation(const MWStrokePoint *p,size_t n){
    double area=0;
    for(size_t i=0;i<n;i++){
        MWStrokePoint a=p[i],b=p[(i+1)%n];area+=a.x*b.y-b.x*a.y;
    }
    if(!isfinite(area)||fabs(area)<1e-12)return 0;
    return area<0?-1:1;
}
static inline void mw_stroke_circle(void *ctx, MWStrokeEmit emit, MWStrokePoint c, double r) {
    int n = (int)fmin(64,fmax(8,ceil(r*2)));
    MWStrokePoint pts[64];
    for (int i = 0; i < n; i++) pts[i] = (MWStrokePoint){c.x + r * cos(6.283185307179586476925286766559 * i / n), c.y + r * sin(6.283185307179586476925286766559 * i / n)};
    emit(ctx, pts, (size_t)n);
}
static inline void mw_stroke_polyline(const MWStrokePoint *p,size_t n,bool closed,
                                      double hw,int cap,int join,double miter,
                                      void *ctx,MWStrokeEmit emit){
    if(!isfinite(hw)||hw<=0)return;
    if(closed&&n>2&&hypot(p[0].x-p[n-1].x,p[0].y-p[n-1].y)<1e-9)n--;
        if (n < 2) {
            if (n == 1 && cap == MWStrokeRoundCap) mw_stroke_circle(ctx,emit, p[0], hw);
            else if (n == 1 && cap == MWStrokeSquare) {
                MWStrokePoint q = p[0], r[4] = {{q.x - hw, q.y - hw}, {q.x + hw, q.y - hw}, {q.x + hw, q.y + hw}, {q.x - hw, q.y + hw}};
                emit(ctx, r, 4);
            }
            return;
        }
        size_t nseg = closed ? n : n - 1;
        for (size_t i = 0; i < nseg; i++) {
            MWStrokePoint a = p[i], b = p[(i + 1) % n];
            double dx = b.x - a.x, dy = b.y - a.y, len = hypot(dx, dy);
            if (!isfinite(len) || len < 1e-9) continue;
            double ux = dx / len, uy = dy / len, nx = -uy * hw, ny = ux * hw;
            if (!closed && cap == MWStrokeSquare) {
                if (i == 0) { a.x -= ux * hw; a.y -= uy * hw; }
                if (i == nseg - 1) { b.x += ux * hw; b.y += uy * hw; }
            }
            MWStrokePoint q[4] = {{a.x + nx, a.y + ny}, {b.x + nx, b.y + ny}, {b.x - nx, b.y - ny}, {a.x - nx, a.y - ny}};
            emit(ctx, q, 4);
        }
        /* joins at the inner vertices (every vertex when closed) */
        for (size_t i = closed ? 0 : 1; i < (closed ? n : n - 1); i++) {
            MWStrokePoint v = p[i], a = p[(i + n - 1) % n], b = p[(i + 1) % n];
            double d1x = v.x - a.x, d1y = v.y - a.y, d2x = b.x - v.x, d2y = b.y - v.y;
            double l1 = hypot(d1x, d1y), l2 = hypot(d2x, d2y);
            if (!isfinite(l1) || !isfinite(l2) || l1 < 1e-9 || l2 < 1e-9) continue;
            d1x /= l1; d1y /= l1; d2x /= l2; d2y /= l2;
            double cross = d1x * d2y - d1y * d2x;
            if (fabs(cross) < 1e-6 && d1x * d2x + d1y * d2y > 0) continue; /* straight on */
            if (join == MWStrokeRoundJoin) { mw_stroke_circle(ctx,emit, v, hw); continue; }
            double s = cross > 0 ? -1 : 1; /* the outer side */
            MWStrokePoint p1 = {v.x - d1y * hw * s, v.y + d1x * hw * s}, p2 = {v.x - d2y * hw * s, v.y + d2x * hw * s};
            double cosang = -(d1x * d2x + d1y * d2y), half = acos(fmax(-1, fmin(1, cosang))) / 2;
            if (join == MWStrokeMiter && half > 1e-6 && 1 / sin(half) <= miter) {
                double mx = (p1.x - v.x) + (p2.x - v.x), my = (p1.y - v.y) + (p2.y - v.y), ml = hypot(mx, my);
                if (ml > 1e-9) {
                    double dist = hw / sin(half);
                    MWStrokePoint m = {v.x + mx / ml * dist, v.y + my / ml * dist}, q[4] = {v, p1, m, p2};
                    emit(ctx, q, 4);
                    continue;
                }
            }
            MWStrokePoint t[3] = {v, p1, p2};
            emit(ctx, t, 3);
        }
        if (!closed && cap == MWStrokeRoundCap) { mw_stroke_circle(ctx,emit, p[0], hw); mw_stroke_circle(ctx,emit, p[n - 1], hw); }
}
