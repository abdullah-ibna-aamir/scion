# Stack custom spacing

A detached stack's actual child gaps and preferred width must respect per-view spacing overrides, restore its current default after the reset sentinel, and stop keeping overrides when children are removed. Existing children can be reordered without clearing their retained override; each view's gap belongs to that view's identity, not a shared title or value. Zero remains an intentional override. Reject attempts to configure a non-arranged view.

Sources: Apple's [setCustomSpacing:afterView:](https://developer.apple.com/documentation/appkit/nsstackview/setcustomspacing(_:after:)), [customSpacingAfterView:](https://developer.apple.com/documentation/appkit/nsstackview/customspacing(after:)), [useDefaultSpacing](https://developer.apple.com/documentation/appkit/nsstackview/usedefaultspacing), and [spacing](https://developer.apple.com/documentation/appkit/nsstackview/spacing).

Compile/link as an Apple ARM64 Objective-C MRC fixture with AppKit, Foundation, libobjc and libSystem. Detached synthetic objects only. Expected exit 0 and `STACK CUSTOM SPACING OK`. Full gravity-area distribution, constraint priorities, right-to-left layout and native parity are not claimed.
