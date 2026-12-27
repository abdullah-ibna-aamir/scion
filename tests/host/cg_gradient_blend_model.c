#include "../../src/appkit/cglineargradient_model.h"
#include "../../src/appkit/cgseparableblend_model.h"
#include <assert.h>
#include <stdio.h>
static long double reference(int mode,long double b,long double s){
    switch(mode){
    case 1:return b*s;
    case 2:return 1-(1-b)*(1-s);
    case 3:return b<.5L?2*b*s:2*(b+s-b*s)-1;
    case 4:return b<s?b:s;
    case 5:return b>s?b:s;
    case 6:return b==0?0:s==1?1:fminl(b/(1-s),1);
    case 7:return b==1?1:s==0?0:fmaxl(1+(b-1)/s,0);
    case 8:if(s<=.5L)return 2*b*s+(1-2*s)*b*b;
           return b+(2*s-1)*((b<=.25L?16*b*b*b-12*b*b+4*b:sqrtl(b))-b);
    case 9:return s<.5L?2*b*s:2*(b+s-b*s)-1;
    case 10:return b>s?b-s:s-b;
    case 11:return b*(1-s)+s*(1-b);
    }
    return s;
}
static bool contains(const MWGradientPoint*p,size_t n,double x,double y){
    for(size_t i=0;i<n;i++){
        MWGradientPoint a=p[i],b=p[(i+1)%n];
        if((b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x)<-1e-9)return false;
    }
    return n>=3;
}
int main(void){
    size_t samples=0,blend=0,geometry=0;
    MWGradientStop g[3];
    const double rgb[]={1,0,0,.5,0,1,0,.75,0,0,1,1};
    assert(mw_gradient_stops(g,rgb,NULL,3,3)&&g[1].t==.5);
    for(int k=-16;k<=80;k++){
        double t=fmax(0,fmin(1,k/64.0)),u=t<=.5?t*2:(t-.5)*2;
        int index=t<=.5?0:1;
        double a=rgb[4*index+3]*(1-u)+rgb[4*(index+1)+3]*u;
        float actual[4];mw_gradient_sample(g,3,k/64.0,actual);
        for(int c=0;c<3;c++)assert(fabs(actual[c]-a*(rgb[4*index+c]*(1-u)+rgb[4*(index+1)+c]*u))<1e-6);
        assert(fabs(actual[3]-a)<1e-6);samples++;
    }
    const double gray[]={.2,1,.8,1},locations[]={.25,.75};
    assert(mw_gradient_stops(g,gray,locations,2,1));
    for(int i=-20;i<=120;i++){
        double t=i/100.0,u=fmax(0,fmin(1,(t-.25)*2)),v=.2+.6*u;float actual[4];
        mw_gradient_sample(g,2,t,actual);
        assert(fabs(actual[0]-v)<1e-6&&actual[0]==actual[1]&&actual[1]==actual[2]&&actual[3]==1);samples++;
    }
    const double jump[]={0,1,.5,1,1,1},duplicate[]={.5,.5,.75};
    assert(mw_gradient_stops(g,jump,duplicate,3,1));
    float out[4];mw_gradient_sample(g,3,.49,out);assert(out[0]==0);
    mw_gradient_sample(g,3,.5,out);assert(out[0]==.5f);
    assert(!mw_gradient_stops(g,gray,(double[]){.75,.25},2,1));
    assert(!mw_gradient_stops(g,gray,(double[]){0,NAN},2,1));
    assert(!mw_gradient_stops(g,gray,NULL,1,1));
    assert(!mw_gradient_stops(g,gray,NULL,2,2));
    MWGradientProjection p;
    assert(mw_gradient_project(2,3,6,7,.5,0,0,-1,-1,12,&p));
    for(int x=0;x<20;x++)for(int y=0;y<16;y++){
        double actual=mw_gradient_t(p,(MWGradientPoint){x+.5,y+.5});
        double expected=((.5*(x+.5)-3)+(9-(y+.5)))/8;
        assert(fabs(actual-expected)<1e-12);geometry++;
    }
    assert(!mw_gradient_project(2,3,2,3,1,0,0,1,0,0,&p));
    for(int i=0;i<3;i++){
        MWGradientPoint points[8]={{0,0},{16,0},{16,8},{0,8}},tmp[8];
        p=(MWGradientProjection){.125,i*.125,-.5};
        size_t n=mw_gradient_halfspace(points,4,tmp,p,0,true);
        n=mw_gradient_halfspace(tmp,n,points,p,1,false);
        assert(n>=3&&n<=6);
        for(size_t k=0;k<n;k++){double t=mw_gradient_t(p,points[k]);assert(t>=-1e-9&&t<=1+1e-9);}
        for(int x=0;x<16;x++)for(int y=0;y<8;y++){
            double t=mw_gradient_t(p,(MWGradientPoint){x+.5,y+.5});
            assert(contains(points,n,x+.5,y+.5)==(t>=0&&t<=1));geometry++;
        }
    }
    for(int m=1;m<=11;m++)for(int bi=0;bi<=16;bi++)for(int si=0;si<=16;si++){
        long double b=bi/16.L,s=si/16.L,mix=reference(m,b,s);
        assert(fabsl(mix-mw_blend_channel(m,(double)b,(double)s))<1e-12L);
        for(int ai=0;ai<=4;ai++)for(int di=0;di<=4;di++)for(int ci=1;ci<=4;ci++){
            long double sa=ai/4.L,da=di/4.L,as=sa*.75L*ci/4.L;
            float src[4]={(float)(s*sa),0,0,(float)sa};
            float dst[4]={(float)(b*da),0,0,(float)da};
            mw_blend_source_over(m,src,dst,.75,ci/4.0);
            /* Independently first mix source with backdrop by overlap,
             * then perform source-over alpha weighting. */
            long double effective=(1-da)*s+da*mix;
            long double expected=as*effective+(1-as)*da*b;
            assert(fabsl(dst[0]-expected)<1e-6L&&fabsl(dst[3]-(as+(1-as)*da))<1e-6L);
            blend++;
        }
    }
    printf("PASS gradient stop samples %zu, projection/clip %zu, separable alpha/mode combinations %zu\n",samples,geometry,blend);
}
