/* Geometry oracle cross-checks the same pure model as the AppKit caller.
 * Derive desired source coordinates independently at destination sample points. */
#include "../../src/appkit/nsimage_geometry.h"
#include "../../src/appkit/nsgraphics_state.h"
#include <assert.h>
#include <stdio.h>
#include <stdint.h>
static bool inside(MWImageRect r,double x,double y){
    return x>=r.x&&x<r.x+r.w&&y>=r.y&&y<r.y+r.h;
}
static bool near(double a,double b){return fabs(a-b)<1e-8;}
int main(void){
    size_t cases=0,samples=0,blends=0;
    for(int w=1;w<=6;w++)for(int h=1;h<=5;h++)
    for(int x=-2;x<=w+1;x++)for(int y=-2;y<=h+1;y++)
    for(int sw=1;sw<=w+2;sw++)for(int sh=1;sh<=h+2;sh++)
    for(int f=0;f<2;f++){
        MWImageRect src={x,y,sw,sh},dst={3.25,7.5,sw*1.75,sh*2.25},point;
        assert(mw_image_point_destination(&point,src,w,h,3.25,7.5,f));
        assert(near(point.w,sw)&&near(point.h,sh)&&near(point.y,f?7.5-sh:7.5));
        MWImageGeometry g;
        bool expected=x<w&&y<h&&x+sw>0&&y+sh>0;
        assert(mw_image_draw_geometry(&g,dst,src,w,h,f)==expected);cases++;
        if(!expected)continue;
        for(int i=0;i<9;i++)for(int j=0;j<9;j++){
            double u=(i+.413)/9,v=(j+.271)/9;
            double dx=dst.x+u*dst.w,dy=dst.y+v*dst.h;
            double sx=x+u*sw,sy=y+(f?1-v:v)*sh;
            bool show=sx>=0&&sx<w&&sy>=0&&sy<h;
            if(g.needsClip)assert(inside(g.clip,dx,dy)==show);
            else assert(inside(g.whole,dx,dy)==show);
            if(show){
                assert(near((dx-g.whole.x)/g.whole.w*w,sx));
                double mapped=(dy-g.whole.y)/g.whole.h*h;
                assert(near(f?h-mapped:mapped,sy));
            }samples++;
        }
    }
    MWImageGeometry g;MWImageRect zero={0,0,0,0},dst={2,1,8,6},point;
    assert(mw_image_draw_geometry(&g,dst,zero,4,3,0)&&!g.needsClip&&near(g.whole.w,8));
    assert(mw_image_point_destination(&point,zero,4,3,2,1,0)&&point.w==4&&point.h==3);
    assert(!mw_image_draw_geometry(&g,dst,(MWImageRect){1,0,0,1},4,3,0));
    assert(!mw_image_draw_geometry(&g,dst,(MWImageRect){NAN,0,1,1},4,3,0));
    assert(!mw_image_draw_geometry(&g,dst,(MWImageRect){0,0,1,-1},4,3,0));
    assert(!mw_image_draw_geometry(&g,dst,zero,0,3,0));
    /* Independently enumerated documented public enum correspondences. */
    const int expected[]={16,17,0,18,19,20,21,22,23,24,25,26,0,27,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15};
    for(unsigned i=0;i<sizeof expected/sizeof expected[0];i++){
        assert(mw_context_cg_blend(i)==expected[i]);
        assert(mw_context_ns_composite(expected[i])==(i==12?2:i));blends++;
    }
    assert(mw_context_ns_composite(-1)==2&&mw_context_ns_composite(28)==2&&mw_context_cg_blend(UINT32_MAX)==0);
    printf("PASS image geometry cases=%zu, inverse samples=%zu, blend correspondence=%zu\n",cases,samples,blends);return 0;
}
