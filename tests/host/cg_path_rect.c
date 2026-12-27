/* Independent corner-order oracle checks the exact production helper. */
#include "../../src/appkit/cgpath_rect.h"
#include <stdio.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"cg-path-rect:%d: %s\n",__LINE__,#c);return 1;}}while(0)
static MWPathRectPoint vertex(const void *p,size_t i) {return ((const MWPathRectPoint *)p)[i];}
static bool equal_rect(MWPathRect a,MWPathRect b){
    return a.x==b.x&&a.y==b.y&&a.w==b.w&&a.h==b.h;
}
int main(void) {
    const MWPathRectPoint corner[]={{-3,5},{7,5},{7,11},{-3,11}};
    unsigned accepted=0,rejected=0;
    const MWPathRect expected={-3,5,10,6},sentinel={4,5,8,9};
    for(int a=0;a<4;a++)for(int b=0;b<4;b++)for(int c=0;c<4;c++)for(int d=0;d<4;d++){
        if(a==b||a==c||a==d||b==c||b==d||c==d)continue;
        MWPathRectPoint p[]={corner[a],corner[b],corner[c],corner[d]};
        int direction=(b-a+4)%4;
        bool yes=(direction==1||direction==3)&&(c-b+4)%4==direction&&(d-c+4)%4==direction;
        MWPathRect actual=sentinel;
        CHECK(mw_path_rect(p,4,true,vertex,&actual)==yes);
        CHECK(equal_rect(actual,yes?expected:sentinel));
        if(yes)++accepted;else ++rejected;
    }
    CHECK(accepted==8&&rejected==16);
    const MWPathRectPoint sub[]={{2,5},{7,5},{7,7},{7,11},{-3,11},{-3,5},{2,5},{2,5}};
    MWPathRect actual=sentinel;
    CHECK(mw_path_rect(sub,8,true,vertex,&actual)&&equal_rect(actual,expected));
    CHECK(mw_path_rect(sub,8,false,vertex,NULL)); /* explicit geometric closure */
    CHECK(!mw_path_rect(sub,5,false,vertex,NULL));
    const MWPathRectPoint backtrack[]={{-3,5},{7,5},{2,5},{7,5},{7,11},{-3,11}};
    CHECK(!mw_path_rect(backtrack,6,true,vertex,NULL));
    const MWPathRectPoint twice[]={{-3,5},{7,5},{7,11},{-3,11},{-3,5},{7,5},{7,11},{-3,11}};
    CHECK(!mw_path_rect(twice,8,true,vertex,NULL));
    const MWPathRectPoint interior[]={{-3,5},{7,5},{7,11},{2,11},{2,8},{-3,8}};
    CHECK(!mw_path_rect(interior,6,true,vertex,NULL));
    const MWPathRectPoint bad[]={{-3,5},{7,5},{7,NAN},{-3,11}};
    CHECK(!mw_path_rect(bad,4,true,vertex,NULL));
    CHECK(!mw_path_rect(corner,4,false,vertex,NULL));
    puts("PASS cg-path-rect host: 24 corner permutations, subdivisions, closure and rejection");
    return 0;
}
