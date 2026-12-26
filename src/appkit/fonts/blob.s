/* Immutable, bundled, licensed Noto fallback bytes; no guest path opens. */
.section __TEXT,__const
.p2align 4
.globl _mw_font_sans_regular, _mw_font_sans_regular_end
_mw_font_sans_regular:
.incbin "appkit/fonts/NotoSans-Regular.ttf"
_mw_font_sans_regular_end:
.p2align 4
.globl _mw_font_sans_bold, _mw_font_sans_bold_end
_mw_font_sans_bold:
.incbin "appkit/fonts/NotoSans-Bold.ttf"
_mw_font_sans_bold_end:
.p2align 4
.globl _mw_font_mono_regular, _mw_font_mono_regular_end
_mw_font_mono_regular:
.incbin "appkit/fonts/NotoSansMono-Regular.ttf"
_mw_font_mono_regular_end:
