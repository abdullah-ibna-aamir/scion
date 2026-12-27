/* Ordinary elapsed fixed-unit formatting, independent of timers/calendars.
 * Four units ordered day -> hour -> minute -> second. */
#ifndef SCION_DURATIONFORMAT_MODEL_H
#define SCION_DURATIONFORMAT_MODEL_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef struct { unsigned unit; uint64_t amount; } MWDurationPart;
typedef struct { MWDurationPart parts[4]; unsigned count; bool negative; } MWDuration;
enum { MWDurationDefault=1, MWDurationDropLeading=2, MWDurationDropMiddle=4,
       MWDurationDropTrailing=8, MWDurationPad=1u<<16 };
static const uint64_t mw_duration_seconds[4]={86400,3600,60,1};
static inline bool mw_duration_parts(double interval,unsigned mask,unsigned behavior,bool positional,
                                     unsigned maxCount,MWDuration *out) {
    if(!out||!__builtin_isfinite(interval)||__builtin_fabs(interval)>=0x1p63||!(mask&15))return false;
    uint64_t remaining=(uint64_t)__builtin_fabs(interval), whole=remaining;
    MWDurationPart all[4];unsigned n=0;
    for(unsigned i=0;i<4;++i)if(mask&(1u<<i)){
        uint64_t v=remaining/mw_duration_seconds[i];
        remaining%=mw_duration_seconds[i];all[n++]=(MWDurationPart){i,v};
    }
    if(behavior&MWDurationDefault)behavior=(behavior&~MWDurationDefault) |
        (positional?MWDurationDropLeading:MWDurationDropLeading|MWDurationDropMiddle|MWDurationDropTrailing);
    unsigned first=0,last=n;
    if(behavior&MWDurationDropLeading)while(first<last&&!all[first].amount)++first;
    if(behavior&MWDurationDropTrailing)while(last>first&&!all[last-1].amount)--last;
    out->count=0;out->negative=interval<0&&whole!=0;
    for(unsigned k=first;k<last;++k){
        if((behavior&MWDurationDropMiddle)&&k>0&&k+1<n&&!all[k].amount)continue;
        if(maxCount&&out->count==maxCount)break;
        out->parts[out->count++]=all[k];
    }
    if(!out->count) {out->parts[0]=all[n-1];out->count=1;}
    return true;
}
#endif
