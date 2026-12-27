#include "../../src/appkit/cgstroke_model.h"
#include "../../src/appkit/cgdashmodel.h"
#include <assert.h>
#include <stdio.h>
typedef struct{MWStrokePoint p[64][64];size_t n[64],count;}Shape;
static void collect(void*ctx,const MWStrokePoint*p,size_t n){
    Shape*s=ctx;int orientation=mw_stroke_orientation(p,n);if(!orientation)return;
    assert(n<=64&&s->count<64);size_t k=s->count++;s->n[k]=n;
    for(size_t i=0;i<n;i++)s->p[k][i]=p[orientation<0?n-1-i:i];
}
static int hit(const Shape*s,double x,double y){
    for(size_t k=0;k<s->count;k++){
        size_t n=s->n[k];bool inside=true;
        for(size_t i=0;i<n;i++){MWStrokePoint a=s->p[k][i],b=s->p[k][(i+1)%n];
            if((b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x)<-1e-9){inside=false;break;}}
        if(inside)return 1;
    }return 0;
}
int main(void){
    const MWStrokePoint line[]={{6,10},{24,10}};Shape butt={0},square={0},round={0};
    mw_stroke_polyline(line,2,false,2,MWStrokeButt,MWStrokeMiter,10,&butt,collect);
    mw_stroke_polyline(line,2,false,2,MWStrokeSquare,MWStrokeMiter,10,&square,collect);
    mw_stroke_polyline(line,2,false,2,MWStrokeRoundCap,MWStrokeMiter,10,&round,collect);
    size_t samples=0;
    for(int i=0;i<32;i++)for(int j=0;j<20;j++){
        double x=i+.5,y=j+.5;
        assert(hit(&butt,x,y)==(x>6&&x<24&&y>8&&y<12));
        assert(hit(&square,x,y)==(x>4&&x<26&&y>8&&y<12));
        double dx=x<6?6-x:x>24?x-24:0,dy=y-10,d=hypot(dx,dy);
        if(d<1.8||d>2.1)assert(hit(&round,x,y)==(d<2));
        ++samples;
    }
    const MWStrokePoint elbow[]={{6,10},{24,10},{24,24}};Shape miter={0},bevel={0},limited={0};
    mw_stroke_polyline(elbow,3,false,2,MWStrokeButt,MWStrokeMiter,10,&miter,collect);
    mw_stroke_polyline(elbow,3,false,2,MWStrokeButt,MWStrokeBevel,10,&bevel,collect);
    mw_stroke_polyline(elbow,3,false,2,MWStrokeButt,MWStrokeMiter,1,&limited,collect);
    assert(hit(&miter,25.5,8.5));assert(!hit(&bevel,25.5,8.5));assert(!hit(&limited,25.5,8.5));
    const MWStrokePoint box[]={{12,12},{28,12},{28,28},{12,28},{12,12}};Shape ring={0};
    mw_stroke_polyline(box,5,true,2,MWStrokeButt,MWStrokeMiter,10,&ring,collect);
    for(int i=0;i<40;i++)for(int j=0;j<40;j++){
        double x=i+.5,y=j+.5;bool outer=x>10&&x<30&&y>10&&y<30,inner=x>14&&x<26&&y>14&&y<26;
        assert(hit(&ring,x,y)==(outer&&!inner));++samples;
    }
    MWDashCursor dash;const double lengths[]={4,4};assert(mw_dash_begin(&dash,lengths,2,2));
    double intervals[8];size_t n=0;
    for(double pos=0;pos<24;){bool paint,ended;double take=mw_dash_take(&dash,24-pos,&paint,&ended);
        if(paint){assert(n+2<=8);intervals[n++]=pos;intervals[n++]=pos+take;}assert(take>0);pos+=take;}
    const double expected[]={0,2,6,10,14,18,22,24};
    for(size_t i=0;i<8;i++)assert(intervals[i]==expected[i]);
    assert(n==8);
    printf("PASS shared stroke polygons: %zu analytic sample points, caps/joins and exact detached dash intervals\n",samples);
}
