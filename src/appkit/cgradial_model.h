/* Ordinary two-circle radial shading in user space. */
#pragma once
#include <stdbool.h>
#include <math.h>
#include <float.h>
static inline bool mw_radial_admit(double t,double r0,double dr,unsigned opts){
    return isfinite(t)&&r0+t*dr>=0 && (t>=0||(opts&1)) && (t<=1||(opts&2));
}
/* Solve |P-C0-t(C1-C0)|^2=(r0+t*dr)^2. Where circles overlap,
 * the later admissible circle paints last. Negative radii never paint. */
static inline bool mw_radial_t(double x,double y,double dx,double dy,double r0,double r1,
                               unsigned opts,double *t){
    double dr=r1-r0;
    if(!isfinite(x)||!isfinite(y)||!isfinite(dx)||!isfinite(dy)||!isfinite(dr)||r0<0||r1<0)return false;
    if(dx==0&&dy==0){
        if(dr==0)return false;
        *t=(hypot(x,y)-r0)/dr;
        return mw_radial_admit(*t,r0,dr,opts);
    }
    /* Normalize the inputs before products to avoid overflowing coefficients. */
    double k=fmax(fmax(fabs(x),fabs(y)),fmax(fmax(fabs(dx),fabs(dy)),fmax(r0,r1)));
    x/=k;y/=k;dx/=k;dy/=k;r0/=k;dr/=k;
    double a=dx*dx+dy*dy-dr*dr,b=-2*(x*dx+y*dy+r0*dr),c=x*x+y*y-r0*r0;
    if(a==0){
        if(b==0)return false;
        *t=-c/b;return mw_radial_admit(*t,r0,dr,opts);
    }
    double disc=b*b-4*a*c;
    if(disc < -16*DBL_EPSILON*(b*b+fabs(4*a*c)))return false;
    double q=-.5*(b+copysign(sqrt(fmax(0,disc)),b));
    double l=q/a,h=q?c/q:l;
    if(l>h){double tmp=l;l=h;h=tmp;}
    if(mw_radial_admit(h,r0,dr,opts)){*t=h;return true;}
    if(mw_radial_admit(l,r0,dr,opts)){*t=l;return true;}
    return false;
}
