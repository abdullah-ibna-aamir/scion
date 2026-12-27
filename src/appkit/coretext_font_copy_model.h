#ifndef MW_CORETEXT_FONT_COPY_MODEL_H
#define MW_CORETEXT_FONT_COPY_MODEL_H
#include <math.h>
#include <stdint.h>
/* The explicit size argument, not descriptor's optional size field,
 * controls the copy. A zero size keeps the original font's size. */
static inline double mw_ct_font_copy_size(double original,double requested) {
    return isfinite(requested)&&requested>0?requested:original;
}
/* Symbolic style selection specifies bold/italic/width, while ordinary
 * family identity characteristics not explicitly changed are retained. */
static inline uint32_t mw_ct_font_copy_traits(uint32_t original,uint32_t requested) {
    const uint32_t styles=(1u<<0)|(1u<<1)|(1u<<5)|(1u<<6);
    return (original&~styles)|requested;
}
#endif
