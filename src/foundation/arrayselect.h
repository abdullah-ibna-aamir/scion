/* Indexed array selection in comparator-independent index order. An optional
 * selector jumps between sparse indexes; a visitor returns both predicate
 * match and stop. Keep that pair independent so a matching stop item is
 * included in results. No assumptions about array or index-set storage. */
#ifndef SCION_FOUNDATION_ARRAYSELECT_H
#define SCION_FOUNDATION_ARRAYSELECT_H
#include <stddef.h>
#include <stdbool.h>
#define MW_ARRAY_SELECT_DONE ((size_t)-1)
typedef struct { bool match, stop; } MWArrayDecision;
typedef size_t (*mw_array_pick)(void *, size_t candidate, bool reverse);
typedef MWArrayDecision (*mw_array_evaluate)(void *, size_t index);
typedef void (*mw_array_match)(void *, size_t index);
static inline size_t mw_array_select(void *context, size_t count, bool reverse,
                                    bool firstOnly, mw_array_pick select,
                                    mw_array_evaluate evaluate, mw_array_match collect) {
    if (!count) return MW_ARRAY_SELECT_DONE;
    size_t candidate = reverse ? count - 1 : 0;
    while (candidate < count) {
        size_t i = select ? select(context, candidate, reverse) : candidate;
        if (i >= count) break;
        MWArrayDecision d = evaluate(context, i);
        if (d.match) {
            if (firstOnly) return i;
            if (collect) collect(context, i);
        }
        if (d.stop || (reverse && i == 0)) break;
        candidate = reverse ? i - 1 : i + 1;
    }
    return MW_ARRAY_SELECT_DONE;
}
#endif
