/* Cross-check tile/cap/inside-frame geometry with independent sample tests. */
#include "../../src/appkit/nsmultipart_model.h"
#include "../../src/appkit/nsframe_model.h"
#include <assert.h>
#include <stdio.h>
static bool inside(MWImageRect r,double x,double y){return x>=r.x&&x<r.x+r.w&&y>=r.y&&y<r.y+r.h;}
static bool near(double a,double b){return fabs(a-b)<1e-8;}
int main(void){
    size_t axisCases=0,partsSamples=0,tileCases=0,tileSamples=0,frameCases=0,frameSamples=0;
    for(int w=1;w<=16;w++)for(int h=1;h<=13;h++)
    for(int a=0;a<=6;a++)for(int b=0;b<=6;b++)for(int v=0;v<2;v++){
        MWImageRect f={2,3,w,h},p[3];assert(mw_three_parts(f,a,b,v,p));axisCases++;
        double len=v?h:w,sum=a+b,cap1=sum>len?a*len/sum:a,cap2=sum>len?b*len/sum:b;
        assert(near(v?p[0].h:p[0].w,cap1)&&near(v?p[2].h:p[2].w,cap2));
        for(int x=0;x<w;x++)for(int y=0;y<h;y++){
            double sx=x+2.413,sy=y+3.271,along=v?(f.y+h-sy):sx-f.x;
            int expected=along<cap1?0:along<len-cap2?1:2,count=0;
            for(int i=0;i<3;i++)if(inside(p[i],sx,sy)){count++;assert(i==expected);}
            assert(count==1);partsSamples++;
        }
    }
    for(int w=1;w<=10;w++)for(int h=1;h<=8;h++)for(int l=0;l<=3;l++)for(int r=0;r<=3;r++)
    for(int top=0;top<=3;top++)for(int bot=0;bot<=3;bot++)for(int flip=0;flip<2;flip++){
        MWImageRect f={2,3,w,h},p[9];assert(mw_nine_parts(f,l,r,top,bot,flip,p));axisCases++;
        double left=l+r>w?l*(double)w/(l+r):l,right=l+r>w?r*(double)w/(l+r):r;
        double t=top+bot>h?top*(double)h/(top+bot):top,b=top+bot>h?bot*(double)h/(top+bot):bot;
        for(int x=0;x<w;x++)for(int y=0;y<h;y++){
            double sx=x+2.413,sy=y+3.271,ax=sx-f.x,ay=flip?sy-f.y:f.y+h-sy;
            int col=ax<left?0:ax<w-right?1:2,row=ay<t?0:ay<h-b?1:2,count=0;
            for(int i=0;i<9;i++)if(inside(p[i],sx,sy)){count++;assert(i==row*3+col);}
            assert(count==1);partsSamples++;
        }
    }
    for(int w=1;w<=15;w++)for(int h=1;h<=12;h++)
    for(int sw=1;sw<=6;sw++)for(int sh=1;sh<=6;sh++)for(int mask=0;mask<4;mask++){
        MWImageRect area={3,4,w,h};MWPartTiles p;assert(mw_part_tiles(area,sw,sh,mask&1,mask&2,&p));tileCases++;
        int tw=mask&1?sw:w,th=mask&2?sh:h;
        assert(p.nx==(size_t)((w+tw-1)/tw)&&p.ny==(size_t)((h+th-1)/th));
        for(int y=0;y<h;y++)for(int x=0;x<w;x++){
            MWImageRect t=mw_part_tile(p,(size_t)(x/tw),(size_t)(y/th));
            assert(inside(t,x+3.413,y+4.271)&&near(x+3.413-t.x,(x%tw)+.413)&&near(y+4.271-t.y,(y%th)+.271));tileSamples++;
        }
    }
    MWPartTiles grid;assert(!mw_part_tiles((MWImageRect){0,0,1000,1000},1,1,true,true,&grid));
    assert(!mw_part_tiles((MWImageRect){0,0,10,10},0,1,true,true,&grid));
    for(int w=1;w<=18;w++)for(int h=1;h<=15;h++)for(int n=0;n<=40;n++){
        double width=n/4.;MWImageRect f={2,3,w,h},p[4];size_t count=mw_frame_strips(f,width,p);frameCases++;
        for(int y=0;y<h;y++)for(int x=0;x<w;x++){
            double sx=x+.413,sy=y+.271;bool expected=width>0&&(sx<width||sx>=w-width||sy<width||sy>=h-width);
            int hit=0;for(size_t i=0;i<count;i++)if(inside(p[i],sx+f.x,sy+f.y))hit++;
            assert(hit==expected);frameSamples++;
        }
        for(size_t i=0;i<count;i++)assert(p[i].x>=f.x&&p[i].y>=f.y&&p[i].x+p[i].w<=f.x+f.w+1e-9&&p[i].y+p[i].h<=f.y+f.h+1e-9);
    }
    MWImageRect strips[4];assert(!mw_frame_strips((MWImageRect){0,0,4,4},NAN,strips));
    printf("PASS multipart axes=%zu samples=%zu, tile grids=%zu samples=%zu, frame geometry=%zu samples=%zu\n",axisCases,partsSamples,tileCases,tileSamples,frameCases,frameSamples);return 0;
}
