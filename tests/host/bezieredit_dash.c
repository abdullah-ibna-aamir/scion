/* Production shared ordinary element-edit and dash math, with independent
 * expected geometry/state and phase samples. ObjC guest remains unrun. */
#include "../../src/appkit/bezieredit_model.h"
#include "../../src/appkit/cgdashmodel.h"
#include "../../src/appkit/cgcurvebounds.h"
#include <stdio.h>
#include <assert.h>
#include <string.h>
static bool eq(MWBezierPoint a,MWBezierPoint b){return a.x==b.x&&a.y==b.y;}
int main(void){
 unsigned edits=0,phases=0;
 for(int x=-14;x<=14;x++)for(int y=-14;y<=14;y++)for(int which=0;which<8;which++){
    MWBezierElement e[]={
      {MWBezierMove,{{1,2}}},{MWBezierLine,{{3,4}}},{MWBezierCubic,{{5,6},{7,8},{9,10}}},
      {MWBezierClose,{{0,0}}},{MWBezierMove,{{11,12}}},{MWBezierQuad,{{13,14},{15,16}}},
      {MWBezierLine,{{17,18}}},{MWBezierClose,{{0,0}}}};
    MWBezierElement original[8];memcpy(original,e,sizeof e);
    MWBezierPoint v[]={{x,y},{x+1,y+2},{x+2,y+4}},p[3],a,b;
    int expected[]={0,1,2,3,0,4,1,3},kind;
    assert(mw_bezier_inspect(e,8,which,&kind,p)&&kind==expected[which]);
    assert(mw_bezier_replace(e,8,which,v));
    int target=which==3?0:which==7?4:which;
    for(int j=0;j<8;j++){
       assert(e[j].type==original[j].type);
       if(j!=target)assert(!memcmp(e[j].p,original[j].p,sizeof e[j].p));
    }
    int n=target==2?3:target==5?2:1;
    for(int j=0;j<n;j++)assert(eq(e[target].p[j],v[j]));
    assert(mw_bezier_inspect(e,8,which,&kind,p)&&eq(p[0],v[0]));
    assert(mw_bezier_tail(e,8,&a,&b)&&eq(a,e[4].p[0])&&eq(b,e[4].p[0]));
    assert(mw_bezier_tail(e,7,&a,&b)&&eq(b,e[6].p[0]));
    assert(mw_bezier_tail(e,6,&a,&b)&&eq(b,e[5].p[1]));
    assert(mw_bezier_tail(e,4,&a,&b)&&eq(b,e[0].p[0]));
    /* Edited controls define true quadratic/cubic bounds independently of
     * the control-point rectangle; sampled curves must stay inside. */
    if(which==2){double lo=INFINITY,hi=-INFINITY,A=e[1].p[0].y,B=v[0].y,C=v[1].y,D=v[2].y;
      mw_cubic_bounds(A,B,C,D,&lo,&hi);
      for(int j=0;j<=64;j++){double t=j/64.,u=1-t,q=u*u*u*A+3*u*u*t*B+3*u*t*t*C+t*t*t*D;assert(q>=lo-1e-9&&q<=hi+1e-9);}
    }
    MWBezierElement copy[8];memcpy(copy,e,sizeof e);MWBezierPoint bad[3]={{NAN,0},{0,0},{0,0}};
    assert(!mw_bezier_replace(e,8,which,bad)&&!memcmp(e,copy,sizeof e));
    assert(!mw_bezier_inspect(e,8,8,NULL,NULL)&&!mw_bezier_replace(e,8,8,v));
    edits++;
 }
 for(int on=1;on<=12;on++)for(int off=1;off<=12;off++)for(int phase=-40;phase<=40;phase++){
    double pat[]={on,off}; MWDashCursor d;assert(mw_dash_begin(&d,pat,2,phase*.25));
    double s=0,period=on+off;
    for(int i=0;i<64;i++){
       double mid=s+.125; bool paint,ended;double take=mw_dash_take(&d,.25,&paint,&ended);
       assert(fabs(take-.25)<1e-12);
       double m=fmod(mid+phase*.25,period);if(m<0)m+=period;
       assert(paint==(m<on));s+=take;
    }
    phases++;
 }
 printf("PASS editable path: %u command replacement/tail/bounds cases; dash phase: %u independent 64-step sequences\n",edits,phases);
}
