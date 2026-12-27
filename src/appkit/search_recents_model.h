/* Public NSSearchField maximum-recents bounds and newest-first retained count. */
#ifndef MW_SEARCH_RECENTS_MODEL_H
#define MW_SEARCH_RECENTS_MODEL_H
#include <stddef.h>
enum { MWSearchRecentsDefault = 10, MWSearchRecentsMax = 254 };
static inline long mw_search_recents_limit(long n) {
    return n < 0 ? MWSearchRecentsDefault : n > MWSearchRecentsMax ? MWSearchRecentsMax : n;
}
static inline size_t mw_search_recents_count(size_t count, long limit) {
    size_t maximum = (size_t)mw_search_recents_limit(limit);
    return count < maximum ? count : maximum;
}
#endif
