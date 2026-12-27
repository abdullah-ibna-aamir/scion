# NSTabView callback lifecycle

Two narrowly scoped cases follow the previous standalone tab-view state
implementation. A container can lose its last outside owner when a
selection/count delegate removes it from its superview. The outer item
insertion/removal now holds its receiver until the complete mutation and
callbacks return, rather than holding it only during nested selection.
Normal object ownership is tested using a synthetic subclass's dealloc
notification counter, not process/memory inspection.

An attaching selected page can change its item's associated view during
viewWillMoveToSuperview. A local NSTabView page-update guard lets the
current hierarchy operation finish, then reconciles the latest desired
page. It holds the active candidate until that iteration returns and
removes obsolete pages; finite replacement cascades and returning to a
previous page cannot leave duplicate/stale children. It does not change
general NSView add/remove methods or attempt to control arbitrary
non-terminating or throwing application callbacks.

References: [NSTabViewDelegate](https://developer.apple.com/documentation/appkit/nstabviewdelegate),
[view hierarchy callbacks](https://developer.apple.com/documentation/appkit/view-hierarchy),
[add tab](https://developer.apple.com/documentation/appkit/nstabview/addtabviewitem(_:)),
[remove tab](https://developer.apple.com/documentation/appkit/nstabview/removetabviewitem(_:)).

The synthetic guest uses only local view and delegate objects. It checks
last-owner detachment from selection and count callbacks during insertion
and removal, final release, correct parent relations, one-shot page
replacement during attachment, finite cascades, return to the previous
page, and clearing and restoring page content. Expected exit 0 and marker
TAB VIEW CALLBACK LIFECYCLE OK. Compile using -Kind AppKit
-ManualMemoryManagement when integrating into the Windows suite. Native
validation belongs in a fresh disposable authorized merged runtime.
No real applications, host input, native execution or macOS reference
parity are claimed by this source fixture.
