/* Derived operations over the bytes of normal immutable data objects,
 * independent of which concrete NSData class supplies the contents. */
#ifndef SCION_FOUNDATION_DATACONTENT_H
#define SCION_FOUNDATION_DATACONTENT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
static inline bool mw_content_range(size_t total,size_t at,size_t length) {
    return at<=total&&length<=total-at;
}
static inline size_t mw_content_prefix(size_t total,size_t requested) {
    return total<requested?total:requested;
}
static inline bool mw_content_equal(const uint8_t *a,size_t na,const uint8_t *b,size_t nb) {
    if(na!=nb)return false;
    for(size_t i=0;i<na;i++)if(a[i]!=b[i])return false;
    return true;
}
/* Preserve the existing content hash for ordinary data and make equal
 * subclass-provided data hash identically. */
static inline size_t mw_content_hash(const uint8_t *a,size_t n) {
    size_t h=5381;
    for(size_t i=0;i<n&&i<80;i++)h=h*33+a[i];
    return h;
}
#endif
