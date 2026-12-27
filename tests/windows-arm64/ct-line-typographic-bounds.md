# CoreText typographic line bounds

[CTLineBoundsOptions](https://developer.apple.com/documentation/coretext/ctlineboundsoptions)
documents the exclusion of typographic leading and cross-stream baseline
shifts. Scion previously ignored the shift option even though its line
geometry already included run baseline offsets. The typographic bounds
now optionally measure stored run ascent/descent at a common baseline.
The normal shifted bounds, width, existing leading convention, and
empty-line font metrics are retained.
[CTLineGetBoundsWithOptions](https://developer.apple.com/documentation/coretext/ctlinegetboundswithoptions)
also specifies CGRectNull for an invalid line; a NULL line gets that result.

The host fixture exercises the production vertical extent/rect helpers
in 28 combinations of independent tabulated run metrics, positive and
negative shifts, fractional metrics, empty fallback and leading inclusion.
The guest fixture additionally checks baseline offsets on real synthetic
attributed text, mixed shift options, empty and NULL lines. Expected guest
exit 0 and marker `CT LINE TYPOGRAPHIC BOUNDS OK`.

This horizontal typographic improvement does not implement glyph-path or
optical bounds, hanging punctuation, language extents, vertical writing or
additional font leading derivation. Guest/native execution is unverified.
