# Ordinary separable software compositing
[Apple CGBlendMode](https://developer.apple.com/documentation/coregraphics/cgblendmode), [W3C source-over / separable formulas](https://www.w3.org/TR/compositing-1/).
One detached pixel fixture checks all eleven separable RGB functions previously falling back to Normal, plus global alpha, fractional geometrical coverage, transparent source/destination and graphics-state mode restoration. Operations use represented ordinary premultiplied SDR pixels. Nonseparable hue/saturation/color/luminosity, full ICC, extended-range and native precision/quantization parity not asserted.
Expected exit 0: `PASS cg-separable-blend: eleven RGB blend functions, alpha/coverage, transparent pixels and saved mode`.
