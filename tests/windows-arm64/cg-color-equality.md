# CGColor equality
CGColorEqualToColor compares numeric color components (including alpha)
and represented color-space identity. Distinct allocations of the same
named space compare equal, whereas distinct names or color models do not.
The existing already-exported CGColorGetColorSpace now also appears in
the public SDK header. Its return is borrowed from the color.

The implementation intentionally does not perform profile conversion
or visual/perceptual comparison. For the existing software color models,
two unnamed device spaces of the same model share the represented identity.
Scion's existing color factory mappings, supported spaces and gamut
behavior are unchanged; no new claim is made about ICC profiles.

The synthetic public API test uses separately allocated sRGB, P3,
generic/linear gray and device RGB spaces. It checks numerical signed
zero, changed alpha and components, unrelated color spaces, space
ownership after caller releases, alpha-copy semantics, and lazy factory
representations. Expected marker:
    PASS cg-color-equality: numerical components, space identity, alpha and ownership
Expected exit: 0. Native guest execution is separately required.

Public contract:
https://developer.apple.com/documentation/coregraphics/cgcolorequaltocolor.md
https://developer.apple.com/documentation/coregraphics/cgcolor/colorspace
