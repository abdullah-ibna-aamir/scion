# Ordinary NSTabViewController selection and removal

The selected page was previously tracked by a changing ordinal. Inserting
or deleting another tab could replace that page, removing a final item
left stale view content, and removing the last-position selected item
incorrectly reset to the first tab. Tab-item operations also did not update
the actual child controller hierarchy.

This batch validates tab additions, insertions and removals, tracks the selected
tab/controller identity across mutations, chooses the next or previous neighbor
when selection is removed, and uses index -1 when empty. Tab-owned child
controllers follow the tab order and deleted ones are detached. The shown page
stays attached when its selection survives; replacing/removing it detaches it,
and an empty controller removes its managed page and tab bar. Only selected
content is loaded by the controller. The item list is updated before refreshing
a loaded view, so unloaded containers can be configured without loading pages.

Official references: [insert](https://developer.apple.com/documentation/appkit/nstabviewcontroller/inserttabviewitem(_:at:)),
[add](https://developer.apple.com/documentation/appkit/nstabviewcontroller/addtabviewitem(_:)),
[remove](https://developer.apple.com/documentation/appkit/nstabviewcontroller/removetabviewitem(_:)),
[tab array](https://developer.apple.com/documentation/appkit/nstabviewcontroller/tabviewitems),
and [selected index](https://developer.apple.com/documentation/appkit/nstabviewcontroller/selectedtabviewitemindex).

The synthetic Objective-C fixture uses local views and controller objects only.
It checks lazy child loads, insertion/removal/reorder/replacement, selected page
identity and superview moves, next/previous fallback, final clearing, child
ownership/order, validated invalid arguments, descriptor-controller updates and
re-addition. Expected marker TAB CONTROLLER SELECTION OK, exit 0. Build with
-Kind AppKit -ManualMemoryManagement in the existing regression runner.
Run natively only in an authorized fresh disposable merged Scion runtime.

This is scoped to explicit tab-item APIs on one container, not a complete
implementation of automatically creating tabs for arbitrary inherited
child-controller calls, cross-container transfers, tab tracking or appearance
transitions. Invalid selection indices are ignored locally (not claimed as
macOS parity). The separate item convenience factory's view-loading behavior
is unchanged. No native, reference macOS or actual application verification
is implied by a source checkpoint or a linked fixture.
