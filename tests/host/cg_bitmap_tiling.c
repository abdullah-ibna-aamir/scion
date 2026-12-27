/* Periodic interpolation through the exact production scalar sampler. */
#include "../../src/appkit/cgbitmap_sampling.h"
#include <stdio.h>
#define CHECK(c) do { if (!(c)) { fprintf(stderr,"cg-bitmap-tiling:%d: %s\n",__LINE__,#c); return 1; } } while(0)
static void wrapped(const void *source,int x,int y,float out[4]) {
    const float (*samples)[4]=(const float (*)[4])source;
    x=mw_bitmap_wrap_index(x,2); y=mw_bitmap_wrap_index(y,2);
    for(int k=0;k<4;k++)out[k]=samples[y*2+x][k];
}
static bool near4(const float *a,const float *b) {
    for(int k=0;k<4;k++)if(!isfinite(a[k]) || fabsf(a[k]-b[k])>1e-6)return false;
    return true;
}
int main(void) {
    const float swatch[4][4]={{1,0,0,1},{0,1,0,1},{0,0,1,1},{0,0,0,0}};
    float p[4],r[4];
    CHECK(mw_bitmap_wrap_index(-3,2)==1 && mw_bitmap_wrap_index(6,2)==0);
    CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,-0.5,-0.5,true,p) && near4(p,swatch[3]));
    CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,4.5,-2.5,true,p) && near4(p,swatch[2]));
    CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,1e9+.5,-1e9+.5,true,p) && near4(p,swatch[0]));
    CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,0,0.5,false,p));
    CHECK(near4(p,(float[]){0.5,0.5,0,1}));
    CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,2,0.5,false,r) && near4(p,r));
    CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,0,0,false,p) && near4(p,(float[]){.25,.25,.25,.75}));
    for(int x=-3;x<=3;x++)for(int y=-3;y<=3;y++) {
        CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,.25+x*2,-.25+y*2,false,p));
        CHECK(mw_bitmap_sample_tiled(swatch,wrapped,2,2,.25,-.25,false,r) && near4(p,r));
    }
    CHECK(!mw_bitmap_sample_tiled(swatch,wrapped,0,2,0,0,true,p));
    CHECK(!mw_bitmap_sample_tiled(swatch,wrapped,2,2,INFINITY,0,true,p));
    puts("PASS cg-bitmap-tiling: repeated phase, negative coordinates, premultiplied seam blending");
    return 0;
}
