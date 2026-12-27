#include "../../src/appkit/cgclipmask_model.h"
#include "../../src/appkit/cgstroke_model.h"
#include <assert.h>
#include <stdio.h>
typedef struct{double minx,miny,maxx,maxy;size_t polygons;} Bounds;
static void bounds(void*ctx,const MWStrokePoint*p,size_t n){
    Bounds*b=ctx;if(!mw_stroke_orientation(p,n))return;
    for(size_t i=0;i<n;i++){
        b->minx=fmin(b->minx,p[i].x);b->miny=fmin(b->miny,p[i].y);
        b->maxx=fmax(b->maxx,p[i].x);b->maxy=fmax(b->maxy,p[i].y);
    }b->polygons++;
}
int main(void){
    size_t cases=0;
    for(unsigned a=0;a<256;a++){
        assert(mw_mask_inverse8((uint8_t)a)==255-a);
        for(unsigned b=0;b<256;b++){
            unsigned expected=(a*b+127)/255;
            assert(mw_clip_mask_intersection((uint8_t)a,1,b/255.0)==expected);
            assert(mw_clip_mask_intersection((uint8_t)a,b/255.0,1)==expected);
            for(unsigned c=0;c<=4;c++){
                unsigned result=(2*a*b*c+1020)/(2*1020);
                assert(mw_clip_mask_intersection((uint8_t)a,c/4.0,b/255.0)==result);
                cases++;
            }
        }
    }
    assert(mw_clip_mask_intersection(255,NAN,1)==0);
    assert(mw_clip_mask_intersection(255,2,2)==255);
    const MWStrokePoint line[]={{7,10},{43,10},{43,20}};
    Bounds b={INFINITY,INFINITY,-INFINITY,-INFINITY,0};
    mw_stroke_polyline(line,3,false,2,MWStrokeButt,MWStrokeMiter,10,&b,bounds);
    assert(b.polygons==3&&b.minx==7&&b.miny==8&&b.maxx==45&&b.maxy==20);
    printf("PASS mask intersection: %zu fractional combinations, inversion and shared stroke outline bounds\n",cases);
    return 0;
}
