# Ordinary CoreGraphics font / CoreText face bridge
CGFontCreateWithFontName identifies actual logical catalog faces (including
logical full names); unrecognized names return NULL. CGFontCopyPostScriptName,
CGFontCopyFullName, CGFontGetNumberOfGlyphs and CGFontGetUnitsPerEm share the
face's existing CoreText model, with actual bundled count/units from SFNT.
CTFontCreateWithGraphicsFont uses the requested point size, default 12 for
zero, and existing supported descriptor matching rather than inheriting the
graphics carrier size. Copy/release lifetimes and source weight are preserved.
The guest compares real head/maxp metrics independently, exact face names,
case/space aliases, copy roundtrips and size-independent counts. Unbundled
backend keeps existing logical metrics; no arbitrary transforms/native parity.
Expected guest exit 0, CT CGFONT FACE BRIDGE OK. Host size helper is not guest.
