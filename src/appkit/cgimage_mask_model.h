/* Ordinary 8-bit software image-mask arithmetic, independent of any
 * rendering context or platform. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <math.h>
static inline bool mw_image_layout_valid(size_t w,size_t h,size_t bpp,size_t stride,size_t offset,size_t length){
    if(!w||!h||!bpp||w>SIZE_MAX/bpp||offset>length)return false;
    size_t row=w*bpp,available=length-offset;
    return stride>=row&&row<=available&&(h-1)<=(available-row)/stride;
}
static inline uint8_t mw_image_stencil8(uint8_t value,double d0,double d1){
    double s=d0+(d1-d0)*(value/255.);
    if(s<=0)return 255;
    if(s>=1)return 0;
    return (uint8_t)floor((1-s)*255+.5);
}
static inline void mw_image_apply_alpha(float rgba[4],float coverage){
    if(coverage<0)coverage=0;
    if(coverage>1)coverage=1;
    for(int k=0;k<4;k++)rgba[k]*=coverage;
}
/* Chroma-key bounds are literal 8-bit component sample values, not
 * normalized percentages. Every channel must match inclusive endpoints. */
static inline bool mw_image_key_bounds(const double *ranges,size_t components){
    if(!ranges||(components!=1&&components!=3))return false;
    for(size_t i=0;i<components;i++){
        double a=ranges[2*i],b=ranges[2*i+1];
        if(!isfinite(a)||!isfinite(b)||a<0||b>255||a>b)return false;
    }
    return true;
}
static inline bool mw_image_key_matches(const uint8_t *p,const int *offsets,
        const double *ranges,size_t components){
    for(size_t i=0;i<components;i++){
        uint8_t v=p[offsets[i]];
        if(v<ranges[2*i]||v>ranges[2*i+1])return false;
    }
    return true;
}
