# CoreGraphics path geometry

This fixture uses synthetic in-memory paths and an 8×8 bitmap; it does not open
a graphical window. It uses the public CoreGraphics C interface and checks
curve extrema against known values, independent transformed path copies,
element equality, and CTM size-vector conversion. It requires AppKit.dylib
built from a revision containing these operations (CoreGraphics maps to AppKit
in this SDK). Using the unchanged older dylib does not test this patch.

The scalar math can also be checked without a Darwin or Windows host:

    cc -std=c11 -O2 -Wall -Wextra -Werror -pedantic tests/host/cg_curve_bounds.c -lm -o cg-curve-bounds
    ./cg-curve-bounds

That host check does not exercise Objective-C object creation, dynamic loading
or guest execution. Success from the guest fixture itself is exit 0 with:

    PASS cg-path-geometry: bounds, transformed copies, equality and CTM sizes
