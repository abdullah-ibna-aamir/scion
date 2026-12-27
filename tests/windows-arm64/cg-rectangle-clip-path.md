# CoreGraphics rectangle clipping clears current path

Apple documents that both
[CGContextClipToRect](https://developer.apple.com/documentation/coregraphics/cgcontext/clip(to:)-7cbwq)
and [CGContextClipToRects](https://developer.apple.com/documentation/coregraphics/cgcontext/clip(to:)-2eg0)
consume the existing current path while intersecting the graphics clipping
region with the specified rectangle(s). In Scion temporary clip geometry was
correctly independent of the current path, but the old path was left intact.
The public calls now clear it. Private aligned view clipping retains its
existing path-preserving behavior, including its rotated fallback.

The detached 8×6 RGBA fixture verifies exact integer-aligned painted regions,
rectangle-array union/intersection, an empty current path after clipping,
no stale-path fill, graphics-state restore, and a translated clip. No display
or app is launched. Expected exit 0 and marker:
`PASS cg-rectangle-clip-path: clear current path, rectangle union, clip intersection and restore`.
