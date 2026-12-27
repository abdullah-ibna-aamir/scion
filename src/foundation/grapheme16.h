/* Ordinary default Unicode 16.0 extended grapheme boundaries (UAX #29).
 * The scanner consumes UTF-16 units at public string indices, preserving
 * valid surrogate pairs and treating unmatched halves as separate controls. */
#ifndef SCION_FOUNDATION_GRAPHEME16_H
#define SCION_FOUNDATION_GRAPHEME16_H
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
enum { MWGOther,MWGCR,MWGLF,MWGControl,MWGExtend,MWGRegional_Indicator,MWGPrepend,
       MWGSpacingMark,MWGL,MWGV,MWGT,MWGLV,MWGLVT,MWGZWJ };
enum { MWINone,MWIConsonant,MWILinker,MWIExtend };
typedef struct { uint32_t first,last; unsigned value; } MWGripRange;
#include "grapheme16_data.h"
#define MW_G_LOOKUP(table,c) mw_g_lookup(table,sizeof(table)/sizeof(table[0]),c)
static inline unsigned mw_g_lookup(const MWGripRange *r,size_t n,uint32_t c){
    size_t a=0,b=n;
    while(a<b){size_t m=a+(b-a)/2;if(c<r[m].first)b=m;else if(c>r[m].last)a=m+1;else return r[m].value;}
    return 0;
}
typedef uint16_t (*MWGripUnit)(const void *,size_t);
typedef struct { unsigned g,i;bool ep;size_t width; } MWGToken;
static inline MWGToken mw_g_token(const void *s,MWGripUnit unit,size_t n,size_t k){
    uint32_t c=unit(s,k);size_t width=1;
    if(c>=0xd800&&c<=0xdbff&&n-k>1){uint32_t d=unit(s,k+1);if(d>=0xdc00&&d<=0xdfff){c=0x10000+((c-0xd800)<<10)+(d-0xdc00);width=2;}}
    if(c>=0xd800&&c<=0xdfff)return (MWGToken){MWGControl,MWINone,false,1};
    return (MWGToken){MW_G_LOOKUP(mw_gcb_ranges,c),MW_G_LOOKUP(mw_incb_ranges,c),MW_G_LOOKUP(mw_ep_ranges,c)!=0,width};
}
static inline bool mw_g_control(unsigned x){return x==MWGCR||x==MWGLF||x==MWGControl;}
/* Start at a known cluster boundary. State summarizes only the left
 * context needed for the three nonlocal rules, GB9c, GB11 and GB12/13. */
static inline size_t mw_g_next(const void *s,MWGripUnit unit,size_t n,size_t start){
    if(start>=n)return n;
    MWGToken p=mw_g_token(s,unit,n,start);
    unsigned ri=p.g==MWGRegional_Indicator,indic=p.i==MWIConsonant?1:0;
    bool ep_extend=p.ep,zwj_after_ep=false;
    size_t k=start+p.width;
    while(k<n){
        MWGToken q=mw_g_token(s,unit,n,k);bool join=false;
        if(p.g==MWGCR&&q.g==MWGLF)join=true; /* GB3 */
        else if(mw_g_control(p.g)||mw_g_control(q.g))join=false; /* GB4/5 */
        else if(p.g==MWGL&&(q.g==MWGL||q.g==MWGV||q.g==MWGLV||q.g==MWGLVT))join=true;
        else if((p.g==MWGLV||p.g==MWGV)&&(q.g==MWGV||q.g==MWGT))join=true;
        else if((p.g==MWGLVT||p.g==MWGT)&&q.g==MWGT)join=true;
        else if(q.g==MWGExtend||q.g==MWGZWJ||q.g==MWGSpacingMark||p.g==MWGPrepend)join=true;
        else if(indic==2&&q.i==MWIConsonant)join=true;
        else if(p.g==MWGZWJ&&zwj_after_ep&&q.ep)join=true;
        else if(p.g==MWGRegional_Indicator&&q.g==MWGRegional_Indicator&&ri%2)join=true;
        if(!join)break;
        if(q.i==MWIConsonant)indic=1;
        else if(indic&&q.i==MWILinker)indic=2;
        else if(q.i!=MWIExtend)indic=0;
        zwj_after_ep=q.g==MWGZWJ&&ep_extend;
        if(q.ep)ep_extend=true;
        else if(q.g!=MWGExtend)ep_extend=false;
        ri=q.g==MWGRegional_Indicator?ri+1:0;
        p=q;k+=q.width;
    }
    return k;
}
typedef struct { size_t location,length; } MWGSpan;
static inline MWGSpan mw_g_containing(const void *s,MWGripUnit unit,size_t n,size_t i){
    if(i>=n)return (MWGSpan){n,0};
    for(size_t a=0;a<n;){
        size_t b=mw_g_next(s,unit,n,a);
        if(i<b)return (MWGSpan){a,b-a};
        a=b;
    }
    return (MWGSpan){n,0};
}
#endif
