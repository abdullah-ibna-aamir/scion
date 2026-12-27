#ifndef MW_LEVEL_INDICATOR_MODEL_H
#define MW_LEVEL_INDICATOR_MODEL_H
#include <math.h>
#include <stddef.h>
typedef struct { double x,y,w,h; } MWLevelRect;
typedef enum { MWLevelNormal,MWLevelWarning,MWLevelCritical } MWLevelBand;
static inline double mw_level_clamp(double v,double lo,double hi) {
    if(isnan(v))return lo;
    return fmax(lo,fmin(hi,v));
}
static inline double mw_level_fraction(double v,double lo,double hi) {
    if(!(hi>lo))return 0;
    v=mw_level_clamp(v,lo,hi);
    if(v<=lo)return 0;
    if(v>=hi)return 1;
    /* Avoid overflow in a finite interval that crosses zero. */
    if(isfinite(hi-lo))return (v-lo)/(hi-lo);
    return (v*.5-lo*.5)/(hi*.5-lo*.5);
}
static inline MWLevelBand mw_level_band(double value,double warning,double critical) {
    if(critical>=warning)return value>=critical?MWLevelCritical:value>=warning?MWLevelWarning:MWLevelNormal;
    return value<=critical?MWLevelCritical:value<=warning?MWLevelWarning:MWLevelNormal;
}
static inline double mw_level_tick_value(double lo,double hi,size_t index,size_t count) {
    if(count<2||index==0)return lo;
    if(index>=count-1)return hi;
    double t=(double)index/(double)(count-1);
    return (1-t)*lo+t*hi;
}
static inline int mw_level_major_tick(size_t index,size_t count,size_t major) {
    if(!major||!count)return 0;
    if(major>=count)return 1;
    if(major==1)return index==0;
    double logical=(double)index*(major-1)/(count-1);
    size_t closest=(size_t)round(logical);
    return index==(size_t)round((double)closest*(count-1)/(major-1));
}
/* Track and ticks stay inside the supplied drawing frame, including its origin.
 * Position zero places ticks below a horizontal or left of a vertical meter. */
static inline MWLevelRect mw_level_track(MWLevelRect r,int ticks,int position,int flipped) {
    if(!isfinite(r.w)||!isfinite(r.h)||r.w<=0||r.h<=0)return (MWLevelRect){r.x,r.y,0,0};
    int vertical=r.h>r.w;
    double cross=vertical?r.w:r.h;
    double reserve=ticks?fmin(7,cross/2):0,thick=fmin(10,cross-reserve);
    double offset=(cross-reserve-thick)/2;
    if(vertical) {
        if(!position)offset+=reserve;
        return (MWLevelRect){r.x+offset,r.y,thick,r.h};
    }
    if((!position&&!flipped)||(position&&flipped))offset+=reserve;
    return (MWLevelRect){r.x,r.y+offset,r.w,thick};
}
static inline MWLevelRect mw_level_tick_rect(MWLevelRect r,size_t i,size_t count,size_t major,int position,int flipped) {
    if(!count||i>=count||r.w<=0||r.h<=0)return (MWLevelRect){0,0,0,0};
    MWLevelRect track=mw_level_track(r,1,position,flipped);
    int vertical=r.h>r.w;
    double t=count<2?0:(double)i/(double)(count-1);
    double axis=vertical?r.h:r.w,thickness=fmin(axis,1);
    double len=mw_level_major_tick(i,count,major)?5:3;
    if(vertical) {
        double y=r.y+(flipped?1-t:t)*(axis-thickness);
        double available=position?r.x+r.w-(track.x+track.w):track.x-r.x;
        len=fmin(len,fmax(0,available));
        return (MWLevelRect){position?track.x+track.w:track.x-len,y,len,thickness};
    }
    int high=(position&&!flipped)||(!position&&flipped);
    double x=r.x+t*(axis-thickness),available=high?r.y+r.h-(track.y+track.h):track.y-r.y;
    len=fmin(len,fmax(0,available));
    return (MWLevelRect){x,high?track.y+track.h:track.y-len,thickness,len};
}
static inline MWLevelRect mw_level_fill(MWLevelRect track,double fraction,int vertical,int flipped) {
    fraction=mw_level_clamp(fraction,0,1);
    if(vertical){double h=track.h*fraction;return (MWLevelRect){track.x,track.y+(flipped?track.h-h:0),track.w,h};}
    return (MWLevelRect){track.x,track.y,track.w*fraction,track.h};
}
#endif
