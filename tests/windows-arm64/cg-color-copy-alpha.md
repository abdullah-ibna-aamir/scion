# CoreGraphics immutable color copies and replacement alpha

[CGColorCreateCopy](https://developer.apple.com/documentation/coregraphics/cgcolor/copy())
returns an owned copy of an existing color. Scion's immutable color objects can
share the existing value by retaining it. [CGColorCreateCopyWithAlpha](https://developer.apple.com/documentation/coregraphics/cgcolor/copy(alpha:))
specifies clamping replacement alpha to [0,1]. The copy preserves the
represented space and other components, including extended RGB values; no
profile interpretation, ICC conversion, or new gamut support is claimed.

The fixture releases the original and tests copy ownership, gray and extended
RGB component preservation, unchanged original alpha, both limits and interior
values, and constant-color behavior. Expected exit 0 and marker:
`PASS cg-color-copy-alpha: immutable ownership, gray/RGB alpha limits, preserved represented space`.
