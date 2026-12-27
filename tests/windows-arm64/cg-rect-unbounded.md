# CoreGraphics unbounded rectangle sentinel

[CGRectInfinite](https://developer.apple.com/documentation/coregraphics/cgrectinfinite.md)
denotes an infinite extent, and [CGRectIsInfinite](https://developer.apple.com/documentation/coregraphics/cgrectisinfinite(_:).md)
identifies a rectangle without defined bounds. Scion already used a finite
numeric sentinel. Public union/intersection/containment operations now recognize
its unbounded model rather than treating the numeric representation as real
bounds, while preserving null precedence and ordinary finite arithmetic.
[CGRectIntersectsRect](https://developer.apple.com/documentation/coregraphics/cgrectintersectsrect(_:_:).md)
now agrees with its documented non-null intersection criterion, including
zero-area intersections at a shared edge or corner.
No claim is made about arbitrary nonfinite rectangles, transformed infinite
sentinels or native arithmetic for unrelated methods.

The guest tests standardized equivalent forms, extreme finite coordinates
outside the raw sentinel, both argument orders, null/zero and ordinary finite
geometry. Expected exit 0:
`PASS cg-rect-unbounded: sentinel identity, outer finite coordinates, union/intersection and null precedence`.
