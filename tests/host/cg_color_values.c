/* Linux executes the actual pure helpers independently of foreign guests. */
#include "../../src/appkit/cgcolorvalues.h"
#include <float.h>
#include <stdio.h>
#define CHECK(x) do { if(!(x)){fprintf(stderr,"cg-color-values-host:%d: %s\n",__LINE__,#x);return 1;} }while(0)
int main(void) {
    const double vals[]={-1.25,0,.125,.25,.5,.75,1,1.75};
    unsigned cases=0;
    for(size_t i=0;i<8;i++)for(size_t a=0;a<8;a++) {
        double gray[2]={vals[i],vals[a]};float out[4];
        CHECK(mw_cg_components_to_rgba(out,gray,1));
        for(int j=0;j<3;j++)CHECK(out[j]==(float)gray[0]);
        CHECK(out[3]==(float)gray[1]);cases++;
        for(size_t j=0;j<8;j++)for(size_t k=0;k<8;k++) {
            double rgb[4]={vals[i],vals[j],vals[k],vals[a]};
            CHECK(mw_cg_components_to_rgba(out,rgb,3));
            for(size_t l=0;l<4;l++)CHECK(out[l]==(float)rgb[l]);
            cases++;
        }
    }
    float untouched[4]={1,2,3,4};const double v[]={0,1};
    CHECK(!mw_cg_components_to_rgba(untouched,v,2));
    CHECK(!mw_cg_components_to_rgba(untouched,NULL,1));
    CHECK(untouched[0]==1&&untouched[1]==2&&untouched[2]==3&&untouched[3]==4);
    const double alpha[]={-DBL_MAX,-5,0,.125,.5,.875,1,4,DBL_MAX};
    const double expected[]={0,0,0,.125,.5,.875,1,1,1};
    for(size_t i=0;i<9;i++)CHECK(mw_cg_copy_alpha(alpha[i])==expected[i]);
    printf("PASS cg-color-values host: %u gray/RGB arrays and 9 bounded alpha cases\n",cases);
    return 0;
}
