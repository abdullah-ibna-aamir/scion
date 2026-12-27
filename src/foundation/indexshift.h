/* Range-level selection shifting. The normalized input spans are sorted and
 * disjoint. Inserting a gap or deleting it and moving the suffix takes one
 * pass over spans, not one operation per selected item. */
#ifndef SCION_FOUNDATION_INDEXSHIFT_H
#define SCION_FOUNDATION_INDEXSHIFT_H
#include <stddef.h>
#include <stdbool.h>
#ifdef __OBJC__
typedef NSRange MWIndexShiftSpan;
#else
typedef struct { size_t location, length; } MWIndexShiftSpan;
#endif

static inline bool mw_index_append_span(MWIndexShiftSpan *out, size_t capacity,
                                         size_t *n, size_t lo, size_t hi) {
    if (lo >= hi) return true;
    if (*n && out[*n-1].location + out[*n-1].length >= lo) {
        MWIndexShiftSpan *last = &out[*n-1];
        if (hi > last->location + last->length) last->length = hi - last->location;
        return true;
    }
    if (*n == capacity) return false;
    out[(*n)++] = (MWIndexShiftSpan){lo, hi-lo};
    return true;
}

/* limit is the exclusive valid-index endpoint (NSNotFound). A negative
 * delta removes the preceding gap, then shifts the suffix left. Portions
 * that would fall below zero disappear. Reject unrepresentable positive
 * moves instead of introducing invalid indexes or signed overflow. */
static inline bool mw_index_shift_ranges(const MWIndexShiftSpan *in, size_t n,
                                          MWIndexShiftSpan *out, size_t capacity,
                                          size_t limit, size_t start,
                                          ptrdiff_t delta, size_t *written) {
    if (start > limit) return false;
    size_t k = 0;
    const bool left = delta < 0;
    const size_t distance = left ? (size_t)(-(delta + 1)) + 1 : (size_t)delta;
    const size_t keep_end = left && distance > start ? 0 : left ? start-distance : start;
    const size_t move_start = left && distance > start ? distance : start;
    for (size_t i = 0; i < n; ++i) {
        const size_t lo = in[i].location;
        if (lo > limit || in[i].length > limit-lo) return false;
        const size_t hi = lo + in[i].length;
        const size_t prefix_end = hi < keep_end ? hi : keep_end;
        if (!mw_index_append_span(out, capacity, &k, lo, prefix_end)) return false;
        const size_t suffix_lo = lo > move_start ? lo : move_start;
        if (suffix_lo >= hi) continue;
        if (!left && distance > limit-hi) return false;
        const size_t a = left ? suffix_lo-distance : suffix_lo+distance;
        const size_t b = left ? hi-distance : hi+distance;
        if (!mw_index_append_span(out, capacity, &k, a, b)) return false;
    }
    *written = k;
    return true;
}
#endif
