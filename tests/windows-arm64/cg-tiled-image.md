# CGContextDrawTiledImage regression

The API repeats a bitmap throughout the current clip, using the supplied
rectangle's origin and size in user space. The existing CTM therefore
changes the pattern's position, scale and orientation. This implementation
uses a periodic software sampler, current clipping and compositing rather
than looping over tiles, so work scales with the visible destination.
It preserves the current path and graphics settings.

The isolated public C fixture uses only synthetic pixels. An independent
integer-grid model checks colors and orientation, translated tile origin
including negative phase, clip boundaries, scaled and rotated CTM, global
opacity, fractional clip coverage, empty dimensions and singular CTM.
The filtering cases verify image interpolation, periodic seam blending
and CGContext interpolation quality None. The fixture's expected marker is
PASS cg-tiled-image, exit 0.

The same production periodic sampler also has a standalone C host check:
    cc -std=c11 -O2 -Wall -Wextra -Werror -pedantic tests/host/cg_bitmap_tiling.c -lm -o cg-bitmap-tiling
    ./cg-bitmap-tiling

The host sampler cannot validate guest object ownership or full
CGContext drawing. Native execution requires a separately verified
disposable runtime with this framework revision.

The implementation supports finite positive tile sizes, ordinary
invertible affine transforms and existing supported software bitmap
formats. Singular transforms and empty/unsupported inputs draw nothing.
The existing nearest/bilinear policy is unchanged except for periodic
sampling; higher quality kernels and exact macOS seam/pixel behavior
are not claimed.

References:
- https://developer.apple.com/documentation/coregraphics/cgcontextdrawtiledimage
- https://developer.apple.com/documentation/coregraphics/cgcontext/draw(_:in:bytiling:)
