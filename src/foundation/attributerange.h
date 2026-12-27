/* Public style-range queries use a bounded run walk, independent of the
 * backing run representation.  Adjacent primitive runs can share a value. */
#ifndef SCION_ATTRIBUTERANGE_H
#define SCION_ATTRIBUTERANGE_H
#include <stdbool.h>
#include <stddef.h>
typedef struct { size_t location, length; } MWAttrRange;
typedef bool (*MWAttrMatch)(void *context, size_t index, MWAttrRange *run);
static inline bool mw_attr_range_valid(size_t length, size_t index, MWAttrRange limit) {
    return index < length && limit.location <= length && limit.length <= length - limit.location;
}
static inline bool mw_attr_run_valid(size_t length, size_t index, MWAttrRange run) {
    return run.location <= index && index - run.location < run.length &&
           run.location <= length && run.length <= length - run.location;
}
static inline bool mw_attr_bounded(size_t length, size_t index, MWAttrRange limit,
                                   MWAttrRange run, MWAttrMatch matches, void *context,
                                   MWAttrRange *result) {
    if (!mw_attr_range_valid(length,index,limit) || !mw_attr_run_valid(length,index,run)) return false;
    size_t lo=run.location, hi=run.location+run.length, end=limit.location+limit.length;
    /* Only visit neighbors that could contribute to the clipped span. */
    if (limit.length) {
        while (lo > limit.location) {
            MWAttrRange next={0,0};
            bool same=matches(context,lo-1,&next);
            if (!mw_attr_run_valid(length,lo-1,next)) return false;
            if (!same) break;
            lo=next.location;
        }
        while (hi < end) {
            MWAttrRange next={0,0};
            bool same=matches(context,hi,&next);
            if (!mw_attr_run_valid(length,hi,next)) return false;
            if (!same) break;
            hi=next.location+next.length;
        }
    }
    if (lo < limit.location) lo=limit.location;
    if (hi > end) hi=end;
    *result=lo < hi ? (MWAttrRange){lo,hi-lo} : (MWAttrRange){0,0};
    return true;
}
#endif
