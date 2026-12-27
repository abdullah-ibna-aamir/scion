# CGPathIsRect

The public rectangle predicate recognizes a single finite positive-area
axis-aligned rectangular perimeter. Both winding orders, starting along
an edge, collinear subdivisions, exact transformed rectangles and
geometric closure are supported. A single closed path must trace each
side once in order. Curves, additional subpaths, rotated/sheared
non-axis-aligned polygons, diagonal/interior segments, backtracking,
repeated perimeters, open or degenerate outlines fail. No bounding-box
approximation is used to decide rectangle identity.

The implementation tests exact stored coordinates (no approximate
epsilon for near-rectangles). If a transform introduces floating-point
residuals, the stored path might not be exactly axis aligned. An explicit
return to the start counts as a geometric closed outline. These edge
policies and degenerate behavior are not macOS reference-test claims.
The output rectangle is written only on success, and a null output
pointer is valid for a predicate-only query.

The synthetic public fixture uses paths created from rectangles,
manual paths, exact affine transforms, curves, open/multiple paths,
failure output sentinels and unchanged input paths. Expected marker:
    PASS cg-path-is-rect: rectangles, transforms, closed perimeters and rejection
Expected exit 0.

Independent host oracle checks 24 permutations of rectangle corners,
including both traversal directions (8 accepted, 16 rejected), extra
edge points, explicit closure and invalid outlines through the exact
geometry helper:
    cc -std=c11 -O2 -Wall -Wextra -Werror -pedantic tests/host/cg_path_rect.c -lm -o cg-path-rect
    ./cg-path-rect

Reference:
https://developer.apple.com/documentation/coregraphics/cgpath/isrect(_:)
