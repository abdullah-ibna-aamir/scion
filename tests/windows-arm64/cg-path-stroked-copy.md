# Independent fillable stroke outline
[Apple C reference](https://developer.apple.com/documentation/coregraphics/cgpathcreatecopybystrokingpath).
Guest tests cap bounds, miter/bevel, translated contour, source immutability, closed-ring containment and synthetic bitmap parity. Shared ordinary stroke model emits consistently oriented polygons for nonzero union. Native contour-element topology, even-odd outline parity, precise curve/round-cap approximations and complex native transform ordering not claimed. Only translation is asserted.
Expected exit 0: `PASS cg-path-stroked-copy: cap bounds, joins, transformed contour, nonzero ring and fill/stroke parity`.
