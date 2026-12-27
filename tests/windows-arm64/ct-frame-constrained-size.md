# Constrained framesetter size and fitted text
Apple documents CGFLOAT_MAX as the unbounded dimension, the actual used size,
and a fit range of characters that fit. Measure from a natural baseline,
not the artificial right/center-aligned frame edge. Zero constraints and
empty requests return zero; insufficient ordinary glyph space fits no glyph.
For ordinary horizontal paragraphs, natural width includes head indent and
negative tail reserve. Preserve existing frame bounding-box layout model.
Guest fixture compares left/center/right alignment, head/tail spacing, bounded
height, fitting range, zero/narrow constraints, empty range, and public frame
origin range/remainder output. Both public creation and suggestion honor the
same ordinary insufficient-width and fractional-height criterion; internal
editable layout retains its historical fit behavior. Arbitrary shape layout or platform-specific
line break and font metrics parity are not claimed.
Host scalar checks are not guest execution. Expected guest exit 0, CT FRAME CONSTRAINED SIZE OK.
