/* Live interval left to search after a nonempty text match is replaced.
 * Forward search excludes new replacement text; backward search keeps
 * only the untouched original prefix. */
#ifndef SCION_FOUNDATION_REPLACEWINDOW_H
#define SCION_FOUNDATION_REPLACEWINDOW_H
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
typedef struct { size_t low, high; } MWReplaceWindow;
static inline bool mw_replace_advance(MWReplaceWindow current, size_t location,
                                       size_t removed, size_t inserted,
                                       bool backwards, MWReplaceWindow *next) {
    if (current.low > current.high || location < current.low ||
        location > current.high || !removed || removed > current.high-location)
        return false;
    if (backwards) {
        *next = (MWReplaceWindow){current.low, location};
        return true;
    }
    if (inserted > SIZE_MAX-(current.high-removed)) return false;
    *next = (MWReplaceWindow){location+inserted,current.high-removed+inserted};
    return true;
}
#endif
