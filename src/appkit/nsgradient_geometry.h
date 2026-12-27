/* User-space convenience geometry for ordinary AppKit gradients. */
#pragma once
#include "cglineargradient_model.h"
static inline bool mw_gradient_rect_valid(double x,double y,double w,double h) {
    return isfinite(x)&&isfinite(y)&&isfinite(w)&&isfinite(h)&&
        w>0&&h>0&&isfinite(x+w)&&isfinite(y+h);
}
static inline bool mw_nsgradient_axial(double x,double y,double w,double h,double angle,
        MWGradientPoint *start,MWGradientPoint *end) {
    if(!mw_gradient_rect_valid(x,y,w,h)||!isfinite(angle))return false;
    double a=fmod(angle,360)*0.01745329251994329577, dx=cos(a),dy=sin(a);
    double half=fabs(dx)*(w/2)+fabs(dy)*(h/2);
    double cx=x+w/2,cy=y+h/2;
    *start=(MWGradientPoint){cx-half*dx,cy-half*dy};
    *end=(MWGradientPoint){cx+half*dx,cy+half*dy};
    return half>0&&isfinite(start->x)&&isfinite(start->y)&&isfinite(end->x)&&isfinite(end->y);
}
static inline bool mw_nsgradient_radial(double x,double y,double w,double h,double rx,double ry,
        MWGradientPoint *center,double *radius) {
    if(!mw_gradient_rect_valid(x,y,w,h)||!isfinite(rx)||!isfinite(ry))return false;
    center->x=x+w/2+rx*(w/2); center->y=y+h/2+ry*(h/2);
    *radius=hypot(fmax(fabs(center->x-x),fabs(center->x-(x+w))),
                  fmax(fabs(center->y-y),fabs(center->y-(y+h))));
    return isfinite(*radius)&&*radius>0;
}
