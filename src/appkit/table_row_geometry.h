/* Ordinary constant-height NSTableView row intervals. Keep row endpoints
 * consistent with rectOfRow's index * stride and measured row size, rather
 * than subtracting an arbitrary tolerance from rectangle endpoints. */
#ifndef SCION_TABLE_ROW_GEOMETRY_H
#define SCION_TABLE_ROW_GEOMETRY_H
#include <stddef.h>

typedef struct { size_t location, length; } MWTableRowRange;

static inline size_t mw_table_first_end_after(size_t count, double stride, double y) {
    size_t lo=0, hi=count;
    while (lo<hi) {
        size_t i=lo+(hi-lo)/2;
        if ((double)i*stride+stride>y) hi=i; else lo=i+1;
    }
    return lo;
}
static inline size_t mw_table_first_start_at_or_after(size_t count, double stride, double y) {
    size_t lo=0, hi=count;
    while (lo<hi) {
        size_t i=lo+(hi-lo)/2;
        if ((double)i*stride>=y) hi=i; else lo=i+1;
    }
    return lo;
}
static inline MWTableRowRange mw_table_fixed_rows(size_t count, double stride, double y0, double y1) {
    if (!(stride>0) || !(y1>y0)) return (MWTableRowRange){0,0};
    size_t first=mw_table_first_end_after(count,stride,y0);
    size_t after=mw_table_first_start_at_or_after(count,stride,y1);
    return first<after ? (MWTableRowRange){first,after-first} : (MWTableRowRange){0,0};
}
#endif
