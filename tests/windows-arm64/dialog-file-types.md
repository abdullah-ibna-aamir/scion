# Guided public file-panel regression (native Windows ARM64)

This regression covers ordinary `NSOpenPanel` / `NSSavePanel` behavior for a
synthetic folder. It requires a test operator and explicitly refuses unattended
launch. No input injection, private test hooks, global dialog manipulation,
original application modification, or personal documents are used. It creates
its own uniquely named temporary directory with two text files, two genuine
small generated images, a binary file and a subdirectory. It writes only its
exact new `saved.txt` after the selected URL matches that path and no file there
already exists. Use a fresh disposable Scion profile/temp area; never leave the
printed folder. Cancel safely if the UI does not show the expected folder.

The compatibility change translates declared legacy type identifiers and
modern content types into actual filename extensions from Scion's own UTType
registry, including known aliases and concrete descendants (preferred extension
first). For example, `public.plain-text` no longer becomes a literal suffix,
JPEG covers both `.jpeg` and `.jpg`, and the image family covers known image
extensions. Broad item/data/content types remain unrestricted. This is a
limited mapping of the declared registry; it does not implement all UTTypes on
macOS. The Windows common dialog may still expose an All files choice; this
patch does **not** implement all AppKit filtering or accessory-view behavior,
or change the existing `allowsOtherFileTypes` host behavior.

Public references: Apple AppKit documentation for [allowedFileTypes](https://developer.apple.com/documentation/appkit/nssavepanel/allowedfiletypes?language=objc)
and [allowedContentTypes](https://developer.apple.com/documentation/appkit/nssavepanel/allowedcontenttypes?language=objc).

Build `dialog-file-types.m` as an ARC ARM64 guest using the repository's usual
public compatibility SDK and link against Scion-built `AppKit.dylib`,
`Foundation.dylib`, `libobjc.A.dylib`, and `libSystem.B.dylib`, in that order.
Use the patched AppKit library; rebuilding only the test binary is not enough.
Run through Scion's native ARM64 host with argument `--guided-dialogs`, a
bounded outer test session and stdout/stderr capture. Do not send keystrokes or
select files outside the fixture's own dialogs; operate the visible dialog by
its ordinary UI. Follow the `OPERATOR:` prompts: first text, JPEG alias, image
family, two text files, cancel, then Save with the proposed bare name unchanged,
then cancellation through the completion handler and selection of `folder`.
Check that the initial filter choices display expected known extensions and
that the title/prompt shown matches each step; these visual confirmations are
operator observations and are not included in the assertion count. Do not
switch to All files just to force acceptance.

A fully completed run passes only with all 23 distinct named `PASS` lines,
`DIALOG_FILE_TYPES_RESULT checks=23 failures=0`, exit 0 and the native ARM64
execution trace. A cancel or wrong selection in an earlier step may exit early;
that does not count as PASS. Report any blocked step plainly. The guest fixture
and both changed AppKit objects cross-compiled to ARM64 Mach-O in the cloud;
no linking or native Windows dialog execution is claimed by that check.

A separate deterministic `dialog-filter-mapping.m` fixture exercises the
actual type-to-filter function without opening a native dialog. It is part of
the ordinary GUI-only suite and passed all 20 named checks on native Windows
ARM64 (exit 0), including preferred and alternate extension ordering, legacy
UTI translation, concrete descendants, duplicate/literal extension handling
and broad unrestricted types. The guided 23-check fixture was also linked,
but not launched without an operator. No actual dialog selection/save claim
is made from the deterministic mapping result.
