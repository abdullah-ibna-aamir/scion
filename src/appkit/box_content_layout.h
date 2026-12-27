/* Geometry of ordinary untitled boxes with a border and margins. */
#pragma once
#include <math.h>
typedef struct { double x,y,w,h; } MWBoxRect;
static inline double mw_box_padding(double margin,double border) {
    return (isfinite(margin)?fmax(0,margin):0)+(isfinite(border)?fmax(0,border):0);
}
static inline MWBoxRect mw_box_content(MWBoxRect bounds,double mx,double my,double border) {
    double w=fmax(0,bounds.w),h=fmax(0,bounds.h);
    double x=fmin(w/2,mw_box_padding(mx,border)),y=fmin(h/2,mw_box_padding(my,border));
    return (MWBoxRect){bounds.x+x,bounds.y+y,w-2*x,h-2*y};
}
static inline MWBoxRect mw_box_around(MWBoxRect content,double mx,double my,double border) {
    double x=mw_box_padding(mx,border),y=mw_box_padding(my,border);
    return (MWBoxRect){content.x-x,content.y-y,fmax(0,content.w)+2*x,fmax(0,content.h)+2*y};
}
