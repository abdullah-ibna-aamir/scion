/* Advance the unvisited window after a callback has edited only its
 * delivered range. Forward offsets follow the unchanged suffix; reverse
 * offsets follow the unchanged prefix. No dependence on attribute storage. */
#ifndef SCION_FOUNDATION_ATTRIBUTEENUM_H
#define SCION_FOUNDATION_ATTRIBUTEENUM_H
#include <stddef.h>
#include <stdbool.h>
typedef struct { size_t low, high; } MWAttributeWindow;
static inline bool mw_attribute_advance(MWAttributeWindow before, size_t start,
                                      size_t end, size_t oldLength,
                                      size_t newLength, bool reverse,
                                      MWAttributeWindow *out) {
    if (before.low > before.high || before.high > oldLength ||
        start < before.low || end > before.high || start >= end ||
        (reverse ? end != before.high : start != before.low)) return false;
    if (newLength < oldLength - (end - start)) return false;
    if (reverse) {
        *out = (MWAttributeWindow){before.low, start};
    } else {
        *out = (MWAttributeWindow){newLength - (oldLength - end),
                                   newLength - (oldLength - before.high)};
    }
    return true;
}
#endif
