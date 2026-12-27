/* Identity-preserving index maps for selection during ordinary row/column mutations. */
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
/* Insertion indexes are final positions; apply in ascending order.
   Removal indexes refer to old positions; apply in descending order. */
static inline ptrdiff_t mw_table_index_after_insert(ptrdiff_t i, ptrdiff_t inserted) {
    return i >= 0 && i >= inserted ? i + 1 : i;
}
static inline ptrdiff_t mw_table_index_after_remove_count(ptrdiff_t i, ptrdiff_t before, int removed) {
    return i < 0 || removed ? -1 : i-before;
}
#endif
