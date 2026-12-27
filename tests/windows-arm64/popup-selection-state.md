# NSPopUpButton normal menu state

Scion previously stored its pop-up selection as an integer index. Inserting
or removing an unrelated entry could silently change the selected command.
Adding an existing title created duplicate choices, and the public
`synchronizeTitleAndSelectedItem` operation did nothing.

This patch retains the selected item's identity and derives its current index
from the menu. Add/remove operations repair the selection and label, falling
back to the first entry when there is no selection. Setting the title finds
or creates the corresponding menu item. Duplicate titles are replaced
rather than accumulated; a title owned by the removed item survives removal.
Explicit deselection updates the selection and its checkmark, not unrelated
items. Automatic validation is read from and written to the actual menu.
The newly exposed `altersStateOfSelectedItem` property has real behavior
(two selectors, defaults true), ignored for pull-downs.

Public reference contracts:
- [synchronizeTitleAndSelectedItem](https://developer.apple.com/documentation/appkit/nspopupbutton/synchronizetitleandselecteditem())
- [addItem(withTitle:)](https://developer.apple.com/documentation/appkit/nspopupbutton/additem(withtitle:))
- [insertItem(withTitle:at:)](https://developer.apple.com/documentation/appkit/nspopupbutton/insertitem(withtitle:at:))
- [removeItem(at:)](https://developer.apple.com/documentation/appkit/nspopupbutton/removeitem(at:))
- [setTitle](https://developer.apple.com/documentation/appkit/nspopupbutton/settitle(_:))
- [selectItem(withTitle:)](https://developer.apple.com/documentation/appkit/nspopupbutton/selectitem(withtitle:))
- [autoenablesItems](https://developer.apple.com/documentation/appkit/nspopupbutton/autoenablesitems)
- [altersStateOfSelectedItem](https://developer.apple.com/documentation/appkit/nspopupbutton/altersstateofselecteditem)

## Synthetic fixture

`popup-selection-state.m` makes 37 named assertions of local model state:
initial selection, identity after additions/removals, duplicate replacement,
aliased string ownership, tag selection, setting/renaming titles, direct menu
edits, explicit synchronization, deselection, replacing the menu, validation
flags, linked/unlinked checkmarks and pull-down marks. It does not launch
another app, create a visible window, track a menu or send host input.

The expected exit is 0 and marker `POPUP SELECTION STATE OK`.
For future authorized native validation, invoke Scion with the compiled
fixture as the guest in a fresh disposable Windows ARM64 runtime using the
merged updated AppKit. The existing Windows suite can compile it using
New-Guest with -Kind AppKit -ManualMemoryManagement. The shared test runner
was left unchanged for integration.

## Limits

This implements ordinary programmatic pop-up state. The separate
NSPopUpButtonCell class and actual host tracking are unchanged. Existing
explicit pull-down caption behavior is preserved; this is not full first-item
hiding, image, cell-backed or native menu-tracking compatibility. Out-of-range
indexes and nil-menu recreation follow a permissive Scion policy, not a claim
of macOS parity. Guest and macOS-reference execution have not been performed.
This work is not proof of a functioning application workbench.
