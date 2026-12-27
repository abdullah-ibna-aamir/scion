#ifndef MW_CORETEXT_PARAGRAPH_SPACING_H
#define MW_CORETEXT_PARAGRAPH_SPACING_H
#include <math.h>
/* Ordinary same-paragraph leading. Negative adjustment may reduce existing
 * leading, bounded by a nonnegative minimum and the explicit maximum. The
 * paragraph boundary uses paragraph spacing, not these interline limits. */
static inline double mw_ct_paragraph_gap(double leading,double legacy,double adjustment,
                                          double minimum,double maximum,int paragraphEnd,
                                          double paragraph) {
    if (paragraphEnd) return leading+paragraph;
    return fmin(maximum,fmax(minimum,leading+legacy+adjustment));
}
#endif
