/* Ordinary NSStackView equal/proportional sizing for the usable stacking
 * axis after edge insets and inter-view spacing. No cross-axis policy. */
#ifndef SCION_STACK_AXIS_LAYOUT_H
#define SCION_STACK_AXIS_LAYOUT_H
#include <stddef.h>
static inline double mw_stack_axis_size(double available, size_t count, double preferred, double total, int proportional) {
    if (!count || !(available>0)) return 0;
    if (proportional && total>0) return preferred>0 ? available*(preferred/total) : 0;
    return available/(double)count;
}
#endif
