# CoreText descriptor copies with actual logical family/traits

Guest exit 0 marker `CT FONT DESCRIPTOR COPY OK`. Checks normalized named
font and family-only/trait descriptor queries, changing and clearing bits,
copy masks, original immutability, named/family actual face result, omitted
versus set size semantics, numeric/symbolic metadata from the selected face,
round-trip font creation, and unavailable traits/families/input face failures.

References: [CTFontDescriptorCreateCopyWithSymbolicTraits](https://developer.apple.com/documentation/coretext/ctfontdescriptorcreatecopywithsymbolictraits(_:_:_:)),
[CTFontDescriptorCreateCopyWithFamily](https://developer.apple.com/documentation/coretext/ctfontdescriptorcreatecopywithfamily(_:_:)).
Uses the existing logical advertised face matching and exact symbolic traits,
not arbitrary fabricated names, fuzzy font matching or user font inventory.
The descriptor constructor must be able to round-trip the selected logical
face and traits; unsupported variants fail conservatively. No advanced
variation/matrix matching or full native font catalogue involved. This
fixture exercises actual Objective-C descriptor/face behavior; host helper
execution cannot prove that bridge and the guest is only cross-linked.
