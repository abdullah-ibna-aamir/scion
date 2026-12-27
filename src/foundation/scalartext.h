/* Ordinary Unicode character-set operations over bounded UTF16 spans.
 * A valid surrogate pair is one scalar and two UTF16 units. A cut or
 * unmatched surrogate is processed as its individual code unit. */
#ifndef SCION_FOUNDATION_SCALARTEXT_H
#define SCION_FOUNDATION_SCALARTEXT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef uint16_t (*MWScalarRead)(void *,size_t);
typedef bool (*MWScalarMember)(void *,uint32_t);
typedef void (*MWScalarEmit)(void *,size_t,size_t);
typedef struct {void *text;MWScalarRead read;void *set;MWScalarMember member;} MWScalarView;
typedef struct {size_t location,length;uint32_t scalar;} MWScalarSpan;
static inline bool mw_scalar_high(uint16_t c){return c>=0xd800&&c<=0xdbff;}
static inline bool mw_scalar_low(uint16_t c){return c>=0xdc00&&c<=0xdfff;}
static inline MWScalarSpan mw_scalar_next(MWScalarView v,size_t lo,size_t hi,bool reverse) {
    if(lo>=hi)return (MWScalarSpan){SIZE_MAX,0,0};
    size_t i=reverse?hi-1:lo;
    uint16_t c=v.read(v.text,i);
    if(!reverse&&mw_scalar_high(c)&&hi-i>1) {
        uint16_t d=v.read(v.text,i+1);
        if(mw_scalar_low(d))return (MWScalarSpan){i,2,0x10000u+((uint32_t)(c-0xd800)<<10)+(d-0xdc00)};
    } else if(reverse&&mw_scalar_low(c)&&i>lo) {
        uint16_t d=v.read(v.text,i-1);
        if(mw_scalar_high(d))return (MWScalarSpan){i-1,2,0x10000u+((uint32_t)(d-0xd800)<<10)+(c-0xdc00)};
    }
    return (MWScalarSpan){i,1,c};
}
static inline MWScalarSpan mw_scalar_find(MWScalarView v,size_t lo,size_t hi,bool reverse,bool anchored) {
    while(lo<hi) {
        MWScalarSpan s=mw_scalar_next(v,lo,hi,reverse);
        if(v.member(v.set,s.scalar))return s;
        if(anchored)break;
        if(reverse)hi=s.location;else lo=s.location+s.length;
    }
    return (MWScalarSpan){SIZE_MAX,0,0};
}
static inline MWScalarSpan mw_scalar_trim(MWScalarView v,size_t lo,size_t hi) {
    while(lo<hi) {
        MWScalarSpan s=mw_scalar_next(v,lo,hi,false);
        if(!v.member(v.set,s.scalar))break;
        lo+=s.length;
    }
    while(lo<hi) {
        MWScalarSpan s=mw_scalar_next(v,lo,hi,true);
        if(!v.member(v.set,s.scalar))break;
        hi=s.location;
    }
    return (MWScalarSpan){lo,hi-lo,0};
}
static inline void mw_scalar_split(MWScalarView v,size_t lo,size_t hi,void *out,MWScalarEmit emit) {
    size_t from=lo;
    while(lo<hi) {
        MWScalarSpan s=mw_scalar_next(v,lo,hi,false);
        lo+=s.length;
        if(v.member(v.set,s.scalar)){emit(out,from,s.location-from);from=lo;}
    }
    emit(out,from,hi-from);
}
#endif
