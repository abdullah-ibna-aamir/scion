# Ordinary isolated Electron editor smoke

This synthetic app checks a real sandboxed Electron window using only normal
document text and public Electron/DOM APIs. It makes no network requests,
reads no personal documents, and creates both the original and saved copy in
a new folder under the test process's temporary directory.

Use a disposable copy of the publisher-verified Electron darwin-arm64
distribution (the native reference version is 43.8.13). Copy these six app
files to its `Contents/Resources/app/` directory. Run the copy with the normal
`scripts/probe-win-arm64.ps1` on a native Windows ARM64 Scion host, using a
dedicated output path, isolated children, a short disposable profile, and a
bounded 25-second window report. The software-rendering option is appropriate
for hosts without working guest GPU acceleration. The fixture does not
disable context isolation, the renderer sandbox or desktop protections.

Pass requires every one of the 14 unique entries in the
`SCION_EDITOR_WORKFLOW_RESULT` JSON array to report success, a visible native
window and no renderer/load failure. Checks include opening a synthetic UTF-8
document, menu setup, editor focus and selection, replacing text, input event
and scrolling, saving and reopening the exact copy, an in-page synthetic
keyboard shortcut, real canvas text ink, resizing, preserving editor content,
and layout. No system-wide input or binary/MessagePort diagnostics are used.
A passing synthetic editor does not establish compatibility with the much
larger VS Code workbench.

Native Windows ARM64 verification: all 14 named cases passed with Electron
43.8.13, one visible window and a normal bounded exit 0. No renderer loss,
reached missing import, or fatal error was reported after adding the legacy
modifier conversion. The latter uses only the existing guest-local event
modifier state and introduces no desktop-wide input access.
