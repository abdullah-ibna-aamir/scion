/* Host-only independent numerical geometry and clip-reset oracle. */
#include "../../src/appkit/beziertransform_model.h"
#include "../../src/appkit/cgclipreset_model.h"
#include <assert.h>
#include <stdio.h>
#include <float.h>
#include <string.h>
typedef struct {MWBezierElement e[4096];size_t n;} Path;
static bool emit(void *ctx,int kind,const MWBezierPoint *points,unsigned n){
 Path *p=ctx;if(p->n>=4096)return false;MWBezierElement *e=&p->e[p->n++];
 e->type=kind;for(unsigned j=0;j<n;j++)e->p[j]=points[j];return true;
}
static double independent_distance(MWBezierPoint p,MWBezierPoint a,MWBezierPoint b){
 double dx=b.x-a.x,dy=b.y-a.y,dd=dx*dx+dy*dy;
 double t=dd?((p.x-a.x)*dx+(p.y-a.y)*dy)/dd:0;
 t=fmax(0,fmin(1,t));double x=p.x-a.x-t*dx,y=p.y-a.y-t*dy;return sqrt(x*x+y*y);
}
static bool eq(MWBezierPoint a,MWBezierPoint b){return a.x==b.x&&a.y==b.y;}
int main(void){
 unsigned samples=0,reversals=0,clips=0;
 for(int i=-8;i<=8;i++)for(int j=-8;j<=8;j++)for(int k=1;k<=3;k++){
    MWBezierElement e[]={{MWBezierMove,{{0,0}}},{MWBezierCubic,{{i,12+j},{10-j,i},{12,2}}}};
    Path flat={0};double tol=.125*k;
    assert(mw_bezier_flatten(e,2,tol,emit,&flat)&&flat.n>=2);
    assert(eq(flat.e[0].p[0],e[0].p[0])&&eq(flat.e[flat.n-1].p[0],e[1].p[2]));
    for(size_t n=1;n<flat.n;n++)assert(flat.e[n].type==MWBezierLine);
    for(int t=0;t<=128;t++){
      double f=t/128.,u=1-f;
      MWBezierPoint p={3*u*u*f*i+3*u*f*f*(10-j)+f*f*f*12,3*u*u*f*(12+j)+3*u*f*f*i+f*f*f*2};
      double distance=DBL_MAX;
      for(size_t n=1;n<flat.n;n++)distance=fmin(distance,independent_distance(p,flat.e[n-1].p[0],flat.e[n].p[0]));
      assert(distance<=tol+1e-9);samples++;
    }
 }
 for(int x=-10;x<=10;x++)for(int y=-10;y<=10;y++){
    MWBezierElement e[]={{MWBezierMove,{{x,y}}},{MWBezierLine,{{x+2,y+2}}},{MWBezierCubic,{{1,2},{3,4},{x+5,y+8}}},
      {MWBezierClose,{{0,0}}},{MWBezierMove,{{3,5}}},{MWBezierQuad,{{x,y},{9,10}}},{MWBezierLine,{{20,21}}}};
    Path a={0},b={0};assert(mw_bezier_reverse(e,7,emit,&a)&&mw_bezier_reverse(a.e,a.n,emit,&b));
    assert(a.n==7&&b.n==7);
    assert(a.e[1].type==MWBezierCubic&&eq(a.e[1].p[0],e[2].p[1])&&eq(a.e[1].p[1],e[2].p[0])&&eq(a.e[1].p[2],e[1].p[0]));
    for(size_t j=0;j<7;j++){assert(e[j].type==b.e[j].type);for(unsigned k=0;k<mw_bezier_stored_count(e[j].type);k++)assert(eq(e[j].p[k],b.e[j].p[k]));}
    reversals++;
 }
 for(int w=1;w<=10;w++)for(int h=1;h<=10;h++)for(int a=-2;a<13;a++)for(int c=-2;c<13;c++)for(int d=0;d<4;d++){
    MWClipResetBox in={a,c,a+d,c+d},b=mw_clip_reset_box(w,h,true,true,in),full=mw_clip_reset_box(w,h,false,true,in);
    assert(full.x0==0&&full.y0==0&&full.x1==w&&full.y1==h);
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
      bool expected=x>=a&&x<a+d&&y>=c&&y<c+d;
      assert((x>=b.x0&&x<b.x1&&y>=b.y0&&y<b.y1)==expected);
    }
    MWClipResetBox none=mw_clip_reset_box(w,h,true,false,in);assert(none.x0==none.x1&&none.y0==none.y1);clips++;
 }
 Path capped={0};assert(!mw_bezier_flat_cubic((MWBezierPoint){0,0},(MWBezierPoint){1,2},(MWBezierPoint){2,2},(MWBezierPoint){3,0},.001,20,emit,&capped)&&capped.n==0);
 uint8_t parent[256],inner[256];for(unsigned i=0;i<256;i++)parent[i]=(uint8_t)i;
 mw_clip_reset_binary(parent,inner,256);for(unsigned i=0;i<256;i++)assert(parent[i]==i&&inner[i]==(i?255:0));
 printf("PASS path tolerance samples=%u, reversed subpaths=%u, clip reset state geometries=%u plus binary mask coverage\n",samples,reversals,clips);
}
