/* Identity-preserving index maps for selection during ordinary column moves/removals. */
#ifndef SCION_TABLE_SELECTION_INDEX_H
#define SCION_TABLE_SELECTION_INDEX_H
#include <stddef.h>
static inline ptrdiff_t mw_table_index_after_remove(ptrdiff_t i, ptrdiff_t removed) {
    if (i==removed) return -1;
    return i>removed ? i-1 : i;
}
static inline ptrdiff_t mw_table_index_after_move(ptrdiff_t i,ptrdiff_t from,ptrdiff_t to) {
    if(i==from) return to;
    if(from<to && i>from && i<=to) return i-1;
    if(from>to && i>=to && i<from) return i+1;
    return i;
}
#endif
