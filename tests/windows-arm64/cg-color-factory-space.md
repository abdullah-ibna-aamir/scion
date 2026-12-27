# Factory color-space identity

The Generic RGB convenience factory incorrectly returned the same
represented space as the sRGB factory. Both factories, and the generic
gray factory, now explicitly create colors in their documented named
spaces using the already-retaining CGColorCreate API. The constant
generic-gray colors use the corresponding generic gray factory.
Samples are unchanged; this is an identity/ownership repair, not a new
profile/gamut conversion or color model.

The synthetic public API fixture checks factory names, component values
and count, equality against explicitly named colors, inequality between
Generic RGB and sRGB with identical numbers, distinct P3/linear gray
tagging, alpha-copy ownership after caller releases, and constant gray
identity. Expected exit 0 and marker:
    PASS cg-color-factory-space: correct factory names, equality and retained alpha-copy spaces

References:
- https://developer.apple.com/documentation/coregraphics/cgcolor/init(red:green:blue:alpha:)
- https://developer.apple.com/documentation/coregraphics/cgcolor/init(srgbred:green:blue:alpha:)
- https://developer.apple.com/documentation/coregraphics/cgcolor
- https://developer.apple.com/documentation/coregraphics/cgcolor/init(colorspace:components:)
