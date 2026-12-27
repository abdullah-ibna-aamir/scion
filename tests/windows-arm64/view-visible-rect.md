# NSView geometric visible rectangle

[Apple's visibleRect contract](https://developer.apple.com/documentation/appkit/nsview/visiblerect)
describes the portion of a view not clipped by its ancestors, expressed in
local coordinates. Hidden views return zero; overlap by siblings or another
window and window membership itself do not determine this geometry.

Scion's existing view compositor clips every view's drawing and descendant
drawing to that view's bounds. This change follows that rectangular model,
intersecting each ancestor's bounds through the existing scaled and flipped
coordinate conversion. Empty intersections, collapsed geometry, and hidden
ancestry produce NSZeroRect. It neither creates nor modifies windows.

The separate test fixture covers 19 local-geometry assertions (including
nonzero origins and nonuniform scale with nested flipped views, origin
changes, sibling overlap, hidden ancestry, outside and edge-only clipping).
Expected exit 0 and marker `VIEW VISIBLE RECT OK`. Compile/link verification
does not demonstrate runtime success. Modern non-clipping `clipsToBounds`
behavior (not implemented in the compositor), rounded mask shape, alpha
occlusion and printing-page clipping are not implemented or claimed.
