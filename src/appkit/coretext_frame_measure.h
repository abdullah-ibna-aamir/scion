#ifndef MW_CORETEXT_FRAME_MEASURE_H
#define MW_CORETEXT_FRAME_MEASURE_H
#include <math.h>
typedef struct { double width,height; } MWCTFrameMeasure;
static inline int mw_ct_has_frame_space(double width,double height) {
    return width>0&&height>0;
}
static inline double mw_ct_measured_line_width(double indent,double tail,double visible) {
    /* A negative tail indent reserves points from the trailing margin;
     * positive tail indent is a right-edge position, not added padding. */
    return fmax(0,indent+fmax(0,visible)-fmin(0,tail));
}
static inline void mw_ct_frame_measure_add(MWCTFrameMeasure *m,double indent,double tail,
                                           double visible,double fromTop) {
    m->width=fmax(m->width,mw_ct_measured_line_width(indent,tail,visible));
    m->height=fmax(m->height,fromTop);
}
static inline double mw_ct_measured_dimension(double measured,double limit) {
    return fmin(limit,ceil(fmax(0,measured)));
}
#endif
