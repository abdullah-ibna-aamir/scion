# Font coverage and supplementary Unicode planes

Run the Apple ARM64 guest against a **rebuilt Foundation and AppKit**. This is one public-API smoke fixture, not one test per glyph. It draws four supported non-BMP characters into guest-owned memory and compares real font availability with character-set membership, verifies negative adjacent and surrogate values, then checks immutable/mutable copy isolation, union/intersection, inversion, cross-plane ranges, and Apple's indexed-plane bitmap representation. No UI, user data, input font files, system fonts or installed applications are needed.

```powershell
New-Guest font_character_planes "$PSScriptRoot\font-character-planes.m" -Kind AppKit -ManualMemoryManagement
Invoke-GuestTest font_character_planes 'PASS font-character-planes: cmap, drawn glyphs, sparse Unicode sets and bitmap round trip' 37
```

For an independent reference check on a build host with a C compiler and Python fontTools already installed, run from the repository root. The C tool must be used only with the three pinned licensed fonts. It uses the same range iterator/mapper as the feature, while fontTools provides a separate ground truth. This is the full range of Unicode code points for each face, not a hand-picked sample:

```sh
cc -O2 -std=c11 tests/windows-arm64/font-character-planes-reference.c -lm -o /tmp/scion-font-coverage-ref
python3 - <<'PY'
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
from fontTools.ttLib import TTFont
with TemporaryDirectory() as tmp:
    for file in sorted(Path('src/appkit/fonts').glob('*.ttf')):
        dst = Path(tmp) / (file.stem + '.bits')
        run(['/tmp/scion-font-coverage-ref', str(file), str(dst)], check=True)
        face = TTFont(file)
        reference = bytearray(17 * 8192)
        for cp, name in face.getBestCmap().items():
            if face.getGlyphID(name) and not 0xD800 <= cp <= 0xDFFF:
                reference[cp >> 3] |= 1 << (cp & 7)
        assert dst.read_bytes() == reference, file
        print('PASS', file.name, sum(byte.bit_count() for byte in reference))
PY
```

Expected cmap counts: Noto Sans Regular 2,840; Noto Sans Bold 2,840; Noto Sans Mono Regular 3,367. The monospace face has U+1F67C through U+1F67F; the others have none above U+FFFF. These expectations are tests against pinned inputs, not constants in the runtime.

Scope: this extends explicit Foundation character sets and public font character coverage. It does not add Unicode classification tables for predefined letter/digit categories, grapheme segmentation, color emoji, fallback fonts, a screen reader, or a working VS Code workbench.
