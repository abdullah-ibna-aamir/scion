# NSGridCell replacement and placement relayout

Apple describes NSGridCell as the model for a grid's displayed content and alignment:
- https://developer.apple.com/documentation/appkit/nsgridcell
- https://developer.apple.com/documentation/appkit/nsgridcell/contentview
- https://developer.apple.com/documentation/appkit/nsgridview
- https://developer.apple.com/documentation/appkit/nsgridcell/emptycontentview

Before: assigning contentView changed only the stored object, leaving old child attached and new child unattached; assigning into an empty cell after grid creation was ineffective visually. Direct/inherited placement property and spacing changes did not mark an already-laid-out grid dirty. After: central content setter replaces/attaches actual view in its owning grid, normalizes the empty sentinel to nil, maintains same-grid single-view membership, checks changed content, supports ordinary detached removed-cell state, and invalidates layout. Insertion uses same setter rather than adding twice. Per-cell, row/column and grid-level placement and spacing setters invalidate the existing frame-based layout when changed.

Guest `grid-cell-content.m`: AppKit MRC, expected exit 0 and marker `GRID CELL CONTENT OK`. Real detached public view objects with deterministic intrinsic sizes; checks exact content attachment/removal callbacks, ancestor lookup, nil/sentinel, same-grid one-owner reassignment, sibling geometry and fitting-size recalculation, identical-value assignment, detached removed-cell property, public placement and spacing changes, and fixed row/column geometry. This is distinct from v16 grid structure insertion/reordering fixture. Cross-link only: no host Objective-C graph execution or native application.

Scope limits: ordinary single-grid replacement and current simple layout on left-to-right detached views. This does not implement transfer between two allocated grids, arbitrary custom callback reentrancy, merged cells, full constraint solver, baseline alignment, padding or native visual parity. Cross-grid/cycle assignments are rejected rather than creating two owners or a hierarchy cycle. No actual app/window/input or native guest execution in cloud.
