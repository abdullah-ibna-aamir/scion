/* Exact production accumulator, independent analytic fixtures. */
#include "../../src/appkit/cgcontrolbounds.h"
#include <stdio.h>
#include <stddef.h>
#include <stdbool.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"cg-control-bounds:%d: %s\n",__LINE__,#c);return 1;}}while(0)
static bool near(double a,double b){return fabs(a-b)<1e-10;}
static bool box(MWControlBounds b,double x0,double y0,double x1,double y1){
    return near(b.x0,x0)&&near(b.y0,y0)&&near(b.x1,x1)&&near(b.y1,y1);
}
static MWControlBounds bounds(const double (*p)[2],size_t n,const MWControlAffine *t) {
    MWControlBounds b=mw_control_bounds_start();
    for(size_t i=0;i<n;i++)mw_control_bounds_add(&b,p[i][0],p[i][1],t);
    return b;
}
int main(void) {
    const double device[][2]={{9,-2},{21,-6},{-5,16},{24,8},{19,38},{22,-3},{8,5}};
    const MWControlAffine inv={.4,-.2,.2,.4,-3.2,3.6};
    CHECK(box(bounds(device,7,NULL),-5,-6,24,38));
    CHECK(box(bounds(device,7,&inv),-2,-3,12,15));
    const double triangle[][2]={{0,0},{2,0},{2,2}};
    const double corners[][2]={{0,0},{2,0},{2,2},{0,2}};
    const MWControlAffine shear={1,0,-1,1,0,0};
    CHECK(box(bounds(triangle,3,&shear),0,0,2,2));
    /* An inverse transform of the device bounding rectangle overestimates
       the actual triangular hull; this is the old erroneous behavior. */
    CHECK(box(bounds(corners,4,&shear),-2,0,2,2));
    const double point[][2]={{1,3}};
    const MWControlAffine translate={1,0,0,1,-2,-1};
    CHECK(box(bounds(point,1,&translate),-1,2,-1,2));
    puts("PASS cg-control-bounds host: transformed points vs transformed rectangle, inverse shear and translation");
    return 0;
}
