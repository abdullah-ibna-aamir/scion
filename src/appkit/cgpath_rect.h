/* Geometry-only recognition of a single closed polygonal perimeter.
 * Caller supplies the ordered stored vertices (no curves or subpaths).
 * The output is assigned only if the path describes a finite rectangle. */
#ifndef SCION_CGPATH_RECT_H
#define SCION_CGPATH_RECT_H
#include <math.h>
#include <stdbool.h>
#include <stddef.h>

typedef struct { double x,y; } MWPathRectPoint;
typedef struct { double x,y,w,h; } MWPathRect;
typedef MWPathRectPoint (*MWPathRectVertex)(const void *, size_t);
static inline bool mw_rect_same_point(MWPathRectPoint a, MWPathRectPoint b) {
    return a.x==b.x && a.y==b.y;
}
static inline bool mw_path_rect(const void *points, size_t count, bool closed,
                                MWPathRectVertex at, MWPathRect *out) {
    if (count<4 || !at) return false;
    MWPathRectPoint first=at(points,0), last=at(points,count-1);
    if (!closed && !mw_rect_same_point(first,last)) return false;
    if (!isfinite(first.x) || !isfinite(first.y)) return false;
    double x0=first.x,y0=first.y,x1=first.x,y1=first.y;
    for (size_t j=1;j<count;j++) {
        MWPathRectPoint p=at(points,j);
        if(!isfinite(p.x)||!isfinite(p.y))return false;
        x0=fmin(x0,p.x);y0=fmin(y0,p.y);x1=fmax(x1,p.x);y1=fmax(y1,p.y);
    }
    double w=x1-x0,h=y1-y0;
    if (!(w>0&&h>0) || !isfinite(w) || !isfinite(h)) return false;

    /* A true rectangle traces every edge once, in one direction, in the
     * cyclic order bottom/right/top/left or its reverse. Collinear
     * subdivisions and an initial vertex along an edge are fine. Ignore
     * zero-length steps, but reject backtracking and a repeated perimeter. */
    int first_side=-1,prev=-1,orientation=0;
    unsigned changes=0,visited=0;
    for(size_t j=0;j<count;j++) {
        MWPathRectPoint a=at(points,j), b=j+1<count?at(points,j+1):first;
        if(mw_rect_same_point(a,b))continue;
        int side,dir;
        if(a.y==b.y && a.y==y0) { side=0;dir=b.x>a.x?1:-1; }
        else if(a.x==b.x && a.x==x1) { side=1;dir=b.y>a.y?1:-1; }
        else if(a.y==b.y && a.y==y1) { side=2;dir=b.x<a.x?1:-1; }
        else if(a.x==b.x && a.x==x0) { side=3;dir=b.y<a.y?1:-1; }
        else return false;
        if(!orientation)orientation=dir;
        if(dir!=orientation)return false;
        if(first_side<0)first_side=side;
        if(prev>=0 && prev!=side) {
            if((prev+orientation+4)%4!=side)return false;
            ++changes;
        }
        prev=side;visited|=1u<<side;
    }
    if(prev!=first_side) {
        if((prev+orientation+4)%4!=first_side)return false;
        ++changes;
    }
    if(visited!=15 || changes!=4)return false;
    if(out)*out=(MWPathRect){x0,y0,w,h};
    return true;
}
#endif
