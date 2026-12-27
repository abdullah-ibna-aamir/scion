# NSTabView programmatic item mutation and selection

Scion's standalone NSTabView previously stored a selected integer ordinal
and lacked ordinary item insertion, removal, selection by item/identifier,
parent ownership, and delegate-mediated selection. This patch implements
these related public operations as a single view-model change. Selection
is stored by item identity, selected content stays attached when unrelated
items move, and physically deleted items lose their parent tab view. A new
view assigned to the selected item replaces the shown page. The delegate
can veto a selection; supported callbacks are issued in selection order,
and count-change callbacks follow successful list mutation. If an ordinary
selection callback removes the proposed item, the request does not select
an unavailable choice.

Public contracts: [NSTabView](https://developer.apple.com/documentation/appkit/nstabview),
[delegate](https://developer.apple.com/documentation/appkit/nstabviewdelegate),
[remove item](https://developer.apple.com/documentation/appkit/nstabview/removetabviewitem(_:)),
[select item](https://developer.apple.com/documentation/appkit/nstabview/selecttabviewitem(_:)),
and [owning tab view](https://developer.apple.com/documentation/appkit/nstabviewitem/tabview).

For this bounded implementation, when the selected item is removed, try the
next neighbor (or previous if last); if that choice is vetoed, remain
unselected. Explicit nil selection clears the page. Invalid selection
indices/identifiers are ignored. These are deterministic Scion policies,
not claims about undocumented macOS edge behavior. Attached items cannot
be implicitly transferred or duplicated in another tab view. A reentrant
selection request during one synchronous delegate selection is ignored.
Actual tab-bar drawing, native tab input, cross-container transfers,
appearance transitions, and NSTabViewController are outside this patch.

The fixture creates local NSTabView, NSTabViewItem and delegate objects.
It checks item ownership, list callbacks, accepted/vetoed selection, identity,
actual page attachment, selected-view replacement, absent and invalid
requests, removal, empty-state recovery, and a delegate deleting the
proposed item. Expected exit 0 / TAB VIEW MUTATION STATE OK.
Use -Kind AppKit -ManualMemoryManagement when registering the guest in the
normal Windows ARM64 suite. Future native validation must use a fresh
disposable merged runtime. No real app, native run or host input is part
of the current source or linked-artifact verification.
