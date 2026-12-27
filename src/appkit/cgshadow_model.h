/* Ordinary bounded software shadow geometry, zero-extended smoothing
 * and subpixel translation. No platform-specific graphics machinery. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <limits.h>
#include <math.h>
typedef struct { int x,y,w,h; } MWShadowBounds;
static inline unsigned mw_shadow_radius(double blur){
    if(!isfinite(blur)||blur<=0)return 0;
    return (unsigned)fmin(128,ceil(blur*.5));
}
/* Source alpha needs only the intersection of the padded shape and
 * inverse-translated padded destination clip. Content outside the bitmap
 * can cast inward, but no unbounded surface allocation is attempted. */
static inline bool mw_shadow_bounds(double x0,double y0,double x1,double y1,
        int cx0,int cy0,int cx1,int cy1,double dx,double dy,unsigned radius,MWShadowBounds *b){
    if(!isfinite(x0)||!isfinite(y0)||!isfinite(x1)||!isfinite(y1)||
       !isfinite(dx)||!isfinite(dy)||x1<=x0||y1<=y0||cx1<=cx0||cy1<=cy0)return false;
    double pad=3.*radius+2;
    double l=fmax(floor(x0)-pad,floor(cx0-dx)-pad);
    double r=fmin(ceil(x1)+pad,ceil(cx1-dx)+pad);
    double t=fmax(floor(y0)-pad,floor(cy0-dy)-pad);
    double bot=fmin(ceil(y1)+pad,ceil(cy1-dy)+pad);
    if(!isfinite(l)||!isfinite(r)||!isfinite(t)||!isfinite(bot)||
       r<=l||bot<=t||l<-(1<<20)||t<-(1<<20)||r>(1<<20)||bot>(1<<20))return false;
    *b=(MWShadowBounds){(int)l,(int)t,(int)(r-l),(int)(bot-t)};
    return b->w>0&&b->h>0&&(size_t)b->w<=16777216u/(size_t)b->h;
}
static inline float mw_shadow_texel(const float *p,int w,int h,int x,int y){
    return x<0||y<0||x>=w||y>=h?0:p[(size_t)y*w+x];
}
/* Normalized box pass with a constant kernel denominator (zero padding).
 * Three horizontal+vertical passes approximate a smooth Gaussian. */
static inline void mw_shadow_box(const float *in,float *out,int w,int h,unsigned radius,bool vertical){
    int length=vertical?h:w,lines=vertical?w:h,r=(int)radius;
    double den=2.*r+1;
    for(int l=0;l<lines;l++){
        double sum=0;
        for(int t=0;t<length&&t<=r;t++)sum+=vertical?in[(size_t)t*w+l]:in[(size_t)l*w+t];
        for(int t=0;t<length;t++){
            size_t i=vertical?(size_t)t*w+l:(size_t)l*w+t;
            out[i]=(float)fmax(0,fmin(1,sum/den));
            if(t>=r)sum-=vertical?in[(size_t)(t-r)*w+l]:in[(size_t)l*w+t-r];
            if(t+r+1<length)sum+=vertical?in[(size_t)(t+r+1)*w+l]:in[(size_t)l*w+t+r+1];
        }
    }
}
/* Coordinates refer to sample centres, starting at index 0. */
static inline float mw_shadow_sample(const float *p,MWShadowBounds b,double x,double y){
    x-=b.x;y-=b.y;
    if(!isfinite(x)||!isfinite(y)||x<=-1||y<=-1||x>=b.w||y>=b.h)return 0;
    int i=(int)floor(x),j=(int)floor(y);double fx=x-i,fy=y-j;
    return (float)((mw_shadow_texel(p,b.w,b.h,i,j)*(1-fx)+mw_shadow_texel(p,b.w,b.h,i+1,j)*fx)*(1-fy)+
            (mw_shadow_texel(p,b.w,b.h,i,j+1)*(1-fx)+mw_shadow_texel(p,b.w,b.h,i+1,j+1)*fx)*fy);
}
/* Ordinary reusable bitmap-layer backing dimensions. Fractional logical
 * dimensions use a ceiling backing size, preserving logical size. */
static inline bool mw_layer_dimensions(double width,double height,size_t components,size_t *w,size_t *h){
    if(!isfinite(width)||!isfinite(height)||width<=0||height<=0||width>INT_MAX||height>INT_MAX||
        (components!=1&&components!=3))return false;
    *w=(size_t)ceil(width);*h=(size_t)ceil(height);
    return *w<=SIZE_MAX/(components+1)&&*h<=SIZE_MAX/(*w*(components+1))&&*w<=67108864u/(*h);
}
