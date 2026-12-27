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
/* Drawing options choose first-line baseline vs line-fragment coordinates;
 * positive constraints only. Font-leading is an explicit optional metric. */
typedef struct {double y,width,height;} MWTKDrawing;
static inline MWTKDrawing mw_tk_drawing_single(double advance,double ascent,double descent,double leading,double maxWidth,int includeLeading){
    return (MWTKDrawing){-descent,maxWidth>0?fmin(maxWidth,advance):advance,ascent+descent+(includeLeading?leading:0)};
}
static inline double mw_tk_include_line_leading(double actual,double existing,int includeLeading){
    return includeLeading?fmax(0,actual-existing):0;
}
/* Offset a bounded reveal rectangle into the text view's local coordinates. */
static inline MWTKRect mw_tk_reveal_rect(MWTKBounds b,double x,double y){
    return b.valid?(MWTKRect){b.minx+x,b.miny+y,b.maxx-b.minx,b.maxy-b.miny}:(MWTKRect){0,0,0,0};
}
typedef struct {double x,y,width,height;} MWTKAttachment;
static inline MWTKAttachment mw_tk_attachment(double x,double y,double w,double h,double iw,double ih){
    if(!isfinite(w)||!isfinite(h)||w<=0||h<=0){x=y=0;w=iw;h=ih;}
    return(MWTKAttachment){isfinite(x)?x:0,isfinite(y)?y:0,isfinite(w)&&w>0?w:0,isfinite(h)&&h>0?h:0};
}
static inline int mw_tk_attachment_advance(MWTKAttachment a,double *advance,double *ascent,double *descent){
    if(a.width<=0||a.height<=0)return 0;
    *advance=a.width;*ascent=fmax(*ascent,a.y+a.height);*descent=fmax(*descent,-a.y);return 1;
}
static inline int mw_tk_temp_splice(MWTKRange r,ptrdiff_t delta,size_t before,size_t after,MWTKRange *old){
    if(r.location>after||r.length>after-r.location||before>PTRDIFF_MAX||after>PTRDIFF_MAX||
       (ptrdiff_t)after-(ptrdiff_t)before!=delta||(delta>0&&(size_t)delta>r.length)||
       (delta<0&&delta<PTRDIFF_MIN+(ptrdiff_t)r.length))return 0;
    ptrdiff_t previous=(ptrdiff_t)r.length-delta;
    if(previous<0||r.location>before||(size_t)previous>before-r.location)return 0;
    *old=(MWTKRange){r.location,(size_t)previous};return 1;
}
static inline int mw_tk_truncate_enabled(int multi,int flag,int wrapping,double width,double height){
    return multi&&flag&&wrapping&&width>0&&height>0;
}
static inline int mw_tk_line_fits(double bottom,double height){return height<=0||bottom<=height+1e-6;}

/* Ordered, nonoverlapping, noncontiguous selections. Preserve a lone caret;
 * redundant zero-length entries do not introduce multicursor semantics. */
static inline size_t mw_tk_selection_normalize(MWTKRange *r,size_t count,size_t length,size_t fallback){
    size_t n=0,caret=fallback<length?fallback:length;
    if(count)caret=mw_tk_clip(r[0],length).location;
    for(size_t i=0;i<count;i++){
        MWTKRange a=mw_tk_clip(r[i],length);if(!a.length)continue;
        size_t j=n++;while(j&&r[j-1].location>a.location){r[j]=r[j-1];j--;}r[j]=a;
    }
    size_t out=0;
    for(size_t i=0;i<n;i++){
        MWTKRange a=r[i];
        if(out&&a.location<=r[out-1].location+r[out-1].length){
            size_t end=a.location+a.length,old=r[out-1].location+r[out-1].length;
            if(end>old)r[out-1].length=end-r[out-1].location;
        }else r[out++]=a;
    }
    if(!out){r[0]=(MWTKRange){caret,0};out=1;}return out;
}
/* Tracked dimensions leave the view's requested inset on both sides.
 * A tiny positive minimum prevents a small tracked dimension being
 * mistaken for an explicitly unbounded size (zero or less). */
static inline double mw_tk_tracked_extent(double view,double inset,double fixed,int tracks){
    return tracks?fmax(0.001,view-2*fmax(0,inset)):fixed;
}
static inline int mw_tk_allocate_line(size_t index,size_t maximum,double bottom,double height){
    return (!maximum||index<maximum)&&mw_tk_line_fits(bottom,height);
}

/* Smallest contiguous interval enclosing every allocated scalar whose
 * positioned typographic/ink bounds intersect the viewport. */
typedef struct {size_t lo,hi;int valid;} MWTKRangeHull;
static inline int mw_tk_viewport_intersects(MWTKBounds b,MWTKRect v){
    return b.valid&&isfinite(v.x)&&isfinite(v.y)&&isfinite(v.w)&&isfinite(v.h)&&v.w>0&&v.h>0&&
        b.minx<v.x+v.w&&v.x<b.maxx&&b.miny<v.y+v.h&&v.y<b.maxy;
}
static inline void mw_tk_viewport_add(MWTKRangeHull *h,MWTKBounds b,MWTKRect v,MWTKRange r){
    if(!r.length||!mw_tk_viewport_intersects(b,v))return;
    size_t end=r.location+r.length;
    if(!h->valid){*h=(MWTKRangeHull){r.location,end,1};return;}
    if(r.location<h->lo)h->lo=r.location;
    if(end>h->hi)h->hi=end;
}

enum {MWTKStyleForeground=1,MWTKStyleBackground=2,MWTKStyleUnderline=4};
typedef struct {MWTKRange range;unsigned styles;} MWTKSelectionPaint;
static inline MWTKSelectionPaint mw_tk_selection_paint(MWTKRange r,size_t displayed,unsigned styles,int masked){
    MWTKSelectionPaint p={mw_tk_clip(r,displayed),styles&(masked?MWTKStyleBackground:7u)};
    if(!p.range.length)p.styles=0;
    return p;
}
