#ifndef MW_COLLECTION_FLOW_MODEL_H
#define MW_COLLECTION_FLOW_MODEL_H
#include <float.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
typedef struct {double x,y,w,h;} MWCollectionRect;
typedef struct {
    double cross,main,itemCross,itemMain,crossGap,mainGap,crossLead,crossTrail,mainLead,mainTrail;
    size_t count,perLine,lines;
} MWCollectionFlow;
static inline double mw_flow_nonnegative(double x){return isfinite(x)&&x>0?x:0;}
static inline double mw_flow_positive(double x){return isfinite(x)&&x>0?x:1;}
static inline MWCollectionFlow mw_flow_section(double cross,double itemCross,double itemMain,double crossGap,double mainGap,
                                                double crossLead,double crossTrail,double mainLead,double mainTrail,size_t count){
    MWCollectionFlow r={0};
    r.cross=mw_flow_nonnegative(cross);r.itemCross=mw_flow_positive(itemCross);r.itemMain=mw_flow_positive(itemMain);
    r.crossGap=mw_flow_nonnegative(crossGap);r.mainGap=mw_flow_nonnegative(mainGap);
    r.crossLead=mw_flow_nonnegative(crossLead);r.crossTrail=mw_flow_nonnegative(crossTrail);
    r.mainLead=mw_flow_nonnegative(mainLead);r.mainTrail=mw_flow_nonnegative(mainTrail);r.count=count;
    double available=fmax(0,r.cross-r.crossLead-r.crossTrail);
    double fit=floor((available+r.crossGap)/(r.itemCross+r.crossGap));
    r.perLine=fit>=(double)SIZE_MAX?SIZE_MAX:fit>=1?(size_t)fit:1;
    if(r.perLine>1)r.crossGap=fmax(r.crossGap,(available-r.perLine*r.itemCross)/(r.perLine-1));
    r.lines=count/r.perLine+(count%r.perLine!=0);
    if(r.lines)r.main=fmin(DBL_MAX,r.mainLead+r.lines*r.itemMain+(r.lines-1)*r.mainGap+r.mainTrail);
    return r;
}
static inline MWCollectionRect mw_flow_item(MWCollectionFlow r,double start,size_t index,int horizontal){
    if(index>=r.count)return(MWCollectionRect){0,0,0,0};
    double x=r.crossLead+(index%r.perLine)*(r.itemCross+r.crossGap);
    double y=start+r.mainLead+(index/r.perLine)*(r.itemMain+r.mainGap);
    return horizontal?(MWCollectionRect){y,x,r.itemMain,r.itemCross}:(MWCollectionRect){x,y,r.itemCross,r.itemMain};
}
typedef struct {size_t first,last;} MWCollectionLineWindow;
static inline MWCollectionLineWindow mw_flow_lines_in_range(MWCollectionFlow r,double start,double min,double max){
    if(!r.lines||!isfinite(min)||!isfinite(max)||max<=min)return(MWCollectionLineWindow){0,0};
    double origin=start+r.mainLead,pitch=r.itemMain+r.mainGap;
    if(max<=origin||min>=origin+(r.lines-1)*pitch+r.itemMain)return(MWCollectionLineWindow){0,0};
    double first=floor((min-origin)/pitch),last=ceil((max-origin)/pitch);
    size_t a=first<=0?0:first>=(double)r.lines?r.lines:(size_t)first;
    size_t b=last<=0?0:last>=(double)r.lines?r.lines:(size_t)last;
    return(MWCollectionLineWindow){a,b};
}
#endif
