/* Ordinary selected-row queries on sorted/coalesced index ranges.
 * The exclusive upper limit is NSNotFound, never itself a valid index. */
#ifndef SCION_FOUNDATION_INDEXWINDOW_H
#define SCION_FOUNDATION_INDEXWINDOW_H
#include <stdbool.h>
#include <stddef.h>
#ifdef MW_INDEX_WINDOW_RANGE
typedef MW_INDEX_WINDOW_RANGE MWIndexWindow;
#else
typedef struct {size_t location,length;} MWIndexWindow;
#endif
static inline bool mw_index_window_valid(MWIndexWindow r,size_t limit) {
    return r.location<=limit&&r.length<=limit-r.location;
}
static inline MWIndexWindow mw_index_window_clip(MWIndexWindow a,MWIndexWindow b) {
    size_t lo=a.location>b.location?a.location:b.location;
    size_t offA=lo-a.location,offB=lo-b.location;
    if(offA>=a.length||offB>=b.length)return (MWIndexWindow){lo,0};
    size_t lenA=a.length-offA,lenB=b.length-offB;
    return (MWIndexWindow){lo,lenA<lenB?lenA:lenB};
}
static inline size_t mw_index_window_count(const MWIndexWindow *ranges,size_t n,MWIndexWindow query) {
    size_t result=0;
    for(size_t i=0;i<n;++i)result+=mw_index_window_clip(ranges[i],query).length;
    return result;
}
static inline bool mw_index_window_intersects(const MWIndexWindow *ranges,size_t n,MWIndexWindow query) {
    for(size_t i=0;i<n;++i)if(mw_index_window_clip(ranges[i],query).length)return true;
    return false;
}
/* Copy ascending indexes reached by the bounded intersection; retain
 * the previous sparse continuation contract (start at the next selected
 * index, or at the original range end when exhausted). */
static inline size_t mw_index_window_get(const MWIndexWindow *ranges,size_t n,MWIndexWindow query,
                                        size_t capacity,size_t *out,MWIndexWindow *remaining) {
    size_t k=0,next=query.location+query.length,end=next;
    for(size_t i=0;i<n;++i) {
        MWIndexWindow chunk=mw_index_window_clip(ranges[i],query);
        if(!chunk.length)continue;
        size_t amount=chunk.length<capacity-k?chunk.length:capacity-k;
        for(size_t j=0;j<amount;++j)out[k++]=chunk.location+j;
        if(amount<chunk.length){next=chunk.location+amount;break;}
    }
    if(remaining)*remaining=(MWIndexWindow){next,end-next};
    return k;
}
#endif
