/* Exercise the exact production sampler on a deterministic 2x2 synthetic
 * premultiplied RGBA swatch. No CoreGraphics runtime is used here. */
#include "../../src/appkit/cgbitmap_sampling.h"
#include <stdio.h>

static void texel(const void *source, int x, int y, float out[4]) {
    const float (*samples)[4] = (const float (*)[4])source;
    if (x < 0) x = 0;
    if (x > 1) x = 1;
    if (y < 0) y = 0;
    if (y > 1) y = 1;
    for (int k=0;k<4;k++) out[k]=samples[y*2+x][k];
}
#define CHECK(c) do { if (!(c)) { fprintf(stderr,"cg-bitmap-sampling:%d: %s\n",__LINE__,#c); return 1; } } while(0)
static bool check(const float got[4], const float expected[4]) {
    for(int k=0;k<4;k++) if(fabsf(got[k]-expected[k])>1e-6f || !isfinite(got[k])) return false;
    return true;
}
int main(void) {
    const float input[4][4] = {{1,0,0,1},{0,0.5,0,0.5},{0,0,0.75,0.75},{0,0,0,0}};
    float p[4];
    CHECK(mw_bitmap_nearest(false,false) && mw_bitmap_nearest(false,true));
    CHECK(!mw_bitmap_nearest(true,false) && mw_bitmap_nearest(true,true));
    mw_bitmap_sample(input,texel,0.875,0.5,mw_bitmap_nearest(false,false),p);
    CHECK(check(p,input[0]));
    mw_bitmap_sample(input,texel,0.875,0.5,mw_bitmap_nearest(true,false),p);
    CHECK(check(p,(float[]){0.625,0.1875,0,0.8125}));
    mw_bitmap_sample(input,texel,1,1,false,p);
    CHECK(check(p,(float[]){0.25,0.125,0.1875,0.5625}));
    mw_bitmap_sample(input,texel,0.25,0.75,false,p); /* clamped left; y blends */
    CHECK(check(p,(float[]){0.75,0,0.1875,0.9375}));
    mw_bitmap_sample(input,texel,1.875,1.875,false,p); /* bottom-right */
    CHECK(check(p,input[3]));
    mw_bitmap_sample(input,texel,1.875,0.125,true,p); /* nearest top-right */
    CHECK(check(p,input[1]));
    puts("PASS cg-bitmap-sampling: nearest, bilinear, four channels, edge clamps");
    return 0;
}
