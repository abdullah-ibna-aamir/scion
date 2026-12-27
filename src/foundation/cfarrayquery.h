/* Array equality queries over a validated original index range. The
 * caller supplies the array's represented equality predicate. */
#ifndef SCION_FOUNDATION_CFARRAYQUERY_H
#define SCION_FOUNDATION_CFARRAYQUERY_H
#include <stdbool.h>
#include <stddef.h>
#define MW_CFARRAY_NOT_FOUND ((size_t)-1)
typedef enum {MW_CFARRAY_FIRST, MW_CFARRAY_LAST, MW_CFARRAY_COUNT} MWCFArrayQuery;
typedef bool (*MWCFArrayMatch)(const void *context,size_t index);
static inline size_t mw_cfarray_query(const void *context,MWCFArrayMatch matches,
                                      size_t loc,size_t len,MWCFArrayQuery query) {
    size_t count=0;
    for(size_t k=0;k<len;++k) {
        size_t index=loc+(query==MW_CFARRAY_LAST?len-1-k:k);
        if(matches(context,index)) {
            if(query!=MW_CFARRAY_COUNT)return index;
            ++count;
        }
    }
    return query==MW_CFARRAY_COUNT?count:MW_CFARRAY_NOT_FOUND;
}
#endif
