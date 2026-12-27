/* Pure accumulation of nonempty finite glyph path rectangles. */
#pragma once
#include <stdbool.h>
#include <math.h>
typedef struct { bool hasInk; double minX,minY,maxX,maxY; } MWCTInkExtent;
static inline void mw_ct_ink_add(MWCTInkExtent *e,double x,double y,double w,double h) {
    if (!isfinite(x)||!isfinite(y)||!isfinite(w)||!isfinite(h)||w<=0||h<=0) return;
    double right=x+w,top=y+h;
    if (!isfinite(right)||!isfinite(top)||right<=x||top<=y) return;
    if (!e->hasInk) { *e=(MWCTInkExtent){true,x,y,right,top}; return; }
    e->minX=fmin(e->minX,x); e->minY=fmin(e->minY,y);
    e->maxX=fmax(e->maxX,right); e->maxY=fmax(e->maxY,top);
}
