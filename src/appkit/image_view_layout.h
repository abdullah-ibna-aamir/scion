/* Pure destination geometry for NSImageView drawing. The enum values match
 * the public SDK constants; widgets.m verifies them at compile time. */
#ifndef SCION_APPKIT_IMAGE_VIEW_LAYOUT_H
#define SCION_APPKIT_IMAGE_VIEW_LAYOUT_H
#include <math.h>
typedef struct { double x, y, w, h; } MWImageViewRect;
enum { MWImageScaleDown, MWImageScaleStretch, MWImageScaleUnchanged, MWImageScaleFit };
enum { MWImageAlignCenter, MWImageAlignTop, MWImageAlignTopLeft, MWImageAlignTopRight,
       MWImageAlignLeft, MWImageAlignBottom, MWImageAlignBottomLeft, MWImageAlignBottomRight, MWImageAlignRight };

static inline MWImageViewRect mw_image_view_layout(MWImageViewRect b, double w, double h,
                                                   unsigned scaling, unsigned alignment, int flipped) {
    const MWImageViewRect empty = {0,0,0,0};
    if (!(b.w > 0 && b.h > 0) || !isfinite(b.x) || !isfinite(b.y) ||
        !isfinite(b.w) || !isfinite(b.h)) return empty;
    /* Keep the existing empty-image-size fallback to the view's bounds. */
    if (!(w > 0 && h > 0) || !isfinite(w) || !isfinite(h)) { w=b.w; h=b.h; }
    if (scaling == MWImageScaleStretch) { w=b.w; h=b.h; }
    else if (scaling == MWImageScaleDown || scaling == MWImageScaleFit) {
        double k = fmin(b.w/w, b.h/h);
        if (scaling == MWImageScaleFit || k < 1) { w*=k; h*=k; }
    }
    if (!(w > 0 && h > 0) || !isfinite(w) || !isfinite(h)) return empty;

    /* Slack can be negative for an unscaled oversized image; positioning
     * still honors the selected edge, and the view's normal clip crops it. */
    double dx=(b.w-w)/2, dy=(b.h-h)/2;
    switch (alignment) {
        case MWImageAlignTopLeft: case MWImageAlignLeft: case MWImageAlignBottomLeft:
            dx=0; break;
        case MWImageAlignTopRight: case MWImageAlignRight: case MWImageAlignBottomRight:
            dx=b.w-w; break;
    }
    switch (alignment) {
        case MWImageAlignTopLeft: case MWImageAlignTop: case MWImageAlignTopRight:
            dy=flipped ? 0 : b.h-h; break;
        case MWImageAlignBottomLeft: case MWImageAlignBottom: case MWImageAlignBottomRight:
            dy=flipped ? b.h-h : 0; break;
    }
    return (MWImageViewRect){b.x+dx,b.y+dy,w,h};
}
#endif
