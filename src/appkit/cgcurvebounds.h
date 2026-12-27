/* Tight bounds of one coordinate of a Bezier segment, not its control hull.
 * Independent of Objective-C so the same math can be checked on host builds. */
#pragma once
#include <float.h>
#include <math.h>

static inline void mw_bound_point(double v, double *lo, double *hi) {
    *lo = fmin(*lo, v);
    *hi = fmax(*hi, v);
}
static inline double mw_lerp(double a, double b, double t) {
    return (1.0 - t) * a + t * b;
}
static inline void mw_quad_bounds(double a, double b, double c, double *lo, double *hi) {
    mw_bound_point(a, lo, hi);
    mw_bound_point(c, lo, hi);
    if ((a <= b && b <= c) || (c <= b && b <= a)) return;
    double scale = fmax(fabs(a), fmax(fabs(b), fabs(c))) > DBL_MAX / 4 ? 0.25 : 1;
    double d0 = b * scale - a * scale, d1 = c * scale - b * scale;
    double s = fmax(fabs(d0), fabs(d1));
    d0 /= s; d1 /= s;
    double t = d0 / (d0 - d1);
    if (t > 0 && t < 1) mw_bound_point(mw_lerp(mw_lerp(a,b,t), mw_lerp(b,c,t), t), lo, hi);
}
static inline void mw_cubic_extremum(double a, double b, double c, double d, double t,
                                      double *lo, double *hi) {
    if (!(t > 0 && t < 1)) return;
    double ab = mw_lerp(a,b,t), bc = mw_lerp(b,c,t), cd = mw_lerp(c,d,t);
    mw_bound_point(mw_lerp(mw_lerp(ab,bc,t), mw_lerp(bc,cd,t), t), lo, hi);
}
static inline void mw_cubic_bounds(double a, double b, double c, double d, double *lo, double *hi) {
    mw_bound_point(a, lo, hi);
    mw_bound_point(d, lo, hi);
    if ((a <= b && b <= c && c <= d) || (d <= c && c <= b && b <= a)) return;
    double scale = fmax(fmax(fabs(a),fabs(b)), fmax(fabs(c),fabs(d))) > DBL_MAX / 4 ? 0.25 : 1;
    double d0 = b * scale - a * scale, d1 = c * scale - b * scale, d2 = d * scale - c * scale;
    double s = fmax(fmax(fabs(d0),fabs(d1)),fabs(d2));
    d0 /= s; d1 /= s; d2 /= s;
    /* B'(t)/3 is A*t*t + B*t + C. Use the product of the roots for
     * the second root rather than subtracting almost equal numbers. */
    double A = (d2 - d1) - (d1 - d0), B = 2 * (d1 - d0), C = d0;
    if (A == 0) {
        if (B != 0) mw_cubic_extremum(a,b,c,d, -C/B, lo,hi);
    } else {
        double disc = B*B - 4*A*C;
        if (disc < 0) return;
        if (disc == 0) {
            mw_cubic_extremum(a,b,c,d, -B/(2*A), lo,hi);
        } else {
            double q = -0.5 * (B + copysign(sqrt(disc), B));
            mw_cubic_extremum(a,b,c,d, q/A, lo,hi);
            mw_cubic_extremum(a,b,c,d, C/q, lo,hi);
        }
    }
}
