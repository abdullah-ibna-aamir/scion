# Ordinary public axial gradient
[Apple CGGradient components](https://developer.apple.com/documentation/coregraphics/cggradient/init%28colorspace%3Acolorcomponents%3Alocations%3Acount%3A%29), [draw](https://developer.apple.com/documentation/coregraphics/cgcontext/drawlineargradient%28_%3Astart%3Aend%3Aoptions%3A%29).
Detached pixel fixture exercises owned RGB/gray components and locations, endpoint extension, optional unpainted regions under Copy mode, alpha, user-space CTM, clipping and vertical orientation. Ordinary SDR model; full named-space/ICC conversion, exact native alpha/color interpolation and unusual boundary/degenerate transforms not claimed.
Expected exit 0: `PASS cg-linear-gradient: owned RGB/gray stops, endpoint extension, alpha, CTM, clip and Copy exclusion`.
