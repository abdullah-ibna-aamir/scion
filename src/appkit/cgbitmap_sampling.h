/* Software bitmap sampling. Coordinates start at the image's top-left
 * boundary, so the centre of its first texel is (0.5,0.5). The callback
 * loads clamped premultiplied RGBA samples in [0,1]. */
#ifndef SCION_CGBITMAP_SAMPLING_H
#define SCION_CGBITMAP_SAMPLING_H
#include <math.h>
#include <stdbool.h>

typedef void (*MWBitmapTexel)(const void *, int, int, float[4]);

static inline bool mw_bitmap_nearest(bool shouldInterpolate, bool qualityNone) {
    return !shouldInterpolate || qualityNone;
}
static inline void mw_bitmap_sample(const void *image, MWBitmapTexel texel,
                                    double u, double v, bool nearest, float out[4]) {
    if (nearest) {
        texel(image, (int)floor(u), (int)floor(v), out);
        return;
    }
    double fx = u - 0.5, fy = v - 0.5;
    int x = (int)floor(fx), y = (int)floor(fy);
    float ax = (float)(fx - x), ay = (float)(fy - y), t[4][4];
    texel(image, x, y, t[0]);
    texel(image, x + 1, y, t[1]);
    texel(image, x, y + 1, t[2]);
    texel(image, x + 1, y + 1, t[3]);
    for (int k = 0; k < 4; ++k)
        out[k] = (t[0][k] * (1-ax) + t[1][k] * ax) * (1-ay)
               + (t[2][k] * (1-ax) + t[3][k] * ax) * ay;
}
/* Reduce the continuous phase before converting to integer indices.
 * The tiled texel callback also wraps the neighbours across tile edges. */
static inline int mw_bitmap_wrap_index(int index, int period) {
    int x = index % period;
    return x < 0 ? x + period : x;
}
static inline double mw_bitmap_tile_phase(double coordinate, int period) {
    double x = fmod(coordinate, (double)period);
    if (x < 0) x += period;
    /* Rounding a tiny negative residual can produce exactly period. */
    return x >= period ? 0 : x;
}
static inline bool mw_bitmap_sample_tiled(const void *image, MWBitmapTexel wrapTexel,
                                         int width, int height, double u, double v,
                                         bool nearest, float out[4]) {
    if (width <= 0 || height <= 0 || !isfinite(u) || !isfinite(v)) return false;
    mw_bitmap_sample(image, wrapTexel, mw_bitmap_tile_phase(u,width),
                     mw_bitmap_tile_phase(v,height), nearest, out);
    return true;
}
#endif
