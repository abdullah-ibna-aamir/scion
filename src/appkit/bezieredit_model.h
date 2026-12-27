/* Ordinary editable Bezier elements, retaining the path's original command
 * kinds. Platform-independent point model is shared by the actual path and
 * the host oracle. */
#pragma once
#include <stddef.h>
#include <stdbool.h>
#include <math.h>
#ifndef MW_BEZIER_POINT
typedef struct { double x,y; } MWBezierPoint;
#else
typedef MW_BEZIER_POINT MWBezierPoint;
#endif
enum { MWBezierMove,MWBezierLine,MWBezierQuad,MWBezierCubic,MWBezierClose };
typedef struct { int type; MWBezierPoint p[3]; } MWBezierElement;
static inline unsigned mw_bezier_stored_count(int type){
    return type==MWBezierCubic?3:type==MWBezierQuad?2:type==MWBezierClose?0:1;
}
static inline size_t mw_bezier_start_index(const MWBezierElement *es,size_t i){
    while(i && es[i].type!=MWBezierMove)--i;
    return i;
}
static inline int mw_bezier_appkit_kind(int type){
    switch(type){
    case MWBezierMove:return 0;
    case MWBezierLine:return 1;
    case MWBezierCubic:return 2;
    case MWBezierClose:return 3;
    case MWBezierQuad:return 4;
    default:return -1;
    }
}
static inline bool mw_bezier_inspect(const MWBezierElement *es,size_t n,size_t i,
        int *kind,MWBezierPoint *points){
    if(!es||i>=n)return false;
    const MWBezierElement *e=es+i;int k=mw_bezier_appkit_kind(e->type);
    if(k<0)return false;
    if(kind)*kind=k;
    if(points){
        if(e->type==MWBezierClose)points[0]=es[mw_bezier_start_index(es,i)].p[0];
        else for(unsigned j=0;j<mw_bezier_stored_count(e->type);j++)points[j]=e->p[j];
    }
    return true;
}
/* A close command's associated point is its subpath start. Moving that
 * point edits the move command, preserving the closure rather than
 * inserting a new segment or breaking the stored command topology. */
static inline bool mw_bezier_replace(MWBezierElement *es,size_t n,size_t i,
        const MWBezierPoint *points){
    if(!es||!points||i>=n||mw_bezier_appkit_kind(es[i].type)<0)return false;
    if(es[i].type==MWBezierClose)i=mw_bezier_start_index(es,i);
    unsigned k=mw_bezier_stored_count(es[i].type);
    for(unsigned j=0;j<k;j++)if(!isfinite(points[j].x)||!isfinite(points[j].y))return false;
    for(unsigned j=0;j<k;j++)es[i].p[j]=points[j];
    return true;
}
static inline bool mw_bezier_tail(const MWBezierElement *es,size_t n,
        MWBezierPoint *start,MWBezierPoint *current){
    if(!es||!n)return false;
    *start=es[mw_bezier_start_index(es,n-1)].p[0];
    unsigned k=mw_bezier_stored_count(es[n-1].type);
    *current=k?es[n-1].p[k-1]:*start;
    return true;
}
