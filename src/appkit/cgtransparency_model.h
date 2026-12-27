/* Ordinary isolated software compositing. */
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
static inline bool mw_group_surface_size(size_t w,size_t h,size_t *stride,size_t *bytes) {
    if (!w || !h || w>SIZE_MAX/4 || h>SIZE_MAX/(w*4)) return false;
    *stride=w*4; *bytes=*stride*h; return true;
}
static inline void mw_group_inner_clip(uint8_t *m,size_t n) {
    for(size_t i=0;i<n;i++) if(m[i])m[i]=255;
}
static inline void mw_group_source_over(const float s[4],float d[4],float alpha,float coverage) {
    float a=alpha*coverage,ia=1-s[3]*a;
    for(int k=0;k<4;k++)d[k]=s[k]*a+d[k]*ia;
}
