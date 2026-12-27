/* Ordinary normalized gradient stops and axial clipping. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <math.h>
typedef struct {double t;double rgba[4];} MWGradientStop;
typedef struct {double x,y;} MWGradientPoint;
typedef struct {double a,b,c;} MWGradientProjection;
static inline double mw_gradient_clamp(double x){return x>0?fmin(x,1):0;}
static inline bool mw_gradient_stops(MWGradientStop*out,const double*v,const double*locations,size_t count,size_t components){
    if(!out||!v||count<2||(components!=1&&components!=3))return false;
    double prev=0;
    for(size_t i=0;i<count;i++){
        double t=locations?locations[i]:(double)i/(count-1);
        if(!isfinite(t)||t<0||t>1||(i&&t<prev))return false;
        const double *p=v+i*(components+1);
        for(size_t j=0;j<=components;j++)if(!isfinite(p[j]))return false;
        out[i].t=t;prev=t;
        for(int k=0;k<3;k++)out[i].rgba[k]=mw_gradient_clamp(p[components==1?0:k]);
        out[i].rgba[3]=mw_gradient_clamp(p[components]);
    }
    return true;
}
/* Interpolate ordinary represented components, then premultiply.
 * Duplicate locations define a discontinuity; nearest endpoints extend
 * to 0 or 1 when not explicitly supplied. */
static inline void mw_gradient_components(const MWGradientStop*s,size_t n,double t,double out[4]){
    t=mw_gradient_clamp(t);
    size_t lo=0,hi=n;
    while(lo<hi){size_t mid=lo+(hi-lo)/2;if(s[mid].t<=t)lo=mid+1;else hi=mid;}
    size_t a=lo?lo-1:0,b=lo<n?lo:n-1;
    double u=a==b||t<s[a].t?0:(t-s[a].t)/(s[b].t-s[a].t);
    u=mw_gradient_clamp(u);
    for(int k=0;k<4;k++)out[k]=s[a].rgba[k]+u*(s[b].rgba[k]-s[a].rgba[k]);
}
static inline void mw_gradient_sample(const MWGradientStop*s,size_t n,double t,float out[4]){
    double c[4]; mw_gradient_components(s,n,t,c);
    for(int k=0;k<3;k++)out[k]=(float)(c[k]*c[3]);
    out[3]=(float)c[3];
}
/* Apply inverse pixel-to-user map before projecting onto the gradient. */
static inline bool mw_gradient_project(double sx,double sy,double ex,double ey,
                double a,double b,double c,double d,double tx,double ty,MWGradientProjection*out){
    double dx=ex-sx,dy=ey-sy,len=hypot(dx,dy);
    if(!isfinite(len)||len<=0)return false;
    dx/=len;dy/=len;
    *out=(MWGradientProjection){(a*dx+b*dy)/len,(c*dx+d*dy)/len,((tx-sx)*dx+(ty-sy)*dy)/len};
    return isfinite(out->a)&&isfinite(out->b)&&isfinite(out->c);
}
static inline double mw_gradient_t(MWGradientProjection p,MWGradientPoint q){return p.a*q.x+p.b*q.y+p.c;}
/* Convex polygon halfspace; each of two cuts of a rectangle adds at most
 * one vertex (on-boundary vertices may be repeated within the bound). */
static inline size_t mw_gradient_halfspace(const MWGradientPoint*in,size_t n,MWGradientPoint*out,
                                          MWGradientProjection p,double t,bool keepAbove){
    if(!n)return 0;
    size_t m=0;
    for(size_t i=0;i<n;i++){
        MWGradientPoint a=in[(i+n-1)%n],b=in[i];
        double da=mw_gradient_t(p,a)-t,db=mw_gradient_t(p,b)-t;
        if(!isfinite(da)||!isfinite(db))return 0;
        bool ia=keepAbove?da>=0:da<=0,ib=keepAbove?db>=0:db<=0;
        if(ia!=ib&&da!=0&&db!=0){
            double u=da/(da-db);
            out[m++]=(MWGradientPoint){a.x+(b.x-a.x)*u,a.y+(b.y-a.y)*u};
        }
        if(ib)out[m++]=b;
    }
    return m;
}
