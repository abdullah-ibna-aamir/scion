#ifndef MW_SCROLL_INDICATOR_MODEL_H
#define MW_SCROLL_INDICATOR_MODEL_H
#include <math.h>
typedef struct { double width,height,vertical,horizontal; } MWScrollTile;
typedef struct { double proportion,value; int enabled; } MWScrollIndicator;
static inline double mw_scroll_nonnegative(double x){return isfinite(x)&&x>0?x:0;}
static inline MWScrollTile mw_scroll_tile(double w,double h,double border,double width,double docW,double docH,int wantsV,int wantsH,int autohide){
    w=fmax(0,mw_scroll_nonnegative(w)-2*mw_scroll_nonnegative(border));
    h=fmax(0,mw_scroll_nonnegative(h)-2*mw_scroll_nonnegative(border));
    width=mw_scroll_nonnegative(width);double v=fmin(w,width),s=fmin(h,width);
    int showV=wantsV&&!autohide,showH=wantsH&&!autohide;
    /* A visible bar can make the other dimension overflow. Monotonic,
       two-axis fixed point with at most two additions. */
    if(autohide)for(int pass=0;pass<3;pass++){
        if(wantsV&&docH>h-(showH?s:0))showV=1;
        if(wantsH&&docW>w-(showV?v:0))showH=1;
    }
    return (MWScrollTile){w-(showV?v:0),h-(showH?s:0),showV?v:0,showH?s:0};
}
static inline MWScrollIndicator mw_scroll_indicator(double extent,double visible,double offset){
    extent=mw_scroll_nonnegative(extent);visible=mw_scroll_nonnegative(visible);
    if(extent<=visible||extent<=0)return (MWScrollIndicator){1,0,0};
    double p=visible/extent,val=isfinite(offset)?fmin(1,fmax(0,offset/(extent-visible))):0;
    return (MWScrollIndicator){p,val,1};
}
static inline double mw_scroll_knob_length(double track,double proportion){
    track=mw_scroll_nonnegative(track);
    return fmin(track,fmax(16,track*fmin(1,fmax(0,proportion))));
}
#endif
