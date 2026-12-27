# CoreGraphics current-path geometric containment

[CGContextPathContainsPoint](https://developer.apple.com/documentation/coregraphics/cgcontext/pathcontains(_:mode:))
tests a user-space point against explicitly closed subpaths using the selected
fill and/or stroke mode. This implementation maps the query through the
current CTM into the saved path coordinates; the existing software stroke
outline provides the nonzero-winding query without painting. Current path,
clipping, alpha and bitmap content are not modified. Stroke shape shares the
existing software flattened outline and its scaling/cap/join limitations;
exact native curve, boundary, dash and anisotropic-stroke parity are not claimed.

The detached fixture checks all drawing modes, holes, mixed closed/open
subpaths, translation and scaling, clipping/alpha independence, path equality
and unchanged bitmap. Expected exit 0:
`PASS cg-context-path-containment: closed fill/stroke modes, winding, CTM and unchanged pixels`.
