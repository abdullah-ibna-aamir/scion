#pragma once
#include <stddef.h>
#include <stdint.h>
static inline int mw_font_be_i16(const uint8_t *p) {
    unsigned u=((unsigned)p[0]<<8)|p[1]; return u<32768?(int)u:(int)u-65536;
}
/* OS/2 v2+ adds sxHeight and sCapHeight, design units. */
static inline int mw_font_os2_height(const uint8_t *p,size_t n,int cap,int fallback) {
    if (!p || n<90 || (((unsigned)p[0]<<8)|p[1])<2) return fallback;
    int value=mw_font_be_i16(p+(cap?88:86));
    return value>0?value:fallback;
}
static inline int mw_font_post_line(const uint8_t *p,size_t n,unsigned units,double size,int thickness,double *out) {
    if (!p || n<12 || !units || !(size>0) || !out) return 0;
    *out=mw_font_be_i16(p+(thickness?10:8))*size/units;
    return 1;
}
