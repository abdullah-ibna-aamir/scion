/* Pure public text-range and repeating-tab geometry shared with the host reference. */
#pragma once
#include <stdbool.h>
#include <math.h>
#include <stddef.h>

static inline bool mw_ct_typesetter_slice(long count, long start, long requested, long *length) {
    if (count < 0 || start < 0 || start > count || requested < 0 || requested > count - start)
        return false;
    *length = requested ? requested : count - start;
    return true;
}
static inline double mw_ct_repeating_tab_advance(double position, double interval) {
    return (floor(position / interval) + 1) * interval - position;
}
