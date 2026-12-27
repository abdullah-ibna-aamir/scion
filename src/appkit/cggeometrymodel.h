/* Pure ordinary rectangle sentinel and directed-edge geometry. */
#pragma once
#include <float.h>
#include <stdbool.h>
#include <math.h>

/* Match the existing finite representation of the unbounded sentinel,
 * including an equivalent negative-size rectangle after standardization. */
static inline bool mw_cg_rect_is_unbounded(double x,double y,double w,double h) {
    if(w<0){x+=w;w=-w;}
    if(h<0){y+=h;h=-h;}
    return x==-DBL_MAX/2 && y==-DBL_MAX/2 && w==DBL_MAX && h==DBL_MAX;
}

/* Directed crossing of a horizontal ray from (x,y). The half-open y test
 * counts shared vertices once. The stroke-outline builder stores normalized
 * ascending edges with a separate original direction. */
static inline int mw_cg_winding_edge(double x0,double y0,double x1,double y1,double x,double y) {
    if (!isfinite(x0)||!isfinite(y0)||!isfinite(x1)||!isfinite(y1)||
        !isfinite(x)||!isfinite(y)) return 0;
    if ((y0<=y)==(y1<=y)) return 0;
    double t=(y-y0)/(y1-y0);
    double crossing=x0+t*(x1-x0);
    return crossing>x ? (y1>y0?1:-1) : 0;
}
