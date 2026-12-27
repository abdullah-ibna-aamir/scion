# CoreText line/run glyph ink bounds

Guest exit 0 marker `CT GLYPH INK BOUNDS OK`. Detached existing bundled-font
outlines: calculate independently using public glyph paths, public stored
positions, a separate transformed path copy, and rectangle union. Checks
multi-run shifted baselines, ordinary glyph path options, typographic-leading
independence, baseline shift exclusion, line versus local run slice, remainder
range, whitespace-only run/line and empty suffix, text matrix position and
affine path measurement, and documented null line measurement return.

Host: `cc -std=c11 -O2 -Wall -Wextra -Werror -x c ct-glyph-ink-bounds.m -o /tmp/ct-ink-host -lm`
tests actual production extent helper with overlapping/disjoint/negative
rectangles, invalid or zero-ink inputs and every ordering of four distinct
rectangles. Guest cross-link is not execution.

Public references: [CTLineGetImageBounds](https://developer.apple.com/documentation/coretext/ctlinegetimagebounds(_:_:)),
[CTRunGetImageBounds](https://developer.apple.com/documentation/coretext/ctrungetimagebounds(_:_:_:)),
[kCTLineBoundsUseGlyphPathBounds](https://developer.apple.com/documentation/coretext/ctlineboundsoptions/useglyphpathbounds).
Exact curve-outline bounds are available only in the existing bundled-font
backend. Nonbundled renderer keeps its existing conservative typographic
approximation; true ink/path measurements, stroke/shadow effects, complex
shaping and full native context transform parity are not claimed for it.
The matrix case checks transformed **path measurement**, not pixel-rendering
parity. Other line bounds options retain prior behavior.
