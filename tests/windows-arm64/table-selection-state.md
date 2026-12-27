# Programmatic NSTableView selection state

Relevant Apple public contracts:
- https://developer.apple.com/documentation/appkit/nstableview/selectcolumnindexes(_:byextendingselection:)
- https://developer.apple.com/documentation/appkit/nstableview/selectedcolumn
- https://developer.apple.com/documentation/appkit/nstableview/deselectcolumn(_:)
- https://developer.apple.com/documentation/appkit/nstableview/selectedrow
- https://developer.apple.com/documentation/appkit/nstableview/deselectrow(_:)
- https://developer.apple.com/documentation/appkit/nstableview/allowsmultipleselection
- https://developer.apple.com/documentation/appkit/nstableview/allowscolumnselection
- https://developer.apple.com/documentation/appkit/nstableview/selectall(_:)
- https://developer.apple.com/documentation/appkit/nstableview/deselectall(_:)
- https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/TableView/RowSelection/RowSelection.html

Before: column selection was a no-op, column getters always returned empty/-1, selected row reported greatest rather than most recently added index, and bulk actions did not check the delegate or whether empty selection was allowed. After: real programmatic index-set state, three previously missing selectors (isColumnSelected:, numberOfSelectedColumns, selectColumn:byExtendingSelection:), replacement/extension, last-selected index and nearest fallback with left/earlier tie priority, mutually exclusive row/column model, selection identity remapping on column move/removal, and bulk action policy/delegate validation. Ordinary explicit selection bypasses user-only flags; actual selection changes post the existing notification after state has been committed. Table view and header display invalidated, and existing row-view selection updates preserved.

Guest fixture `table-selection-state.m`, AppKit MRC, exit 0 marker `TABLE SELECTION STATE OK`. Detached table/data-source/delegate only, with public selection queries, actual notifications, flags, move/removal identity, and delegate checks. Compiling the same source as host C with `cc -x c -std=c11 -Wall -Wextra -Werror -O2 tests/windows-arm64/table-selection-state.m -o HOST` runs an independent permutation oracle over actual shared scalar identity maps; `TABLE SELECTION INDEX HOST OK` marks pass. Host results are not Objective-C runtime or native UI results.

Limitations: ordinary programmatic selection model, not column-header click behavior, native selection styling/pixel fidelity, animated row mutation remapping, or custom callback-driven reentrant changes. Invalid single index selection is ignored in the existing defensive compatibility style; out-of-range batch indexes clipped. No application or native guest execution in cloud.
