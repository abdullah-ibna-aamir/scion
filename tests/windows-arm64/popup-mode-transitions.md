# Pop-up selected tag and menu mode transitions

This follow-up fixes two documented model semantics without modifying the
existing v10 popup-selection-state regression fixture.

- [selectedTag](https://developer.apple.com/documentation/appkit/nspopupbutton/selectedtag):
  no selection reports -1, not zero. Tag zero remains a valid selected tag.
- [pullsDown](https://developer.apple.com/documentation/appkit/nspopupbutton/pullsdown):
  changing a linked pop-up to pull-down style clears the current managed
  checkmark before changing the style. It leaves the menu and selection
  intact, preserves unrelated states, and does not touch manually managed
  state when linkage is disabled.

Nine focused assertions; expected guest exit 0 and final marker
`POPUP MODE TRANSITIONS OK`. This fixture has no window, tracking, target
app, external input, or file operations. The code also marks the control for
display and intrinsic-size refresh when the mode changes; native appearance
and guest execution are unverified. The existing explicit pull-down caption
convention remains unchanged.
