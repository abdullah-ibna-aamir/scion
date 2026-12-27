#pragma once
/* Guest-only fallback: the switch selects typography, never security policy. */
BOOL mw_bfont_enabled(void);
CGGlyph mw_bfont_glyph(NSFont *font, uint32_t cp);
CGFloat mw_bfont_advance(NSFont *font, CGGlyph glyph);
CGRect mw_bfont_bounds(NSFont *font, CGGlyph glyph);
CGRect mw_bfont_font_bounds(NSFont *font);
CGFloat mw_bfont_width(NSFont *font, NSString *text);
void mw_bfont_metrics(NSFont *font, CGFloat *ascent, CGFloat *descent, CGFloat *leading);
CGFloat mw_bfont_cap_height(NSFont *font);
CGFloat mw_bfont_x_height(NSFont *font);
unsigned mw_bfont_upem(NSFont *font);
CFIndex mw_bfont_glyph_count(NSFont *font);
CFDataRef mw_bfont_table(NSFont *font, uint32_t tag);
CFArrayRef mw_bfont_tables(NSFont *font);
CFCharacterSetRef mw_bfont_charset(NSFont *font);
CGPathRef mw_bfont_path(NSFont *font, CGGlyph glyph, const CGAffineTransform *transform);
void mw_bfont_draw(NSFont *font, CGContextRef c, const CGGlyph *glyphs, const CGPoint *positions, size_t n);
void mw_bfont_draw_text(NSFont *font, CGContextRef c, NSString *s, CGColorRef color, CGPoint pos);

__attribute__((visibility("hidden"))) BOOL mw_bfont_underline(NSFont *f,BOOL thickness,CGFloat *out);
