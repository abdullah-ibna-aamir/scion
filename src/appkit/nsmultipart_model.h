/* Bounded geometry for normal three/nine-part NSImage controls. */
#ifndef MW_NSMULTIPART_MODEL_H
#define MW_NSMULTIPART_MODEL_H
#include "nsimage_geometry.h"
#include <stddef.h>
typedef struct { double p[4]; } MWPartsAxis;
typedef struct { MWImageRect area; double w,h; size_t nx,ny; } MWPartTiles;
#define MW_PART_TILE_LIMIT ((size_t)65536)
static inline bool mw_parts_axis(double origin,double length,double low,double high,MWPartsAxis *out){
    if(!out||!isfinite(origin)||!isfinite(length)||!isfinite(origin+length)||length<=0||
       !isfinite(low)||!isfinite(high)||low<0||high<0)return false;
    if(low>length||high>length||low>length-high){
        /* Proportional shrink only when caps cannot fit; no overlapping ink. */
        double m=fmax(low,high),a=low/m,b=high/m;
        low=length*a/(a+b);high=length-low;
    }
    out->p[0]=origin;out->p[1]=origin+low;out->p[2]=origin+length-high;out->p[3]=origin+length;
    if(out->p[1]>out->p[2])out->p[2]=out->p[1];
    return true;
}
static inline MWImageRect mw_part_cell(MWPartsAxis x,MWPartsAxis y,unsigned col,unsigned row){
    return (MWImageRect){x.p[col],y.p[row],x.p[col+1]-x.p[col],y.p[row+1]-y.p[row]};
}
static inline bool mw_three_parts(MWImageRect f,double start,double end,bool vertical,MWImageRect out[3]){
    if(!out||!mw_image_rect_valid(f))return false;
    MWPartsAxis p;
    /* Vertical start cap is at the high coordinate in both coordinate
     * systems; the explicit flipped flag controls image orientation. */
    if(!mw_parts_axis(vertical?f.y:f.x,vertical?f.h:f.w,vertical?end:start,vertical?start:end,&p))return false;
    for(unsigned i=0;i<3;i++){
        unsigned j=vertical?2-i:i;
        out[i]=vertical?(MWImageRect){f.x,p.p[j],f.w,p.p[j+1]-p.p[j]}:
                       (MWImageRect){p.p[j],f.y,p.p[j+1]-p.p[j],f.h};
    }
    return true;
}
static inline bool mw_nine_parts(MWImageRect f,double left,double right,double top,double bottom,bool flipped,MWImageRect out[9]){
    MWPartsAxis x,y;
    if(!out||!mw_image_rect_valid(f)||
       !mw_parts_axis(f.x,f.w,left,right,&x)||!mw_parts_axis(f.y,f.h,flipped?top:bottom,flipped?bottom:top,&y))return false;
    for(unsigned row=0;row<3;row++)for(unsigned col=0;col<3;col++)
        out[row*3+col]=mw_part_cell(x,y,col,flipped?row:2-row);
    return true;
}
static inline bool mw_part_tiles(MWImageRect r,double sourceW,double sourceH,bool tileX,bool tileY,MWPartTiles *out){
    if(!out||!mw_image_rect_valid(r)||!isfinite(sourceW)||!isfinite(sourceH)||sourceW<=0||sourceH<=0)return false;
    double w=tileX?sourceW:r.w,h=tileY?sourceH:r.h;
    double nx=ceil(r.w/w),ny=ceil(r.h/h);
    if(!isfinite(nx)||!isfinite(ny)||nx<1||ny<1||nx>MW_PART_TILE_LIMIT||ny>MW_PART_TILE_LIMIT||nx*ny>MW_PART_TILE_LIMIT)return false;
    *out=(MWPartTiles){r,w,h,(size_t)nx,(size_t)ny};return true;
}
static inline MWImageRect mw_part_tile(MWPartTiles p,size_t x,size_t y){
    return (MWImageRect){p.area.x+x*p.w,p.area.y+y*p.h,p.w,p.h};
}
#endif
