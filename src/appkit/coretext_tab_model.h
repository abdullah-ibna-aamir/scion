/* Nearest ordinary left tab geometry; other stops retain the old fallback. */
#pragma once
#include <stdbool.h>
#include <math.h>
#include "coretext_typesetter_model.h"
static inline double mw_ct_tab_candidate(double pen, double chosen, double candidate) {
    return isfinite(candidate) && candidate > pen && candidate < chosen ? candidate : chosen;
}
static inline double mw_ct_tab_advance_for_stop(double pen, double chosen, bool left, double interval) {
    return left && isfinite(chosen) && chosen > pen ? chosen - pen : mw_ct_repeating_tab_advance(pen, interval);
}

/* Align a following ordinary LTR field to the explicit anchor. The first
 * usable stop wins; reject an anchor whose aligned field overlaps the pen.
 * Alignment: 0 left, 1 right, 2 centered. Other types use old fallback. */
typedef struct {double anchor,start;} MWCTAlignedTab;
static inline MWCTAlignedTab mw_ct_aligned_tab_consider(MWCTAlignedTab best,double pen,double anchor,double width,int alignment){
    if(!isfinite(anchor)||!isfinite(width)||width<0||anchor<=pen||anchor>=best.anchor||alignment<0||alignment>2)return best;
    double start=anchor-width*(alignment==1?1.0:alignment==2?.5:0.0);
    if(start>pen)return(MWCTAlignedTab){anchor,start};
    return best;
}
static inline double mw_ct_aligned_tab_advance(MWCTAlignedTab best,double pen,double interval){
    return isfinite(best.anchor)?best.start-pen:mw_ct_repeating_tab_advance(pen,interval);
}
