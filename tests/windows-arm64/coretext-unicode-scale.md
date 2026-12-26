# CoreText Unicode and bitmap scaling regression

This fixture uses only guest-side public CoreText/CoreGraphics APIs and Scion's
existing OFL-licensed bundled Noto fonts. It has no dependency on an installed
macOS application, personal files, a display, or Apple system fonts.

The bundled Noto Sans Mono font includes U+1F67C in its supplementary cmap.
`CTFontGetGlyphsForCharacters` already exposes its actual glyph ID. Previously,
CoreText run metadata looked up the individual UTF-16 surrogate code units as
separate unsupported glyphs, a too-narrow wrapping request could return a
single half of the first scalar, and near its trailing edge hit-testing could
return the interior UTF-16 index. The fix keeps existing UTF-16 slot/index
accounting but maps the complete supplementary scalar in the first slot,
never suggests a break at its continuation, and excludes that continuation
from caret hit-testing and enumeration. The invalid-high-surrogate width path
also no longer consumes an unrelated following character as part of a pair.

The fixture verifies:

- Known accent, Greek, Cyrillic and currency glyphs in the existing fonts,
  and rejection of a missing noncharacter.
- Direct supplementary glyph selection and the same glyph in an attributed
  line, with its two-code-unit string range preserved.
- Point-size doubling of advance and actual contour bounds.
- Line width equals the glyph advance; hit-testing and enumerated caret
  positions don't stop inside the surrogate pair.
- Tiny-width line and cluster breaks consume a whole pair at the beginning
  or a nonzero index, rather than returning a broken scalar.
- Rendering the complete scalar through `CTLineDraw` gives the same bitmap
  as direct `CTFontDrawGlyphs`; a 2× context transform enlarges ink bounds in
  both dimensions and increases actual covered pixels. No screenshots,
  guessed coordinates, or synthetic rendering-success markers are used.

This does not declare full CoreText compatibility: the implementation retains
UTF-16 run slots rather than a full shaped-glyph model, and does not add
fallback fonts, ligature/grapheme shaping, bidirectional layout, or nonpublic
window/display state. The 2× fixture verifies bitmap CTM scaling, not physical
monitor DPI or the actual VS Code workbench.

## Native regression integration

Build AppKit from the patched checkout first. Integrate the following isolated
fixture into the established Windows ARM64 smoke runner's GUI section (or use
the same compile/link/run environment directly):

```powershell
New-Guest coretext_unicode_scale "$PSScriptRoot\coretext-unicode-scale.m" -Kind AppKit -ManualMemoryManagement
Invoke-GuestTest coretext_unicode_scale 'PASS coretext-unicode-scale:.*2x bitmap ink=[1-9][0-9]*/[1-9][0-9]*' 37
```

Expected: exit 37 and one `PASS coretext-unicode-scale:` line with two positive
coverage counts. A failure returns 1 with the failed assertion and source
line. The multiple assertions comprise one smoke fixture, not independently
claimed completed native regressions.

Cloud validation: the patched CoreText implementation and fixture were
cross-compiled with the checkout's SDK as ARM64 Mach-O object files. Font cmap
inspection confirms the chosen characters are present on the expected faces.
No native platform execution or actual VS Code success is claimed here.
