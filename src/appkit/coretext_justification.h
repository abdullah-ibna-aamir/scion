#ifndef MW_CORETEXT_JUSTIFICATION_H
#define MW_CORETEXT_JUSTIFICATION_H
#include <math.h>
#include <stddef.h>
/* LTR inter-word justification: positive changes distributed evenly among
 * ordinary gaps; squeezing is proportional to available space and never
 * reverses a glyph advance. Unsupported targets fail without mutation. */
typedef struct { double delta, perGap, compression; } MWCTJustification;
static inline int mw_ct_justification(double visibleWidth, double factor, double target,
                                      size_t count, double gapWidth, MWCTJustification *out) {
    *out=(MWCTJustification){0};
    if (!isfinite(visibleWidth)||visibleWidth<0||!isfinite(factor)||!isfinite(target)||target<0||
        !isfinite(gapWidth)||gapWidth<0) return 0;
    double delta=(target-visibleWidth)*fmax(0,fmin(1,factor));
    if (delta==0) return 1;
    if (!count || (delta<0 && (gapWidth<=0 || -delta>gapWidth))) return 0;
    out->delta=delta;
    if (delta>0) out->perGap=delta/count;
    else out->compression=delta/gapWidth;
    return 1;
}
static inline double mw_ct_justified_gap(MWCTJustification j,double width) {
    return fmax(0,width+j.perGap+width*j.compression);
}
#endif
