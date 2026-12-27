/* Ordinary fractional alpha intersection for detached bitmap clipping. */
#pragma once
#include <stdint.h>
#include <math.h>
static inline uint8_t mw_mask_inverse8(uint8_t source){return (uint8_t)(255-source);}
static inline double mw_clip_fraction(double a){return a>0?fmin(a,1):0;}
static inline uint8_t mw_clip_mask_intersection(uint8_t previous,double coverage,double sample){
    /* Keep subpixel shape coverage and sampled coverage fractional until
     * the final clipping mask quantization. No paint color or global alpha. */
    double value=previous*mw_clip_fraction(coverage)*mw_clip_fraction(sample);
    /* Stabilize an exact half against one last binary rounding bit. */
    return (uint8_t)floor(value+.5+1e-12);
}
