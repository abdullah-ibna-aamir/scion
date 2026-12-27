/* Programmatic split-pane layout, in top/leading-relative coordinates. */
#ifndef MW_SPLIT_LAYOUT_MODEL_H
#define MW_SPLIT_LAYOUT_MODEL_H
#include <stddef.h>
#include <stdint.h>
#include <math.h>
typedef struct { double start,length; } MWSplitPane;
static inline double mw_split_nonnegative(double x){return isfinite(x)&&x>0?x:0;}
static inline double mw_split_gap(double extent,double requested,size_t n) {
    if(n<2)return 0;
    return fmin(mw_split_nonnegative(requested),mw_split_nonnegative(extent)/(double)(n-1));
}
static inline void mw_split_layout(double extent,double requested,const double *weight,size_t n,MWSplitPane *out) {
    if(!n)return;
    extent=mw_split_nonnegative(extent);
    double gap=mw_split_gap(extent,requested,n),space=fmax(0,extent-gap*(double)(n-1));
    double maximum=0;
    for(size_t i=0;i<n;i++)maximum=fmax(maximum,mw_split_nonnegative(weight[i]));
    double total=0;
    if(maximum>0)for(size_t i=0;i<n;i++)total+=mw_split_nonnegative(weight[i])/maximum;
    double cursor=0,used=0,sum=0;
    for(size_t i=0;i<n;i++) {
        sum+=maximum>0?mw_split_nonnegative(weight[i])/maximum:1;
        double end=i+1==n?space:space*(sum/(total>0?total:(double)n));
        end=fmin(space,fmax(used,end));
        out[i]=(MWSplitPane){cursor,end-used};
        used=end;cursor=used+gap*(double)(i+1);
    }
}
/* Divider leading edge is bounded by the adjacent outer edges; no other pane moves. */
static inline void mw_split_divide(MWSplitPane left,MWSplitPane right,double gap,double position,MWSplitPane *a,MWSplitPane *b) {
    gap=mw_split_nonnegative(gap);
    double low=left.start,high=fmax(low,right.start+right.length-gap);
    if(!isfinite(position))position=left.start+left.length;
    position=fmin(high,fmax(low,position));
    *a=(MWSplitPane){low,position-low};
    *b=(MWSplitPane){position+gap,high-position};
}
#endif
