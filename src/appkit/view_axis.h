/* Axis-aligned NSView geometry. The origin remains separate from the
 * scale so size conversion never loses precision to a large translation. */
#ifndef SCION_APPKIT_VIEW_AXIS_H
#define SCION_APPKIT_VIEW_AXIS_H
#include <math.h>

typedef struct {
    double bounds_origin, frame_origin, frame_extent, scale;
    int reversed;
} MWViewAxis;

static inline MWViewAxis mw_view_axis(double b, double be, double f, double fe,
                                      int reversed, int scale_bounds) {
    MWViewAxis a = { b, f, fe, scale_bounds && be > 0 ? fe / be : 1.0, reversed };
    return a;
}
static inline double mw_view_axis_out(MWViewAxis a, double x) {
    double d = (x - a.bounds_origin) * a.scale;
    return a.frame_origin + (a.reversed ? a.frame_extent - d : d);
}
static inline double mw_view_axis_in(MWViewAxis a, double x) {
    double d = x - a.frame_origin;
    /* A collapsed frame has no unique inverse. Pin this axis to its local
     * origin rather than generating infinities in its siblings or children. */
    return a.bounds_origin + (a.scale == 0 ? 0 : (a.reversed ? a.frame_extent - d : d) / a.scale);
}
static inline double mw_view_axis_length_out(MWViewAxis a, double n) {
    return fabs(n * a.scale);
}
static inline double mw_view_axis_length_in(MWViewAxis a, double n) {
    return a.scale == 0 ? 0 : fabs(n / a.scale);
}
#endif
