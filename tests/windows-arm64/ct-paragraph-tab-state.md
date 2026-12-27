# CoreText paragraph tab state and left-stop layout

Guest exit 0 and marker `CT PARAGRAPH TAB STATE OK`. Detached public UI-text
model checks CTTextTab alignment/location/options snapshot and omitted versus
explicit empty options, the documented
12 default 28-point tabs, sorted custom tab stops, immutable style copy,
typed-setting size checks, unknown-specifier zero output, and actual line
caret positions from nonuniform left stops plus the existing repeating
fallback at offset 0, 7, and exactly on a stop.

The production pure tab-choice helper is also tested on a Linux host via
`cc -std=c11 -O2 -Wall -Wextra -Werror -x c ct-paragraph-tab-state.m -o /tmp/ct-tab-host -lm`.
Scope: left-aligned tab positioning in the existing horizontal LTR model.
Other tab alignments retain existing fallback, but the public tab objects
preserve their requested alignment and options. Advanced RTL, decimal and
right/center tab layout, extra paragraph spacing specifiers, and native parity
remain outside this patch. Spacing specifier aliases previously present remain
unchanged; unsupported specifiers return false with zero output.

Public references: [CTTextTab](https://developer.apple.com/documentation/coretext/cttexttab),
[CTParagraphStyleGetValueForSpecifier](https://developer.apple.com/documentation/coretext/ctparagraphstylegetvalueforspecifier(_:_:_:_:)),
[Tab stops](https://developer.apple.com/documentation/coretext/ctparagraphstylespecifier/tabstops).
