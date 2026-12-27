# NSGridView insertion, movement, and membership

Apple describes the public grid as a two-dimensional set of rows/columns and cells, with insertion, removal, movement and ancestor-based content lookup:
- https://developer.apple.com/documentation/appkit/nsgridview
- https://developer.apple.com/documentation/appkit/nsgridview/insertcolumn(at:with:)
- https://developer.apple.com/documentation/appkit/nsgridview/addcolumn(with:)
- https://developer.apple.com/documentation/appkit/nsgridview/cell(for:)
- https://developer.apple.com/documentation/appkit/nsgridview/addrow(with:)

Before: NSGridView lacked insertion of a column at a chosen index and both row/column move methods; addColumnWithViews discarded extra rows and attached empty sentinel views; cellForView recognized direct content only, including accidental nil/empty matches; detached cells/rows/columns could have stale container pointers. After: three newly implemented public selectors (insertColumnAtIndex:withViews:, moveRowAtIndex:toIndex:, moveColumnAtIndex:toIndex:), index-aligned existing row/column/cell objects preserved while moving, symmetric expansion to hold supplied views, empty placeholders, ancestor cell lookup, safe detachment of removed membership, and invalid move guard before partial modification. Mark layout dirty after matrix mutation; existing view placement algorithm remains in use.

Guest fixture `grid-view-mutation.m`, AppKit MRC, expected exit 0 marker `GRID VIEW MUTATION OK`. Distinct from NSTableView selection and NSStackView distribution: checks the actual grid matrix, owner/cell identity, layout positions, nested content, empty placeholders, row/column insertions/removals, opposite-direction moves and invalid move. Model and layout only, no actual app, window or input. Host compilation cannot exercise this Objective-C graph; link evidence is not native guest execution.

Limits: no merged cells, custom placement constraints, new hidden-line geometry semantics, physical view changes caused by arbitrary custom lifecycle callbacks, or full AppKit layout/Auto Layout parity. Invalid new move indexes raise range exception before mutation in this compatibility implementation.
