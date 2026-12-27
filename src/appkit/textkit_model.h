#pragma once
#include <stddef.h>
#include <stdint.h>
#include <math.h>
typedef struct { size_t location,length; } MWTKRange;
typedef struct { size_t start,end; unsigned mask; ptrdiff_t delta; } MWTKEdit;
static inline MWTKRange mw_tk_clip(MWTKRange r,size_t n) {
    if (r.location>=n) return (MWTKRange){n,0};
    if (r.length>n-r.location)r.length=n-r.location;
    return r;
}
/* Union in pre-edit coordinates, then translate the union end by the
 * new length delta. The range remains in the current storage coordinates. */
static inline int mw_tk_record_edit(MWTKEdit *e,unsigned mask,MWTKRange old,size_t newLength,size_t totalAfter) {
    if (!mask) return 1;
    if (old.location>totalAfter || newLength>totalAfter-old.location ||
        old.length>PTRDIFF_MAX || newLength>PTRDIFF_MAX ||
        totalAfter>PTRDIFF_MAX || old.length>(size_t)PTRDIFF_MAX-(totalAfter-newLength))return 0;
    size_t before=totalAfter-newLength+old.length;
    ptrdiff_t d=(ptrdiff_t)newLength-(ptrdiff_t)old.length;
    if ((d>0 && e->delta>PTRDIFF_MAX-d) || (d<0 && e->delta<PTRDIFF_MIN-d))return 0;
    size_t lo=old.location,hi=old.location+old.length;
    if(e->mask){
        if(e->start>e->end || e->end>before)return 0;
        if(e->start<lo)lo=e->start;
        if(e->end>hi)hi=e->end;
    }
    e->start=lo;e->end=(size_t)((ptrdiff_t)hi+d);e->delta+=d;e->mask|=mask;
    return 1;
}
typedef struct { double minx,miny,maxx,maxy; int valid; } MWTKBounds;
static inline void mw_tk_include(MWTKBounds *b,double x,double y,double w,double h) {
    if (!isfinite(x)||!isfinite(y)||!isfinite(w)||!isfinite(h)||w<=0||h<=0||!isfinite(x+w)||!isfinite(y+h))return;
    if(!b->valid){*b=(MWTKBounds){x,y,x+w,y+h,1};return;}
    b->minx=fmin(b->minx,x);b->miny=fmin(b->miny,y);b->maxx=fmax(b->maxx,x+w);b->maxy=fmax(b->maxy,y+h);
}
/* Pure LTR glyph-span proximity. Interior returns the actual fractional
 * advance; exterior coordinates choose the nearest span boundary. */
typedef struct {size_t index;double fraction,distance;int valid;} MWTKHit;
static inline void mw_tk_hit_span(MWTKHit *hit,size_t index,double x,double start,double width) {
    if (!isfinite(x)||!isfinite(start)||!isfinite(width)||width<=0||!isfinite(start+width))return;
    double frac=x<=start?0:x>=start+width?1:(x-start)/width;
    double d=x<=start?start-x:x>=start+width?x-(start+width):0;
    if(!hit->valid||d<hit->distance||(d==hit->distance&&frac<hit->fraction))
        *hit=(MWTKHit){index,frac,d,1};
}
/* The current framework stores a slot per UTF-16 unit, but a valid
 * surrogate pair is a single drawable scalar. Nonempty selections
 * touching one of its slots encompass the complete scalar. */
static inline MWTKRange mw_tk_expand_pair(MWTKRange r,size_t n,int startInterior,int endInterior) {
    r=mw_tk_clip(r,n);if (!r.length)return r;
    if(startInterior&&r.location){r.location--;r.length++;}
    if(endInterior&&r.length<n-r.location)r.length++;
    return r;
}
/* Association list replacement position after an existing member is
 * removed. Locate at the old slot or append if none existed. */
static inline size_t mw_tk_replacement_index(size_t prior,size_t count) {
    return prior<count?prior:count;
}
/* Intersection of two valid offsets/ranges within a bounded layout. */
static inline MWTKRange mw_tk_intersect(MWTKRange a,MWTKRange b,size_t n) {
    a=mw_tk_clip(a,n);b=mw_tk_clip(b,n);
    size_t lo=a.location>b.location?a.location:b.location;
    size_t endA=a.location+a.length,endB=b.location+b.length;
    size_t hi=endA<endB?endA:endB;
    return (MWTKRange){lo,hi>lo?hi-lo:0};
}
typedef struct { double x,y,w,h; } MWTKRect;
/* Both rects are in container coordinates; used width includes the
 * padding on either side of the positioned line content. */
static inline MWTKRect mw_tk_fragment(double width,double x,double baseline,double ascent,double descent,double leading,
                                      double advance,double trailing,double pad,int used){
    double h=fmax(0,ascent+descent+leading);
    if(!used)return (MWTKRect){0,baseline-ascent,width,h};
    double w=fmax(0,advance-trailing)+2*pad;
    return (MWTKRect){x,baseline-ascent,w,h};
}
