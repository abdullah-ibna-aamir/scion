/* Ordinary NSTableColumn programmatic width state. Bounds remain ordered,
 * and invalid non-finite requests leave the last valid state alone. */
#ifndef SCION_TABLE_COLUMN_WIDTH_H
#define SCION_TABLE_COLUMN_WIDTH_H
#include <math.h>
typedef struct { double min, max, width; } MWTableColumnWidths;
static inline double mw_column_width_clamp(MWTableColumnWidths s, double w) {
    if (!isfinite(w)) return s.width;
    return fmax(s.min,fmin(s.max,w));
}
static inline MWTableColumnWidths mw_column_set_width(MWTableColumnWidths s,double w) {
    s.width=mw_column_width_clamp(s,w);return s;
}
static inline MWTableColumnWidths mw_column_set_min(MWTableColumnWidths s,double v) {
    if(!isfinite(v))return s;
    s.min=fmax(0,v);
    if(s.max<s.min)s.max=s.min;
    return mw_column_set_width(s,s.width);
}
static inline MWTableColumnWidths mw_column_set_max(MWTableColumnWidths s,double v) {
    if(!isfinite(v))return s;
    s.max=fmax(0,v);
    if(s.min>s.max)s.min=s.max;
    return mw_column_set_width(s,s.width);
}
static inline MWTableColumnWidths mw_column_fit_header(MWTableColumnWidths s,double w) {
    if(!isfinite(w))return s;
    w=fmax(0,w);
    if(w<s.min)s.min=w;
    if(w>s.max)s.max=w;
    s.width=w;return s;
}
#endif
