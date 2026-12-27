# CoreText ordinary copy with attributes
CTFontCreateCopyWithAttributes preserves source size if the size parameter is
zero, and preserves actual source face, fixed-pitch flag and logical system
weight on resize. An additional family/name/style request supersedes the old
descriptor's name; supported catalog traits choose real logical matching
faces, and unmatchable requests fall back to the resized original rather
than inventing a face. Current nonidentity font matrices, arbitrary variation,
and native fuzzy matching are outside scope.
Fixture compares explicit size precedence, source immutability, name/family and
style selection, clearing symbolic bold, retention of existing bold for an
unchanged numeric width, changed weight selection, and weighted UI font geometry.
Host scalar checks are not guest execution. Expected guest exit 0,
CT FONT ATTRIBUTE COPY OK.
