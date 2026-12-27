/* Ordinary immutable hierarchical index values, not a view or runtime API. */
#ifndef MW_INDEXPATHMODEL_H
#define MW_INDEXPATHMODEL_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
static inline bool mw_path_storage(size_t count,size_t *bytes) {
    if(count>SIZE_MAX/sizeof(size_t))return false;
    *bytes=count*sizeof(size_t);return true;
}
static inline bool mw_path_valid_range(size_t total,size_t start,size_t count) {
    return start<=total&&count<=total-start;
}
typedef size_t (*MWPathIndexAt)(void*,size_t);
static inline int mw_path_order(const size_t *a,size_t na,size_t nb,MWPathIndexAt at,void *context) {
    size_t common=na<nb?na:nb;
    for(size_t i=0;i<common;++i){
        size_t b=at(context,i);
        if(a[i]!=b)return a[i]<b?-1:1;
    }
    return na==nb?0:na<nb?-1:1;
}
#endif
