/* Construct a stable permutation for selected original indexes moved as
 * a block to an index in the remaining collection. No object assumptions. */
#ifndef SCION_FOUNDATION_ORDEREDMOVE_H
#define SCION_FOUNDATION_ORDEREDMOVE_H
#include <stdbool.h>
#include <stddef.h>
static inline bool mw_ordered_move(size_t count, const size_t *selected,
                                   size_t selected_count, size_t dest, size_t *out) {
    if (selected_count>count || dest>count-selected_count ||
        (selected_count&&!selected) || (count&&!out)) return false;
    for (size_t k=0;k<selected_count;++k)
        if(selected[k]>=count || (k&&selected[k]<=selected[k-1]))return false;
    // Reserve the block in the post-removal order, then fill all remaining
    // slots in original order. Every original index appears exactly once.
    for(size_t k=0;k<selected_count;++k)out[dest+k]=selected[k];
    size_t s=0,r=0;
    for(size_t i=0;i<count;++i) {
        if(s<selected_count && i==selected[s]){++s;continue;}
        out[r<dest?r:r+selected_count]=i;
        ++r;
    }
    return true;
}
#endif
