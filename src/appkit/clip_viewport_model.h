#ifndef MW_CLIP_VIEWPORT_MODEL_H
#define MW_CLIP_VIEWPORT_MODEL_H
#include <math.h>
typedef struct { double min,length; } MWClipAxis;
static inline double mw_clip_nonnegative(double n) {return isfinite(n)&&n>0?n:0;}
static inline MWClipAxis mw_clip_document_axis(double origin,double extent,double viewport) {
    return (MWClipAxis){isfinite(origin)?origin:0,fmax(mw_clip_nonnegative(extent),mw_clip_nonnegative(viewport))};
}
static inline double mw_clip_constrain_axis(double origin,double extent,double viewport,double requested) {
    MWClipAxis d=mw_clip_document_axis(origin,extent,viewport);
    if(!isfinite(requested))requested=d.min;
    return fmin(d.min+d.length-mw_clip_nonnegative(viewport),fmax(d.min,requested));
}
#endif
