/* Bounds of actual path points, including Bézier controls, in the
 * requested coordinate space. A transformed bounding rectangle is
 * generally larger than the bounding rectangle of transformed points. */
#ifndef SCION_CGCONTROLBOUNDS_H
#define SCION_CGCONTROLBOUNDS_H
#include <math.h>
typedef struct { double a,b,c,d,tx,ty; } MWControlAffine;
typedef struct { double x0,y0,x1,y1; } MWControlBounds;
static inline MWControlBounds mw_control_bounds_start(void) {
    return (MWControlBounds){INFINITY,INFINITY,-INFINITY,-INFINITY};
}
static inline void mw_control_bounds_add(MWControlBounds *b, double x, double y,
                                         const MWControlAffine *t) {
    if(t) {
        double nextx=x*t->a+y*t->c+t->tx;
        y=x*t->b+y*t->d+t->ty;
        x=nextx;
    }
    b->x0=fmin(b->x0,x);b->x1=fmax(b->x1,x);
    b->y0=fmin(b->y0,y);b->y1=fmax(b->y1,y);
}
#endif
