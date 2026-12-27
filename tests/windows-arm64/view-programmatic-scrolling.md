# Programmatic scrolling geometry

The two existing NSView scrolling methods compared a target in document-local
coordinates against a clip view's bounds. Offset, differently scaled or flipped
documents made those coordinate systems different. Rectangle scrolling also
reported success when the requested scroll was blocked or already constrained
at the end of a document.

Use the closest clip view's own coordinates, compute the minimum origin
adjustment to reveal the rectangle, and compare the actual resulting bounds
origin. For rectangles bigger than the viewport, the local Scion policy is to
maximize the visible overlap and minimize origin movement; exact macOS behavior
for oversized targets is not asserted. The existing NSClipView constraint
policy and ordinary wheel/host paths are unchanged.

Official contracts: [scroll point](https://developer.apple.com/documentation/appkit/nsview/scroll(_:))
and [scroll rectangle to visible](https://developer.apple.com/documentation/appkit/nsview/scrolltovisible(_:)).

The model-only guest fixture contains 28 named assertions, using synthetic
clip, document and child views, no app, window display or input. It verifies
coordinate offsets, flips and unequal scales, nearest nested clip, minimum
movement, already-visible and constrained positions, oversized rectangle
stability, and actual-movement return values. Literal expected coordinates are
independent of the implementation. The success marker is
PROGRAMMATIC SCROLL GEOMETRY OK and exit is 0.

To build using the existing Windows ARM64 regression runner, register
view-programmatic-scrolling.m with -Kind AppKit -ManualMemoryManagement.
A future native test must use a fresh disposable merged runtime.
No native, macOS parity or application GUI claim is made by the source checkpoint.
