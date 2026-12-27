# NSTableView geometry queries

Ordinary view/model-only program. No input, window, real application, or renderer. The Apple public contract is to return zero rectangles for out-of-range row and column indexes, identify points within the table bounds, find intersecting columns while excluding hidden columns, and count rows that overlap the rectangle's vertical extent (empty rectangles select no rows). Reference:

- https://developer.apple.com/documentation/appkit/nstableview/rect(ofrow:)
- https://developer.apple.com/documentation/appkit/nstableview/rect(ofcolumn:)
- https://developer.apple.com/documentation/appkit/nstableview/frameofcell(atcolumn:row:)
- https://developer.apple.com/documentation/appkit/nstableview/row(at:)
- https://developer.apple.com/documentation/appkit/nstableview/column(at:)
- https://developer.apple.com/documentation/appkit/nstableview/rows(in:)
- https://developer.apple.com/documentation/appkit/nstableview/columnindexes(in:)

Before: negative column indexes could access an invalid array entry; invalid rows produced synthetic rectangles or made invalid delegate requests; a fixed 0.01-point subtraction could discard a thin overlap or return the wrong row range; rectangle clipping above the first row could falsely include all rows; point queries ignored an entire axis of bounds. After: upfront validation, exact half-open intervals, binary constant-height row interval searches, single linear variable-height interval traversal, no finite arbitrary tolerance, hidden column exclusion. Existing row/column spacing convention and drawing layout preserved.

Native guest program `table-geometry-queries.m`: build with the repo's normal AppKit fixture flags, manual reference counting, expected exit 0 and marker `TABLE GEOMETRY QUERIES OK`. Public checks cover fixed and delegate-defined rows, invalid indexes, positive fractional overlap, touching boundaries, empty data/geometry, hidden columns, point bounds, and existing valid cell geometry. The same source compiled as host C (`cc -x c -std=c11 -Wall -Wextra -Werror -O2 tests/windows-arm64/table-geometry-queries.m -lm`) compares the exact shared scalar search helper against a simple independent enumeration of row rectangles at many counts, strides and interval boundaries, without AppKit. Host marker `TABLE GEOMETRY HOST OK`. Host passage alone is not guest or native verification.

Limitations: does not implement new row hiding or column mutation features, change existing spacing layout model, or claim macOS renderer/whole table parity.
