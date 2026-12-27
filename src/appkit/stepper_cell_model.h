#ifndef MW_STEPPER_CELL_MODEL_H
#define MW_STEPPER_CELL_MODEL_H
#include <math.h>
typedef struct {double lo,hi,value;} MWStepperValue;
static inline double mw_stepper_bound(double value,double lo,double hi){
    return isnan(value)?lo:fmax(lo,fmin(hi,value));
}
static inline MWStepperValue mw_stepper_min(MWStepperValue v,double lo){
    if(!isfinite(lo))return v;
    v.lo=lo;if(v.hi<lo)v.hi=lo;v.value=mw_stepper_bound(v.value,v.lo,v.hi);return v;
}
static inline MWStepperValue mw_stepper_max(MWStepperValue v,double hi){
    if(!isfinite(hi))return v;
    v.hi=hi;if(v.lo>hi)v.lo=hi;v.value=mw_stepper_bound(v.value,v.lo,v.hi);return v;
}
typedef struct {double x,y,w,h;} MWStepperRect;
static inline MWStepperRect mw_stepper_center(MWStepperRect r){
    double w=fmax(0,fmin(15,r.w)),h=fmax(0,fmin(22,r.h));
    return(MWStepperRect){r.x+(r.w-w)/2,r.y+(r.h-h)/2,w,h};
}
/* Programmatic geometry only; actual input remains in the existing control. */
static inline MWStepperRect mw_stepper_half(MWStepperRect r,int up,int flipped){
    double h=r.h/2;return(MWStepperRect){r.x,r.y+((up!=flipped)?h:0),r.w,h};
}
#endif
