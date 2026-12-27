# Image interpolation and antialias state

Use only a disposable Scion runtime built with this patch and the public
synthetic fixture. All pixel input is synthetic. This does not use a display
or a real application.

The image's interpolation option controls whether sampling smooths source
pixels at non-unit scales. This implementation selects nearest when the
image opts out, or the context requests interpolation quality None; other
qualities use Scion's existing bilinear implementation. A copied or cropped
image preserves the option. The image's boundary coverage is separate
from filtering its source texels.

The CGContext antialias allow gate is a context property, not saved graphics
state. Both that property and the per-state should-antialias switch must be
enabled for path/image coverage. Save/restore only changes the latter.
The tests check actual partial versus full coverage in fills, strokes,
clips and a fractional image boundary.

Host test (independent of any guest frameworks):
    cc -std=c11 -O2 -Wall -Wextra -Werror -pedantic tests/host/cg_bitmap_sampling.c -lm -o cg-bitmap-sampling
    ./cg-bitmap-sampling

This exercises the exact scalar sampler and interpolation decision used by
Scion. It cannot prove Objective-C state ownership or the raster path.
The separately linked public guest regression exits zero with:
    PASS cg-image-antialias

References:
- [Apple CGImage interpolation property](https://developer.apple.com/documentation/coregraphics/cgimage/shouldinterpolate)
- [Apple CGContext interpolation quality](https://developer.apple.com/documentation/coregraphics/cgcontext/interpolationquality)
- [Apple allows-antialiasing contract](https://developer.apple.com/documentation/coregraphics/cgcontext/setallowsantialiasing(_:))
- [Apple should-antialiasing contract](https://developer.apple.com/documentation/coregraphics/cgcontext/setshouldantialias(_:))
