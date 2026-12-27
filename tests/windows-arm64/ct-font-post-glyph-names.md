# Bundled glyph-name lookup
CoreText, CoreGraphics and NSFont glyph name queries use actual glyph-name
indices for bundled fonts, not one-character guesses. All three bundled OFL
Noto faces have OpenType post version 2 tables. Resolve both the fixed standard
order and bounded custom Pascal names; reverse name copying returns the name
of a valid glyph. CTFont/CGFont unknown names produce glyph zero; AppKit
NSFont returns −1 for unknown while valid .notdef remains zero.
Host checks synthetic format 1/2 and malformed data, plus all bundled glyph
name roundtrips with the three source TTF paths in this order:
NotoSans-Regular.ttf, NotoSans-Bold.ttf, NotoSansMono-Regular.ttf (selected
known IDs independently established by fontTools). Guest verifies names,
reverse lookup, Unicode agreement and missing names through public calls.
Unbundled renderer retains prior scalar aliases; other post variants outside
scope. Apple TrueType RM06/Chap6post and OpenType post specification.
Expected guest exit 0, CT FONT POST GLYPH NAMES OK; host execution is not guest.
