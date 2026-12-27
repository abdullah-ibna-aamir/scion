/* Ordinary represented gray/RGB color components and alpha-copy semantics.
 * Renderer input is straight RGBA; no ICC/gamut conversion is implied. */
#pragma once
#include <stdbool.h>
#include <stddef.h>

static inline bool mw_cg_components_to_rgba(float out[4],const double *v,size_t n) {
    if (!v) return false;
    if (n==1) {
        out[0]=out[1]=out[2]=(float)v[0];out[3]=(float)v[1];
    } else if (n==3) {
        for (size_t i=0;i<4;i++) out[i]=(float)v[i];
    } else return false;
    return true;
}

static inline double mw_cg_copy_alpha(double a) { return a<0?0:a>1?1:a; }
