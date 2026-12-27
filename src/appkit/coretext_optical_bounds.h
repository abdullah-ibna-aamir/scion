#ifndef MW_CORETEXT_OPTICAL_BOUNDS_H
#define MW_CORETEXT_OPTICAL_BOUNDS_H
#include <math.h>
/* The bundled faces have no AAT opbd table: ordinary typographic optical
 * fallback in the current font coordinate model is advance x ascent/descent. */
typedef struct { double x,y,w,h; } MWCTOpticalRect;
static inline MWCTOpticalRect mw_ct_optical_rect(double advance,double ascent,double descent) {
    return (MWCTOpticalRect){0,-descent,fmax(0,advance),fmax(0,ascent+descent)};
}
static inline MWCTOpticalRect mw_ct_optical_union(MWCTOpticalRect a,MWCTOpticalRect b) {
    /* All glyphs share the font's typographic baseline and origin. Preserve
     * a zero-width mark's height rather than treating it as absent. */
    return (MWCTOpticalRect){0,fmin(a.y,b.y),fmax(a.w,b.w),
                              fmax(a.y+a.h,b.y+b.h)-fmin(a.y,b.y)};
}
#endif
