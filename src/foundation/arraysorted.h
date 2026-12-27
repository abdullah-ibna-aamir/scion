/* Sorted-range lookup over a caller-supplied comparison. The lower bound
 * locates the first equal (or first greater) item; the upper bound is used
 * for the last-equal option. No assumptions about NSArray's storage. */
#ifndef SCION_FOUNDATION_ARRAYSORTED_H
#define SCION_FOUNDATION_ARRAYSORTED_H
#include <stddef.h>
#include <stdbool.h>
#define MW_ARRAY_NO_INDEX ((size_t)-1)
typedef int (*mw_array_compare_at)(const void *context, size_t index);

/* Caller validates loc + length. Comparison is array item relative to key
 * under the same comparator that sorted the selected range. */
static inline size_t mw_array_sorted_search(const void *context,
                                           mw_array_compare_at compare,
                                           size_t loc, size_t length,
                                           bool last, bool insertion) {
    size_t lo = loc, hi = loc + length;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        int order = compare(context, mid);
        if (order < 0 || (order == 0 && last)) lo = mid + 1;
        else hi = mid;
    }
    if (insertion) return lo;
    if (last) {
        if (lo == loc) return MW_ARRAY_NO_INDEX;
        --lo;
    } else if (lo == loc + length) {
        return MW_ARRAY_NO_INDEX;
    }
    return compare(context, lo) == 0 ? lo : MW_ARRAY_NO_INDEX;
}
#endif
