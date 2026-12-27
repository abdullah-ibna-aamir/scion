/* Ordinary LTR grid major-axis geometry: visible row/column content lengths,
 * additive padding and a single spacing between each pair of visible lines. */
#ifndef SCION_GRID_LINE_LAYOUT_H
#define SCION_GRID_LINE_LAYOUT_H
#include <stdbool.h>
#include <stddef.h>
#include <math.h>
typedef struct { double size, before, after; bool hidden; } MWGridLine;
typedef struct { double start,size; } MWGridLinePlacement;
static inline double mw_grid_line_layout(const MWGridLine *lines,size_t count,double spacing,MWGridLinePlacement *positions) {
    double cursor=0;bool prior=false;
    for(size_t i=0;i<count;i++) {
        MWGridLine l=lines[i];
        if(l.hidden) { if(positions)positions[i]=(MWGridLinePlacement){cursor,0}; continue; }
        if(prior)cursor+=spacing;
        cursor+=fmax(0,l.before);
        double size=fmax(0,l.size);
        if(positions)positions[i]=(MWGridLinePlacement){cursor,size};
        cursor+=size+fmax(0,l.after);prior=true;
    }
    return fmax(0,cursor);
}
#endif
