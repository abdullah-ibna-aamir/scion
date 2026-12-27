# CoreText copy fonts with family or symbolic traits

Guest exit 0 and marker `CT FONT COPY TRAITS OK`. Tests actual existing
logical Helvetica and Menlo style changes, explicit trait mask preservation,
size override/zero-size inheritance, unavailable italic/trait/family failures,
family copy between compatible advertised faces, canonical family metadata
across CoreText and AppKit, and known standard UI variants. No fabricated face
names are returned by these copy operations; source font remains unchanged.

Host command: `cc -std=c11 -O2 -Wall -Wextra -Werror -x c ct-font-copy-traits.m -o /tmp/font-copy-traits-host` tests exact production symbolic-mask helper across single-bit truth tables, unchanged/full/mixed masks.

Sources: [CTFontCreateCopyWithSymbolicTraits](https://developer.apple.com/documentation/coretext/ctfontcreatecopywithsymbolictraits(_:_:_:_:_:)),
[CTFontCreateCopyWithFamily](https://developer.apple.com/documentation/coretext/ctfontcreatecopywithfamily(_:_:_:_:)).
Only exact available logical symbolic trait combinations are supported; no
native font matching parity, fuzzy conversion, physical host font survey,
advanced matrix transforms or unsupported real variants are claimed.
