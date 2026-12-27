/* Ordinary child-key allocation for an in-memory document package.
 * Preferred key is slot 0; a numbered prefix supplies subsequent keys.
 * For count existing keys, count+1 candidates guarantee a free key. */
#ifndef SCION_WRAPPERKEYS_H
#define SCION_WRAPPERKEYS_H
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
typedef bool (*MWWrapperOccupied)(void *context,size_t candidate);
static inline size_t mw_wrapper_first_free(size_t count,MWWrapperOccupied occupied,void *context){
    if(!occupied||count==SIZE_MAX)return SIZE_MAX;
    for(size_t k=0;k<=count;++k)if(!occupied(context,k))return k;
    return SIZE_MAX;
}
#endif
