# CoreGraphics current fill and stroke color models

The public [fill](https://developer.apple.com/documentation/coregraphics/cgcontext/setfillcolor(_:)-756dy)
and [stroke](https://developer.apple.com/documentation/coregraphics/cgcontext/setstrokecolor(_:)-4pd8p)
array setters use the component count of the current color space plus alpha.
The [space setters](https://developer.apple.com/documentation/coregraphics/cgcontext/setfillcolorspace(_:))
retain the space and establish its initial color. Device RGB/gray convenience
setters and CGColor setters select their associated component model. Scion now
tracks independent fill/stroke spaces and restores them with graphics state.
CGColorSpaceGetModel reports the represented RGB/monochrome models. This does
not add CMYK, pattern, ICC, conversion, or wider-gamut rendering support.

The detached RGBA fixture verifies exact swatches, independent stroke state,
space lifetime and graphics-state restore. Expected exit 0 and marker:
`PASS cg-context-color-state: gray and RGB fill/stroke arrays, independent model state and save/restore`.
