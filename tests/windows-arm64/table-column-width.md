# Ordinary NSTableColumn width state

Public references:
- https://developer.apple.com/documentation/appkit/nstablecolumn/width
- https://developer.apple.com/documentation/appkit/nstablecolumn/minwidth
- https://developer.apple.com/documentation/appkit/nstablecolumn/maxwidth
- https://developer.apple.com/documentation/appkit/nstablecolumn/resizingmask
- https://developer.apple.com/documentation/appkit/nstablecolumn/isresizable
- https://developer.apple.com/documentation/appkit/nstablecolumn/sizetofit()
- https://developer.apple.com/documentation/appkit/nstableview/columndidresizenotification

Before: min/max property updates could leave width outside bounds until a later explicit width assignment; default maximum and resize options did not match AppKit; legacy resizable methods were absent; sizeToFit measured title text rather than header cell's requested size and would not extend limits; programmatic widths never posted resize notification. After: real ordered width state and immediate bound enforcement, documented defaults, legacy user-resize getters/setters preserving automatic flag, header-cell width fitting with required bound expansion, and notification after ordinary attached-table geometry refresh including column and old width. Equal effective width changes do not emit additional notification. Contradictory finite bounds adjust the opposing bound to preserve a coherent interval; nonfinite inputs leave prior valid state (defensive compatibility policy, not claimed as exact macOS exception behavior). Internal raw width hook also clamps without recursively retiling.

Guest `table-column-width.m`: AppKit MRC, expected exit 0 and marker `TABLE COLUMN WIDTH OK`. Uses detached real table and a deterministic custom header cell whose size does not depend on native fonts. Tests attached column model, observer's new row/header geometry, notification payload, clamping, fitting, mask and retained detached column. The same fixture as C on host runs the actual shared scalar helper against independent finite bounds/clamp expectations:
`cc -x c -std=c11 -Wall -Wextra -Werror -O2 tests/windows-arm64/table-column-width.m -lm -o HOST`; run marker `TABLE COLUMN WIDTH HOST OK`.

Scope: direct programmatic column width state. Does not implement native column dragging, automatic resizing algorithm/notification parity across all table styles, or visual renderer/native application testing. Host checks do not exercise Objective-C or native guest.
