/* Shared pure geometry for determinate progress bars. */
#pragma once
#include <math.h>

static inline double mw_progress_fill_width(double width,double value,double minimum,double maximum) {
    if (!(width>0) || !isfinite(width) || !isfinite(minimum) ||
        !isfinite(maximum) || !(maximum>minimum) || isnan(value)) return 0;
    if (value<=minimum) return 0;
    if (value>=maximum) return width;
    double span=maximum-minimum;
    /* Halving before subtraction handles even -DBL_MAX...DBL_MAX. */
    double fraction=isfinite(span) ? (value-minimum)/span :
        (value*.5-minimum*.5)/(maximum*.5-minimum*.5);
    return width*fmin(1,fmax(0,fraction));
}
