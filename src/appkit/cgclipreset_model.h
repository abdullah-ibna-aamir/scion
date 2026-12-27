/* Ordinary clipping reset in a detached bitmap, or within the inherited
 * drawable coverage of the active isolated group. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef struct { int x0,y0,x1,y1; } MWClipResetBox;
static inline MWClipResetBox mw_clip_reset_box(int w,int h,bool inGroup,bool drawable,MWClipResetBox inherited){
    MWClipResetBox r=inGroup?inherited:(MWClipResetBox){0,0,w,h};
    if(r.x0<0)r.x0=0;
    if(r.y0<0)r.y0=0;
    if(r.x0>w)r.x0=w;
    if(r.y0>h)r.y0=h;
    if(r.x1>w)r.x1=w;
    if(r.y1>h)r.y1=h;
    if(r.x1<r.x0||!drawable)r.x1=r.x0;
    if(r.y1<r.y0||!drawable)r.y1=r.y0;
    return r;
}
static inline void mw_clip_reset_binary(const uint8_t *outer,uint8_t *inner,size_t n){
    for(size_t i=0;i<n;i++)inner[i]=outer[i]?255:0;
}
