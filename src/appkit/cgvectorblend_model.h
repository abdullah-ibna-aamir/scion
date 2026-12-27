/* Nonseparable blend operators in ordinary SDR, W3C Compositing 1 §10.2. */
#pragma once
#include "cgseparableblend_model.h"
typedef struct {double c[3];} MWBlendRGB;
static inline double mw_blend_lum(MWBlendRGB x){return .30*x.c[0]+.59*x.c[1]+.11*x.c[2];}
static inline double mw_blend_min(MWBlendRGB x){return fmin(x.c[0],fmin(x.c[1],x.c[2]));}
static inline double mw_blend_max(MWBlendRGB x){return fmax(x.c[0],fmax(x.c[1],x.c[2]));}
static inline double mw_blend_sat(MWBlendRGB x){return mw_blend_max(x)-mw_blend_min(x);}
static inline MWBlendRGB mw_set_sat(MWBlendRGB x,double sat){
    double lo=mw_blend_min(x),span=mw_blend_sat(x);
    for(int i=0;i<3;i++)x.c[i]=span>0?(x.c[i]-lo)*sat/span:0;
    return x;
}
static inline MWBlendRGB mw_set_lum(MWBlendRGB x,double l){
    double delta=l-mw_blend_lum(x);
    for(int i=0;i<3;i++)x.c[i]+=delta;
    double lo=mw_blend_min(x),hi=mw_blend_max(x);
    if(lo<0&&l>lo)for(int i=0;i<3;i++)x.c[i]=l+(x.c[i]-l)*l/(l-lo);
    if(hi>1&&hi>l)for(int i=0;i<3;i++)x.c[i]=l+(x.c[i]-l)*(1-l)/(hi-l);
    return x;
}
static inline MWBlendRGB mw_vector_color(int mode,MWBlendRGB b,MWBlendRGB s){
    switch(mode){
    case 12:return mw_set_lum(mw_set_sat(s,mw_blend_sat(b)),mw_blend_lum(b));
    case 13:return mw_set_lum(mw_set_sat(b,mw_blend_sat(s)),mw_blend_lum(b));
    case 14:return mw_set_lum(s,mw_blend_lum(b));
    case 15:return mw_set_lum(b,mw_blend_lum(s));
    default:return s;
    }
}
static inline void mw_vector_source_over(int mode,const float s[4],float d[4],double alpha,double coverage){
    double raw=mw_blend_clamp(s[3]),as=raw*mw_blend_clamp(alpha)*mw_blend_clamp(coverage),ab=mw_blend_clamp(d[3]);
    if(as<=0)return;
    MWBlendRGB src,b;
    for(int i=0;i<3;i++){src.c[i]=mw_blend_clamp(s[i]/raw);b.c[i]=ab?mw_blend_clamp(d[i]/ab):0;}
    MWBlendRGB blend=mw_vector_color(mode,b,src);
    for(int i=0;i<3;i++)d[i]=(float)mw_blend_clamp(as*((1-ab)*src.c[i]+ab*blend.c[i])+(1-as)*d[i]);
    d[3]=(float)(as+(1-as)*ab);
}
