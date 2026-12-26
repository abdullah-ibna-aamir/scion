# Bundled restricted-renderer fonts

This fallback parses only three unmodified, immutable, embedded TrueType font
files. It never opens host fonts, reads guest-supplied font files, requests
host UI services, or changes process isolation. Normal host-backed typography
remains unchanged. SCION_LPAC_SID selects this fallback in an already isolated
renderer; SCION_BUNDLED_FONTS=1 selects it for headless regression tests.

The font assets are from the official archived [Noto Fonts repository](https://github.com/notofonts/noto-fonts/tree/ffebf8c1ee449e544955a7e813c54f9b73848eac/hinted/ttf)
at commit ffebf8c1ee449e544955a7e813c54f9b73848eac, under SIL OFL 1.1.
Copyright 2018 The Noto Project Authors. See OFL.txt.
The stb_truetype header is from [stb](https://github.com/nothings/stb/blob/21866938dc8288aec83f31bb02e655a0d3847cd7/stb_truetype.h)
at commit 21866938dc8288aec83f31bb02e655a0d3847cd7, used under MIT. Its
copyright and full license are in the header and licenses/stb-truetype.txt.

SHA-256 of upstream files:

- NotoSans-Regular.ttf: b85c38ecea8a7cfb39c24e395a4007474fa5a4fc864f6ee33309eb4948d232d5
- NotoSans-Bold.ttf: c976e4b1b99edc88775377fcc21692ca4bfa46b6d6ca6522bfda505b28ff9d6a
- NotoSansMono-Regular.ttf: d9e2b23d19f8230be7146f409a52b1d23117e635e28f2e2892cf91b7382f325b
- OFL.txt: 0dab92d0544f7b233403f14b84a663bdbfa746982eda629e7f4f9ffe1b036feb
- stb_truetype.h: 428cfe93520f2aed5e413a220b0db5bba5b17e2ebe5a64e4a8efa9eeeb67ec5f

Build from src/ so the assembler's .incbin source-relative assets resolve.
Link blob.s and bundledfont.m into AppKit; CF raw font-tag support is in
Foundation. Distribute the font and stb notices alongside the runtime.

This is a fallback, not a full macOS font collection. Regular, bold, and
monospace aliases map to the actual bundled faces. Glyph mapping, horizontal
metrics, outlines, table contents and software fills use actual font data.
The character set reports BMP coverage only; there is no arbitrary font
loading, shaping engine, full complex-script layout, color emoji, italic
face, variable font, or vertical typography in this increment. Core Text
still inherits limitations from the guest layout and drawing implementations.
The font parser is never used for arbitrary input (stb_truetype explicitly
warns that it is not safe for untrusted font data).

The headless fixture tests/windows-arm64/bundled-fonts.m sets the explicit
font choice, checks real table tags/metrics, glyph mapping and path geometry,
checks mono versus proportional metrics, renders into a memory-only bitmap,
and exits 37 on success. It does not require any window or host font access.

CoreGraphics font state now retains the selected face, keeps size independent,
and preserves both through saved graphics states. The two Allows flags are
context properties and the corresponding Should flags are saved state, as
specified by the public CoreGraphics API. For the guest fallback, disabled
subpixel placement snaps the glyph origin to whole device pixels; enabled
quantization uses a deterministic quarter-pixel grid. This is a software
approximation, not macOS LCD subpixel color rendering. No font smoothing or
host rendering permission is introduced. The cg-font-state.m test compares
actual raster output for saved sizes/faces and fractional pixel positioning.
