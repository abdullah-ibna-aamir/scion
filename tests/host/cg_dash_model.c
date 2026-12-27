#include "../../src/appkit/cgdashmodel.h"
#include <assert.h>
#include <stdio.h>
static bool reference(const double*v,size_t n,double at){
    double total=0;for(size_t i=0;i<n;i++)total+=v[i];
    size_t effective=n%2?2*n:n;if(n%2)total*=2;
    at=fmod(at,total);if(at<0)at+=total;
    for(size_t i=0;i<effective;i++){
        if(at<v[i%n])return !(i%2);
        at-=v[i%n];
    }
    return true;
}
int main(void){
    const double patterns[][4]={{4,4},{1,3,4,2},{2,1,3},{3},{0,4},{4,0,2}};
    const size_t counts[]={2,4,3,1,2,3};
    size_t intervals=0,zero=0;
    for(size_t k=0;k<sizeof counts/sizeof counts[0];k++)
        for(int phase=-24;phase<=24;phase++){
            MWDashCursor d;assert(mw_dash_begin(&d,patterns[k],counts[k],phase*.25));
            double pos=0;
            while(pos<48){
                bool paint,ended;
                double limit=fmin(48-pos,1.25+(intervals%5)*.25);
                double take=mw_dash_take(&d,limit,&paint,&ended);
                if(take==0){assert(ended);zero++;continue;}
                assert(take>0&&take<=limit);
                assert(paint==reference(patterns[k],counts[k],phase*.25+pos+take*.5));
                pos+=take;intervals++;
            }
            assert(pos==48);
        }
    assert(!mw_dash_period(NULL,2));
    assert(!mw_dash_period((double[]){0,0},2));
    assert(!mw_dash_period((double[]){2,-1},2));
    assert(!mw_dash_period((double[]){INFINITY,1},2));
    assert(!mw_dash_period((double[]){NAN,1},2));
    assert(fabs(mw_dash_user_length(12,4,.5,0,0,-1)-sqrt(52.0))<1e-12);
    assert(mw_dash_user_length(12,0,.5,0,0,-1)==6);
    assert(mw_dash_user_length(0,12,.5,0,0,-1)==12);
    printf("PASS cg dash production cursor: %zu positive intervals, %zu zero runs; invalid patterns and anisotropic metric\n",intervals,zero);
}
