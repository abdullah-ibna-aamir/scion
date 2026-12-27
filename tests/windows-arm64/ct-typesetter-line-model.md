# CoreText typesetter line model

Expected guest exit 0 and marker `CT TYPESETTER LINE MODEL OK`. The fixture
also compiles as C for host execution of the exact production pure helpers
(`cc -std=c11 -O2 -Wall -Wextra -Werror -x c ct-typesetter-line-model.m -o /tmp/ct-model-host -lm`).
It checks bounded range semantics with 2,183 helper cases (including signed
limits and repeating tab positions); guest assertions cover immutable source,
valid/invalid public line ranges, zero-length remainder, plain text offset
invariance, repeating default-tab geometry at several offsets and agreement
between line construction and break suggestions.

Sources: [CTTypesetterCreateLine](https://developer.apple.com/documentation/coretext/cttypesettercreateline(_:_:)),
[CTTypesetterCreateLineWithOffset](https://developer.apple.com/documentation/coretext/cttypesettercreatelinewithoffset(_:_:_:)),
[CTTypesetterSuggestLineBreakWithOffset](https://developer.apple.com/documentation/coretext/cttypesettersuggestlinebreakwithoffset(_:_:_:_:)).
Creation range rejection follows the public documented contract. The existing
Scion repeating default-tab width model now takes the specified line position
into account consistently, while reported glyph positions remain line-relative.
The existing width-minus-offset convention for break suggestions is preserved;
explicit tab-stop alignment, advanced shaping and exact native CoreText parity
are outside this change. No guest execution is implied by compilation or host
helper execution.
