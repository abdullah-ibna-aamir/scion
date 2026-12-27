# Current-context stroked-path replacement
[Apple public reference](https://developer.apple.com/documentation/coregraphics/cgcontext/replacepathwithstrokedpath).
Synthetic detached guest exercises shared current graphics-state dash, width, cap/join geometry, nonuniform CTM, replacement path containment, lack of paint side effects, graphics-state/current-path behavior, fill/stroke parity and clip-to-stroked-ring parity. Existing polygon/curve and scalar line-width approximations remain; exact native outline and anisotropic width parity not asserted.
Expected exit 0: `PASS cg-context-replace-stroked-path: current stroke style, no paint, state, CTM and fill/clip parity`.
