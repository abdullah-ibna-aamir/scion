/* Checked ordinary UTF-16 annotation coordinates. NSNotFound is an unmatched
 * capture marker and must never become a position through offset arithmetic. */
#ifndef SCION_TEXTCHECKINGRANGE_H
#define SCION_TEXTCHECKINGRANGE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef struct { size_t location,length; } MWCheckingRange;
static inline bool mw_checking_range_valid(MWCheckingRange r,size_t notFound,bool allowMissing) {
    if(r.location==notFound)return allowMissing && r.length==0;
    return r.location < notFound && r.length <= notFound-r.location;
}
static inline bool mw_checking_shift(MWCheckingRange r,ptrdiff_t offset,size_t notFound,
                                     bool allowMissing,MWCheckingRange *out) {
    if(!out || !mw_checking_range_valid(r,notFound,allowMissing))return false;
    if(r.location==notFound){*out=r;return true;}
    size_t loc;
    if(offset<0) {
        // offset may be PTRDIFF_MIN: avoid signed negation overflow.
        size_t delta=(size_t)(-(offset+1))+1;
        if(delta>r.location)return false;
        loc=r.location-delta;
    } else {
        size_t delta=(size_t)offset;
        if (delta>=notFound-r.location) return false;
        loc=r.location+delta;
    }
    MWCheckingRange shifted={loc,r.length};
    if(!mw_checking_range_valid(shifted,notFound,false))return false;
    *out=shifted;
    return true;
}
#endif
