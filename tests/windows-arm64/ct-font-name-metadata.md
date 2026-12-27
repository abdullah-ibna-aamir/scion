# CoreText font backing metadata
Apple CTFontCopyName and CTFontCopyLocalizedName return actual name entries,
preferring Unicode. The three existing immutable bundled OFL faces have
English-US Unicode copyright, version, trademark, manufacturer, designer,
description, vendor/designer URL, and license/name URL records. Decode these
bounded UTF-16BE name entries, report their language when known, and retain
the existing logical alias family/PostScript identity. This is metadata of
the backing open font, not fabricated metadata of the mapped Apple font.
The fixture independently reads the public raw name table and compares all
ten fields across the three bundled faces, locale, missing field and alias
identity; host synthetic records exercise bounds and malformed UTF-16.
Other system font backends, full locale preference and legacy encodings
remain outside scope. Expected guest exit 0, CT FONT NAME METADATA OK.
