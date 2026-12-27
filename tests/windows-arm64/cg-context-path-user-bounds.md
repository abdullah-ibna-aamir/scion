# CGContextGetPathBoundingBox

The documented current-user-space bounding box includes the actual path
control points. The previous implementation transformed the device
bounding rectangle back to user space, exaggerating extents under
shear or rotation. The repaired implementation transforms each stored
point by the inverse current CTM and accumulates its bounds. It neither
consumes nor mutates the path. Empty paths return CGRectNull. Singular
and non-finite transform behavior remains outside the ordinary contract.

The distinct bitmap-context model fixture checks quadratic and cubic
control bounds, inverse shear, changed CTM after path construction,
restored graphics state, unchanged current paths, translation, empty
and single-point geometry. Expected exit 0:
PASS cg-context-path-user-bounds: actual transformed control points and current CTM

The standalone strict C host fixture checks the exact scalar control
bound helper against independent affine/triangle/point expectations:
    cc -std=c11 -O2 -Wall -Wextra -Werror -pedantic tests/host/cg_control_bounds.c -lm -o cg-control-bounds
    ./cg-control-bounds

This scalar result is not guest execution or native runtime evidence.

Reference:
https://developer.apple.com/documentation/coregraphics/cgcontext/boundingboxofpath
