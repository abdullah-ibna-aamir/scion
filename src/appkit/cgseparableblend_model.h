/* Ordinary SDR separable blend modes with premultiplied source-over. */
#pragma once
#include <stdbool.h>
#include <math.h>
enum { MWBlendMultiply=1,MWBlendScreen,MWBlendOverlay,MWBlendDarken,MWBlendLighten,
       MWBlendColorDodge,MWBlendColorBurn,MWBlendSoftLight,MWBlendHardLight,MWBlendDifference,MWBlendExclusion };
static inline double mw_blend_clamp(double x){return x>0?fmin(x,1):0;}
static inline bool mw_blend_is_separable(int mode){return mode>=MWBlendMultiply&&mode<=MWBlendExclusion;}
static inline double mw_blend_channel(int mode,double b,double s){
    switch(mode){
    case MWBlendMultiply:return b*s;
    case MWBlendScreen:return b+s-b*s;
    case MWBlendOverlay:return b<=.5?2*b*s:1-2*(1-b)*(1-s);
    case MWBlendDarken:return fmin(b,s);
    case MWBlendLighten:return fmax(b,s);
    case MWBlendColorDodge:return b==0?0:s==1?1:fmin(1,b/(1-s));
    case MWBlendColorBurn:return b==1?1:s==0?0:1-fmin(1,(1-b)/s);
    case MWBlendSoftLight:{
        double d=b<=.25?((16*b-12)*b+4)*b:sqrt(b);
        return s<=.5?b-(1-2*s)*b*(1-b):b+(2*s-1)*(d-b);
    }
    case MWBlendHardLight:return s<=.5?2*b*s:1-2*(1-b)*(1-s);
    case MWBlendDifference:return fabs(b-s);
    case MWBlendExclusion:return b+s-2*b*s;
    default:return s;
    }
}
/* The blend function acts on unassociated colors. Effective source alpha
 * includes global alpha and fractional geometrical coverage. */
static inline void mw_blend_source_over(int mode,const float source[4],float dest[4],double alpha,double coverage){
    double raw=mw_blend_clamp(source[3]),as=raw*mw_blend_clamp(alpha)*mw_blend_clamp(coverage);
    double ab=mw_blend_clamp(dest[3]);
    if(as<=0)return;
    for(int k=0;k<3;k++){
        double s=raw?mw_blend_clamp(source[k]/raw):0,b=ab?mw_blend_clamp(dest[k]/ab):0;
        double out=as*(1-ab)*s+as*ab*mw_blend_channel(mode,b,s)+(1-as)*dest[k];
        dest[k]=(float)mw_blend_clamp(out);
    }
    dest[3]=(float)(as+ab*(1-as));
}
