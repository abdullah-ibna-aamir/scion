/* Numeric check of the exact scalar code shipped in cgdraw.m. No substitute
 * for the separate public-C-API fixture on an ABI-compatible target. */
#include "../../src/appkit/cgcurvebounds.h"
#include <stdint.h>
#include <stdio.h>
#define CHECK(e) do { if (!(e)) { fprintf(stderr,"cg-curve-bounds:%d: %s\n",__LINE__,#e); return 1; } } while (0)
static int closeRel(double a,double b, double magnitude) { return fabs(a-b) <= 2e-14 * magnitude; }
static uint32_t seed = 1299827;
static double coordinate(void) {
    seed = seed * UINT32_C(1664525) + UINT32_C(1013904223);
    return ((double)(seed >> 8) / 16777216.0 - 0.5) * 64;
}
int main(void) {
    double l=INFINITY, h=-INFINITY;
    mw_quad_bounds(-3,9,-3,&l,&h); CHECK(l == -3 && h == 3);
    l=INFINITY; h=-INFINITY;
    mw_cubic_bounds(0,2,-2,0,&l,&h); CHECK(closeRel(l,-1/sqrt(3.0),1) && closeRel(h,1/sqrt(3.0),1));
    l=INFINITY; h=-INFINITY;
    mw_cubic_bounds(0,12,12,0,&l,&h); CHECK(l == 0 && h == 9); /* linear derivative */
    l=INFINITY; h=-INFINITY;
    mw_cubic_bounds(-1,1,-1,1,&l,&h); CHECK(l == -1 && h == 1); /* repeated derivative root */
    l=INFINITY; h=-INFINITY; mw_cubic_bounds(7,7,7,7,&l,&h); CHECK(l == 7 && h == 7);
    l=INFINITY; h=-INFINITY;
    mw_cubic_bounds(0,2e-200,-2e-200,0,&l,&h);
    CHECK(closeRel(l,-1e-200/sqrt(3.),1e-200) && closeRel(h,1e-200/sqrt(3.),1e-200));
    l=INFINITY; h=-INFINITY;
    mw_cubic_bounds(0,1e308,-1e308,0,&l,&h);
    CHECK(closeRel(l,-0.5e308/sqrt(3.),1e308) && closeRel(h,0.5e308/sqrt(3.),1e308));
    /* Independent direct Bernstein evaluation on a dense mesh. The mesh can
     * miss the exact extremum; allow its O(1/n^2) discretization error. */
    for (int i=0;i<128;i++) {
        double a=coordinate(), b=coordinate(), c=coordinate(), d=coordinate();
        for (int degree=2; degree<=3;degree++) {
            l=INFINITY; h=-INFINITY;
            if (degree==3) mw_cubic_bounds(a,b,c,d,&l,&h); else mw_quad_bounds(a,b,c,&l,&h);
            long double meshLo=INFINITY, meshHi=-INFINITY;
            for (int k=0;k<=2048;k++) {
                long double t=(long double)k/2048, u=1-t;
                long double x=degree==3 ? u*u*u*a+3*u*u*t*b+3*u*t*t*c+t*t*t*d : u*u*a+2*u*t*b+t*t*c;
                meshLo=fminl(meshLo,x); meshHi=fmaxl(meshHi,x);
                CHECK(x >= l-1e-12 && x <= h+1e-12);
            }
            CHECK(meshLo-l < 0.00004 && h-meshHi < 0.00004);
        }
    }
    puts("PASS cg-curve-bounds: fixed analytic cases and independent deterministic mesh checks");
}
