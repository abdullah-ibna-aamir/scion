#ifndef MW_CORETEXT_CGFONT_MODEL_H
#define MW_CORETEXT_CGFONT_MODEL_H
#include <math.h>
/* Graphics-font creation zero point size uses default 12 rather than
 * inheriting the point size of the graphics font carrier. */
static inline double mw_ct_graphics_font_size(double size) {
    return isfinite(size)&&size>0?size:12;
}
#endif
