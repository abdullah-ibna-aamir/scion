/* Inside frames are the nonoverlapping union of at most four strips. */
#ifndef MW_NSFRAME_MODEL_H
#define MW_NSFRAME_MODEL_H
#include "nsimage_geometry.h"
#include <stddef.h>
static inline size_t mw_frame_strips(MWImageRect r,double width,MWImageRect out[4]){
    if(!out||!mw_image_rect_valid(r)||!isfinite(width)||width<=0)return 0;
    if(width>=r.w/2||width>=r.h/2){out[0]=r;return 1;}
    out[0]=(MWImageRect){r.x,r.y,r.w,width};
    out[1]=(MWImageRect){r.x,r.y+r.h-width,r.w,width};
    out[2]=(MWImageRect){r.x,r.y+width,width,r.h-2*width};
    out[3]=(MWImageRect){r.x+r.w-width,r.y+width,width,r.h-2*width};
    return 4;
}
#endif
