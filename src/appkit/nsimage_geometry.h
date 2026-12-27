/* Detached NSImage source rectangles are in image points, bottom-up. */
#ifndef MW_NSIMAGE_GEOMETRY_H
#define MW_NSIMAGE_GEOMETRY_H
#include <stdbool.h>
#include <math.h>
typedef struct { double x,y,w,h; } MWImageRect;
typedef struct { MWImageRect whole,clip; bool needsClip; } MWImageGeometry;
static inline bool mw_image_rect_valid(MWImageRect r) {
    return isfinite(r.x)&&isfinite(r.y)&&isfinite(r.w)&&isfinite(r.h)&&
           r.w>0&&r.h>0&&isfinite(r.x+r.w)&&isfinite(r.y+r.h);
}
static inline bool mw_image_normalize_source(MWImageRect *s,double w,double h) {
    if(!s||!isfinite(w)||!isfinite(h)||w<=0||h<=0)return false;
    if(s->x==0&&s->y==0&&s->w==0&&s->h==0)*s=(MWImageRect){0,0,w,h};
    return mw_image_rect_valid(*s);
}
static inline bool mw_image_point_destination(MWImageRect *d,MWImageRect source,double w,double h,
                                               double x,double y,bool legacyFlipped) {
    if(!d||!mw_image_normalize_source(&source,w,h))return false;
    *d=(MWImageRect){x,legacyFlipped?y-source.h:y,source.w,source.h};
    return mw_image_rect_valid(*d);
}
static inline bool mw_image_draw_geometry(MWImageGeometry *g,MWImageRect dst,MWImageRect src,
                                          double w,double h,bool flipped) {
    if(!g||!mw_image_rect_valid(dst)||!mw_image_normalize_source(&src,w,h))return false;
    double x0=fmax(0,src.x),x1=fmin(w,src.x+src.w);
    double y0=fmax(0,src.y),y1=fmin(h,src.y+src.h);
    if(x1<=x0||y1<=y0)return false;
    double sx=dst.w/src.w,sy=dst.h/src.h;
    double sourceTop=src.y+src.h;
    g->whole=(MWImageRect){dst.x-src.x*sx,
        dst.y-(flipped?h-sourceTop:src.y)*sy,w*sx,h*sy};
    /* Keep the requested scale and origin when clipping to actual content. */
    g->clip=(MWImageRect){dst.x+(x0-src.x)*sx,
        dst.y+(flipped?sourceTop-y1:y0-src.y)*sy,(x1-x0)*sx,(y1-y0)*sy};
    g->needsClip=x0!=0||y0!=0||x1!=w||y1!=h;
    return mw_image_rect_valid(g->whole)&&mw_image_rect_valid(g->clip);
}
#endif
