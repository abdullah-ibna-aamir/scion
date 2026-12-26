# Native window and layout regression

`window_layout.m` exercises public AppKit APIs against a single synthetic
window: content/frame and screen/backing coordinate conversions, show/hide,
resizing and preserved top edge, content and child-view autoresizing,
layout invalidation, draw invalidation, hierarchy attach/detach, and window
close bookkeeping. It creates no user document or persistent setting.

Build as an ARM64 Mach-O with the project's existing macOS guest toolchain,
SDK declarations, and the same Scion-built `AppKit.dylib`,
`Foundation.dylib`, `libobjc.A.dylib`, and `libSystem.B.dylib` used by the
other AppKit smoke tests. Link them in that order. Start with a disposable
Scion runtime on a native Windows ARM64 host; use an isolated profile and a
30-second outer timeout, terminate only this test process, and capture stdout,
stderr, and exit status. The window is transient. Success means exit 0,
`WINDOW_LAYOUT_RESULT checks=25 failures=0`, all 25 unique named PASS lines,
and the native ARM64 trace. Failures are diagnostic: report the exact case
and environment and do not alter the assertion merely to make it pass.

The fixture was compiled, linked and run on a physical Windows ARM64
Snapdragon laptop: all 25 named checks passed, native direct-execution trace,
exit 0 and no timeout. This does not establish VS Code workbench support.
