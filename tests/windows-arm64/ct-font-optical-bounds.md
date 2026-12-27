# CoreText optical bounds fallback
CTFontGetOpticalBoundsForGlyphs is a public function distinct from ink bounds.
Apple documents a typographic fallback derived from ascent, descent and each
glyph's advance when there is no optical-bounds font table. The three bundled
open fonts have no opbd table; the ordinary font-space fallback is implemented
using the same actual font metrics and advances as existing public queries.
The fixture compares individual and overall rectangles across fonts/sizes,
optional output, zero count, guard values and the nonzero space advance.
Host arithmetic tests are not guest execution. Exotic optical tables, locale
specific shaping and nonidentity font matrices remain unsupported.
Expected guest exit 0, CT FONT OPTICAL BOUNDS OK.
