/* Binary-data range search; used by NSData and its CFData bridge. */
#ifndef SCION_FOUNDATION_DATASEARCH_H
#define SCION_FOUNDATION_DATASEARCH_H
#include <stddef.h>
#include <stdbool.h>
#ifndef __OBJC__
#include <string.h>
#endif /* Objective-C build has memcmp from internal.h */
#define MW_DATA_NOT_FOUND ((size_t)-1)
/* Caller validates the search interval against the receiver's length. */
static inline size_t mw_data_find(const unsigned char *haystack,
                                  const unsigned char *needle, size_t needle_len,
                                  size_t start, size_t length,
                                  bool backwards, bool anchored) {
    if (!needle_len || needle_len > length) return MW_DATA_NOT_FOUND;
    size_t last = length - needle_len;
    size_t choices = anchored ? 1 : last + 1;
    for (size_t step = 0; step < choices; ++step) {
        size_t at = start + (backwards ? last - step : step);
        if (!memcmp(haystack + at, needle, needle_len)) return at;
    }
    return MW_DATA_NOT_FOUND;
}
#endif
