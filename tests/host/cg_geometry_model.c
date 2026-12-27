/* Host executes exact production scalar helpers, not the foreign framework. */
#include "../../src/appkit/cggeometrymodel.h"
#include <stdio.h>
#define CHECK(x) do { if(!(x)){fprintf(stderr,"cg-geometry-model-host:%d: %s\n",__LINE__,#x);return 1;} }while(0)
static int rect_wind(double x,double y,double l,double b,double r,double t,int reverse) {
    double q[4][2]={{l,b},{r,b},{r,t},{l,t}};int sum=0;
    for(int i=0;i<4;i++) {
        int j=(i+1)%4;
        int s=reverse?j:i,e=reverse?i:j;
        sum+=mw_cg_winding_edge(q[s][0],q[s][1],q[e][0],q[e][1],x,y);
    }
    return sum;
}
int main(void) {
    unsigned n=0;
    for(int sx=-1;sx<=1;sx+=2)for(int sy=-1;sy<=1;sy+=2) {
        CHECK(mw_cg_rect_is_unbounded(-sx*DBL_MAX/2,-sy*DBL_MAX/2,sx*DBL_MAX,sy*DBL_MAX));
        CHECK(!mw_cg_rect_is_unbounded(0,-sy*DBL_MAX/2,sx*DBL_MAX,sy*DBL_MAX));n+=2;
    }
    CHECK(!mw_cg_rect_is_unbounded(INFINITY,INFINITY,0,0));
    CHECK(!mw_cg_rect_is_unbounded(0,0,DBL_MAX,DBL_MAX));n+=2;
    unsigned cases=0;
    for(int x=-5;x<25;x++)for(int y=-5;y<25;y++){
        /* Interior half-cell sample means no boundary interpretation needed. */
        double p=x+.5,q=y+.5;
        bool outer=p>0&&p<20&&q>0&&q<20;
        bool inner=p>5&&p<15&&q>5&&q<15;
        int a=rect_wind(p,q,0,0,20,20,0),b=rect_wind(p,q,5,5,15,15,0);
        int inverse=rect_wind(p,q,5,5,15,15,1);
        CHECK(a==(outer?1:0)&&b==(inner?1:0)&&inverse==(inner?-1:0));
        CHECK(((a+b)&1)==(outer!=inner));
        CHECK((a+inverse!=0)==(outer&&!inner));
        cases++;
    }
    CHECK(mw_cg_winding_edge(0,0,4,4,1,2)==1);
    CHECK(mw_cg_winding_edge(4,4,0,0,1,2)==-1);
    CHECK(mw_cg_winding_edge(0,0,4,4,3,2)==0);
    CHECK(mw_cg_winding_edge(0,0,4,4,1,4)==0);
    CHECK(mw_cg_winding_edge(0,0,4,0,1,0)==0);
    CHECK(mw_cg_winding_edge(0,0,4,4,NAN,0)==0);
    printf("PASS cg-geometry-model host: %u sentinel cases, %u nested winding samples, 6 edge cases\n",n,cases);
    return 0;
}
