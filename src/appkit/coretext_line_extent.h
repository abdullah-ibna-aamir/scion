/* Typographic rectangles for Scion's horizontal CoreText line model.
 * The same run-extents operation supplies both normal shifted bounds and
 * bounds with cross-stream baseline shifts excluded. */
#ifndef SCION_CORETEXT_LINE_EXTENT_H
#define SCION_CORETEXT_LINE_EXTENT_H
#include <math.h>
typedef struct { double ascent, descent; } MWCTVerticalExtent;
typedef struct { double x, y, w, h; } MWCTTypographicRect;

static inline MWCTVerticalExtent mw_ct_extent_add(MWCTVerticalExtent e, double ascent,
                                                   double descent, double baseline) {
    e.ascent = fmax(e.ascent, ascent + baseline);
    e.descent = fmax(e.descent, descent - baseline);
    return e;
}
static inline MWCTTypographicRect mw_ct_typographic_rect(MWCTVerticalExtent e, double width,
                                                        double leading, int exclude_leading) {
    return (MWCTTypographicRect){0, -e.descent, width,
        e.ascent + e.descent + (exclude_leading ? 0 : leading)};
}
#endif
