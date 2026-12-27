/* Plan replacement against the old UTF-16 run layout, before text or
 * attributes change. Only intersected runs are rewritten. */
#ifndef SCION_FOUNDATION_ATTRIBUTEDSPLICE_H
#define SCION_FOUNDATION_ATTRIBUTEDSPLICE_H
#include <stddef.h>
#include <stdbool.h>
#define MW_ATTR_NO_RUN ((size_t)-1)
typedef size_t (*mw_attr_run_length)(const void *, size_t);
typedef struct {
    size_t first, after;  /* half-open interval of runs to replace */
    size_t prefix, suffix; /* parts of boundary runs that survive */
    size_t inherit;       /* original run supplying new attributes */
} MWAttributedSplice;

static inline bool mw_attr_splice(const void *source, mw_attr_run_length run_length,
                                  size_t nr, size_t n, size_t loc, size_t len,
                                  MWAttributedSplice *out) {
    if (loc > n || len > n - loc) return false;
    size_t stop = loc + len, pos = 0;
    size_t inherit = n ? (len ? loc : loc ? loc - 1 : 0) : MW_ATTR_NO_RUN;
    MWAttributedSplice plan = {nr, nr, 0, 0, MW_ATTR_NO_RUN};
    for (size_t k = 0; k < nr; ++k) {
        size_t length = run_length(source, k);
        if (!length || length > n - pos) return false;
        size_t end = pos + length;
        if (loc >= pos && loc < end) {
            plan.first = k;
            plan.prefix = loc - pos;
        }
        if (stop == pos) plan.after = k;
        else if (stop > pos && stop < end) {
            plan.after = k + 1;
            plan.suffix = end - stop;
        }
        if (inherit >= pos && inherit < end) plan.inherit = k;
        pos = end;
    }
    if (pos != n) return false;
    *out = plan;
    return true;
}
#endif
