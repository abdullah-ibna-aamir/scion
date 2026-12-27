# CoreText glyph-run draw slices

Guest exit 0 and marker `CT RUN DRAW SLICE OK`. This detached synthetic
bitmap fixture uses the existing licensed bundled font and public drawing
APIs. It compares a full run, individual glyph, suffix, supplementary-scalar
leading/continuation slots, tab and empty/invalid draws against independent
direct glyph placement at the original line-relative positions. A separate
space-background case checks partial decoration rather than painting the
whole run. Public range width, invalid image/typographic bounds and untouched
invalid-copy destination are also checked. The actual guest is not executed
by compilation.

Host command: `cc -std=c11 -O2 -Wall -Wextra -Werror -x c ct-run-draw-slice.m -o /tmp/run-slice-host -lm` tests exact production local range, UTF-16 drawable slot and extent helpers.

Sources: [CTRunDraw](https://developer.apple.com/documentation/coretext/ctrundraw(_:_:_:)),
[CTRunGetTypographicBounds](https://developer.apple.com/documentation/coretext/ctrungettypographicbounds(_:_:_:_:_:)),
[CTRunGetImageBounds](https://developer.apple.com/documentation/coretext/ctrungetimagebounds(_:_:_:)).
Partial bundled draws use original glyph positions; ordinary nonbundled text
uses the pre-existing renderer for contiguous pieces at original positions.
This does not implement native complex shaping, bidi, exact ink bounds or
individual nonbundled glyph positioning beyond the existing model. Invalid
copy inputs are conservatively ignored. Full-line drawing behavior remains
unchanged for normal runs.
