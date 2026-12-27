/* UTF-16 line/paragraph ranges. Keep the accessor abstract: NSString
 * subclasses need not have contiguous UTF-16 storage. */
#ifndef SCION_FOUNDATION_TEXTBOUNDS_H
#define SCION_FOUNDATION_TEXTBOUNDS_H
#include <stddef.h>
typedef unsigned short (*mw_text_unit_fn)(const void *, size_t);

static inline int mw_text_boundary(unsigned short c, int paragraph) {
    return c == '\r' || c == '\n' || c == 0x2029 ||
           (!paragraph && (c == 0x85 || c == 0x2028));
}

/* An insertion point directly before the LF of a CRLF belongs to the
 * preceding line. An insertion point at EOF belongs to the final (possibly
 * empty) line. For a nonempty range, the last included unit selects the end. */
static inline int mw_text_bounds(const void *ctx, mw_text_unit_fn unit,
                                 size_t n, size_t loc, size_t len, int paragraph,
                                 size_t *start, size_t *end, size_t *contents_end) {
    if (loc > n || len > n - loc) return 0;
    if (start) {
        size_t a = loc;
        if (a > 0 && a < n && unit(ctx, a) == '\n' && unit(ctx, a - 1) == '\r') --a;
        while (a > 0 && !mw_text_boundary(unit(ctx, a - 1), paragraph)) --a;
        *start = a;
    }
    if (end || contents_end) {
        size_t b = len ? loc + (len - 1) : loc;
        if (b > 0 && b < n && unit(ctx, b) == '\n' && unit(ctx, b - 1) == '\r') --b;
        while (b < n && !mw_text_boundary(unit(ctx, b), paragraph)) ++b;
        if (contents_end) *contents_end = b;
        if (end) {
            size_t e = b;
            if (e < n) {
                ++e;
                if (e < n && unit(ctx, b) == '\r' && unit(ctx, e) == '\n') ++e;
            }
            *end = e;
        }
    }
    return 1;
}
#endif
