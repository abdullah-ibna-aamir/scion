# NSGridView padding and visible grid line geometry

Public grid supports explicit widths/heights, content-based sizing, spacing, leading/trailing and top/bottom padding, visibility and row/column ownership:
- https://developer.apple.com/documentation/appkit/nsgridview
- https://developer.apple.com/documentation/appkit/nsgridcolumn
- https://developer.apple.com/documentation/appkit/nsgridrow
- https://developer.apple.com/documentation/appkit/nsgridview/rowspacing
- https://developer.apple.com/documentation/appkit/nsgridview/columnspacing
- https://developer.apple.com/videos/play/wwdc2018/209/ (grid view pad/placement and explicit vs content-based size around 32:26)

Before: padding was only stored, not used to position/size cells; hidden rows/columns still contributed to perpendicular natural sizes and fitting gaps, and hiding shrank attached views rather than properly hiding them. Layout and fitting size disagreed when zero-sized visible lines occurred. After: share one ordinary LTR axis layout for placement and fitting sizes, additive leading/trailing or top/bottom padding outside the usable content span, one spacing between consecutive visible lines, exclude hidden lines and all their cells from both dimensions, and distinguish documented default size-for-content sentinel from explicit zero. Existing grid natural/fixed sizes and inherited placements used. Hidden rows/columns temporarily hide their managed views without resizing them; overlapping row and column suppression restores the previous per-view hidden status only once both axes are visible, including detached content. Four padding setters invalidate layout. Row/column public gridView accessors expose actual owner, nil when removed.

Guest `grid-line-layout.m`: AppKit MRC expected exit 0 marker `GRID LINE LAYOUT OK`. Tests distinct public sizing/geometry/visibility from v16 matrix move and v17 content replacement: asymmetric padding, independent fixed and content-based sizes, fitting before layout, hiding largest line/column and perpendicular sizing, overlapping hiding/unhiding, preserving explicitly hidden view, replacement/removal while suppressed, spacing around explicit zero and ownership queries. Host builds the same source as C and tests actual scalar placements against independent prefix sums over visible line combinations:
`cc -x c -std=c11 -Wall -Wextra -Werror -O2 tests/windows-arm64/grid-line-layout.m -lm -o HOST`; marker `GRID LINE LAYOUT HOST OK`.

Limits: ordinary nonnegative padding and spacing, left-to-right existing frame-based content positioning. Does not implement merged cells, baseline alignment, complex RTL constraints, advanced layout solver or native sizing parity. If user code independently changes a child hidden flag while an entire line is suppressed, the grid restores the pre-suppression state; custom reentrant callbacks not covered. Host arithmetic checks do not establish Objective-C lifecycle or rendered native behavior.
