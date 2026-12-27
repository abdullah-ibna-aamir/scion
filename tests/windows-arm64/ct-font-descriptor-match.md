# CoreText/AppKit descriptor matching from logical catalog

Guest exit 0 and marker `CT FONT DESCRIPTOR MATCH OK`. Checks family query
against only the advertised existing faces, preferred/single and plural
matching via CoreText and AppKit, normalized family/style/name/traits/size,
rematching normalized results, case-insensitive optional name matching versus
identical mandatory name, mandatory missing key, symbolic trait subset/exact
matching, false-positive avoidance, zero-size omission, and existing standard
logical UI font names. The fixture uses ordinary public font metadata only.

The host runs the exact symbolic matching helper across 8,192 combinations:
`cc -std=c11 -O2 -Wall -Wextra -Werror -x c ct-font-descriptor-match.m -o /tmp/ct-font-host`.
Actual catalog/font metadata integration requires guest execution.

Sources: [CTFontDescriptorCreateMatchingFontDescriptors](https://developer.apple.com/documentation/coretext/ctfontdescriptorcreatematchingfontdescriptors(_:_:)),
[CTFontDescriptorCreateWithNameAndSize](https://developer.apple.com/documentation/coretext/ctfontdescriptorcreatewithnameandsize(_:_:)),
[NSFontDescriptor matching](https://developer.apple.com/documentation/appkit/nsfontdescriptor/matchingfontdescriptors(withmandatorykeys:)).
This matches the existing advertised plus explicitly requested logical standard UI
faces, not a physical host font survey. Supported selectors are canonical
name/family/style, point size, enabled and existing logical trait metadata;
mandatory trait values are exact for explicitly requested fields. Unsupported
selectors fail conservatively; no fuzzy weight substitution or full native
font matching is claimed.
