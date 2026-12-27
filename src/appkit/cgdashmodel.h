/* Pure user-space dash phase/interval arithmetic for software paths. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <math.h>

typedef struct {
    const double *lengths;
    size_t n,index;
    bool paint;
    double remaining;
} MWDashCursor;

static inline double mw_dash_period(const double *lengths,size_t n) {
    if (!lengths || !n) return 0;
    double total=0;
    for(size_t i=0;i<n;i++) {
        if(!isfinite(lengths[i]) || lengths[i]<0) return 0;
        total+=lengths[i];
    }
    /* An odd list wraps into its complementary paint/gap sequence. */
    if(n&1) total*=2;
    return isfinite(total) && total>0 ? total : 0;
}
static inline void mw_dash_advance(MWDashCursor *d) {
    if(++d->index==d->n) d->index=0;
    d->paint=!d->paint;
    d->remaining=d->lengths[d->index];
}
static inline bool mw_dash_begin(MWDashCursor *d,const double *lengths,size_t n,double phase) {
    double period=mw_dash_period(lengths,n);
    if(!period || !isfinite(phase)) return false;
    phase=fmod(phase,period);
    if(phase<0) phase+=period;
    if(phase>=period) phase=0;
    *d=(MWDashCursor){lengths,n,0,true,lengths[0]};
    /* Preserve a zero-length painted run when exactly at its beginning. */
    while(phase>0 && phase>=d->remaining) {
        phase-=d->remaining;
        mw_dash_advance(d);
    }
    d->remaining-=phase;
    return true;
}
/* Take a finite fragment within a straight segment. A zero run is
 * returned explicitly (round-cap dots are valid geometric fragments).
 * The caller preserves an on-run across path vertices unless ended. */
static inline double mw_dash_take(MWDashCursor *d,double limit,bool *paint,bool *ended) {
    double take=fmin(limit,d->remaining);
    *paint=d->paint; *ended=take==d->remaining;
    if(*ended) mw_dash_advance(d); else d->remaining-=take;
    return take;
}
/* Dashes are measured in user units, not average device scale. The
 * coefficients are the linear part of the inverse user-to-pixel map. */
static inline double mw_dash_user_length(double dx,double dy,double a,double b,double c,double d) {
    return hypot(a*dx+c*dy,b*dx+d*dy);
}
