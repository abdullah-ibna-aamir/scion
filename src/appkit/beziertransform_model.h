/* Ordinary path transforms. Shared point/command model is used by the
 * real AppKit path bridge and a host geometry oracle. */
#pragma once
#include "bezieredit_model.h"
typedef bool (*MWBezierEmit)(void *,int,const MWBezierPoint *,unsigned);
static inline MWBezierPoint mw_bezier_mix(MWBezierPoint a,MWBezierPoint b,double t){
    return (MWBezierPoint){a.x*(1-t)+b.x*t,a.y*(1-t)+b.y*t};
}
static inline bool mw_bezier_finite(MWBezierPoint p){return isfinite(p.x)&&isfinite(p.y);}
static inline double mw_bezier_distance(MWBezierPoint p,MWBezierPoint a,MWBezierPoint b){
    double dx=b.x-a.x,dy=b.y-a.y,len=hypot(dx,dy);
    if(!(len>0)||!isfinite(len))return hypot(p.x-a.x,p.y-a.y);
    double proj=(p.x-a.x)*(dx/len)+(p.y-a.y)*(dy/len);
    if(proj<=0)return hypot(p.x-a.x,p.y-a.y);
    if(proj>=len)return hypot(p.x-b.x,p.y-b.y);
    return hypot(p.x-(a.x+proj*(dx/len)),p.y-(a.y+proj*(dy/len)));
}
/* The control polygon lies in a convex tolerance tube of the finite
 * chord if each internal control point is inside it. Split at t=.5
 * until this criterion holds, preserving exact segment endpoints. */
static inline bool mw_bezier_flat_cubic(MWBezierPoint a,MWBezierPoint b,MWBezierPoint c,MWBezierPoint d,
        double tolerance,unsigned depth,MWBezierEmit emit,void *ctx){
    if(!mw_bezier_finite(a)||!mw_bezier_finite(b)||!mw_bezier_finite(c)||!mw_bezier_finite(d))return false;
    if(mw_bezier_distance(b,a,d)<=tolerance&&mw_bezier_distance(c,a,d)<=tolerance)
        return emit(ctx,MWBezierLine,&d,1);
    if(depth>=20)return false; /* never silently emit an out-of-tolerance chord */
    MWBezierPoint ab=mw_bezier_mix(a,b,.5),bc=mw_bezier_mix(b,c,.5),cd=mw_bezier_mix(c,d,.5);
    MWBezierPoint abc=mw_bezier_mix(ab,bc,.5),bcd=mw_bezier_mix(bc,cd,.5),middle=mw_bezier_mix(abc,bcd,.5);
    return mw_bezier_flat_cubic(a,ab,abc,middle,tolerance,depth+1,emit,ctx)&&
           mw_bezier_flat_cubic(middle,bcd,cd,d,tolerance,depth+1,emit,ctx);
}
static inline bool mw_bezier_flatten(const MWBezierElement *es,size_t n,double tolerance,MWBezierEmit emit,void *ctx){
    if(!emit||(!es&&n))return false;
    if(!isfinite(tolerance)||tolerance<=0)tolerance=.6;
    tolerance=fmax(1e-6,tolerance);
    MWBezierPoint start={0,0},current={0,0};bool active=false;
    for(size_t i=0;i<n;i++){
        const MWBezierElement *e=es+i;
        switch(e->type){
        case MWBezierMove:
            if(!mw_bezier_finite(e->p[0])||!emit(ctx,e->type,e->p,1))return false;
            start=current=e->p[0];active=true;break;
        case MWBezierLine:
            if(!active||!mw_bezier_finite(e->p[0])||!emit(ctx,e->type,e->p,1))return false;
            current=e->p[0];break;
        case MWBezierQuad:{
            MWBezierPoint a=mw_bezier_mix(current,e->p[0],2./3.),b=mw_bezier_mix(e->p[1],e->p[0],2./3.);
            if(!active||!mw_bezier_flat_cubic(current,a,b,e->p[1],tolerance,0,emit,ctx))return false;
            current=e->p[1];break;
        }
        case MWBezierCubic:
            if(!active||!mw_bezier_flat_cubic(current,e->p[0],e->p[1],e->p[2],tolerance,0,emit,ctx))return false;
            current=e->p[2];break;
        case MWBezierClose:
            if(!active||!emit(ctx,e->type,NULL,0))return false;
            current=start;active=false;break;
        default:return false;
        }
    }
    return true;
}
/* Reverse each independent subpath. Reverse cubic control point order;
 * a quadratic reuses its one control. A closing line remains implicit. */
static inline bool mw_bezier_reverse(const MWBezierElement *es,size_t n,MWBezierEmit emit,void *ctx){
    if(!emit||(!es&&n))return false;
    for(size_t a=0;a<n;){
        if(es[a].type!=MWBezierMove)return false;
        size_t z=a+1;
        while(z<n&&es[z].type!=MWBezierMove&&es[z].type!=MWBezierClose){
            if(es[z].type<MWBezierLine||es[z].type>MWBezierCubic)return false;
            z++;
        }
        bool closed=z<n&&es[z].type==MWBezierClose;
        unsigned lastCount=mw_bezier_stored_count(es[z-1].type);
        MWBezierPoint head=es[z-1].p[lastCount-1];
        if(!emit(ctx,MWBezierMove,&head,1))return false;
        for(size_t j=z-1;j>a;j--){
            const MWBezierElement *e=es+j,*prev=e-1;
            unsigned pn=mw_bezier_stored_count(prev->type),k=mw_bezier_stored_count(e->type);
            MWBezierPoint points[3];for(unsigned u=0;u+1<k;u++)points[u]=e->p[k-2-u];
            points[k-1]=prev->p[pn-1];
            if(!emit(ctx,e->type,points,k))return false;
        }
        if(closed&&!emit(ctx,MWBezierClose,NULL,0))return false;
        a=z+(closed?1:0);
    }
    return true;
}
