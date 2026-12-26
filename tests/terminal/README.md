# Scion terminal stream prerequisite regression

Original source at `terminal_streams.c`, independent of the low-level Electron startup issue. Uses only public POSIX stream/terminal calls and two anonymous pipes, no existing personal files, no clipboard, no network or changes to security settings.

## Scope and status

The original 21-case reference suite passed on Linux. The revised 23-case fixture now passes on the physical Windows ARM64 host running the ARM64 guest libSystem. It covers pipe I/O, pending-byte queries, partial reads, EOF, redirection, and bad descriptor versus non-terminal errors. It does not implement or prove an interactive PTY, shell, terminal resizing, or the VS Code terminal.

## Integration

On the laptop in the *existing authorized Scion isolated worktree*, place the source under `tests/terminal/streams.c`. Build with the project's verified Darwin ARM64 Clang/lld and the currently selected guest libSystem, following `tests/windows-arm64/run.ps1` conventions; run the Mach-O with the actual native ARM64 Scion host using a clean synthetic environment, bounded timeout, and capture stdout/stderr and exit status. Expected fully compatible result is `STREAMS: 21/21 passed; interactive PTY not tested` and exit 0. Do not convert known failures into passes; fix relevant POSIX errno semantics safely and re-run separately. This is a regression fixture, not a completed runtime fix.

A sample cross-compile, using project-local include paths and a separately built Scion guest library, is:

```
clang --no-default-config -target arm64-apple-macos11 -isystem "$REPO/sdk/include" -isysroot "$REPO/sdk/darwin" -O2 -c tests/terminal/streams.c -o streams.o
ld.lld -flavor darwin -arch arm64 -platform_version macos 11.0 11.0 -o streams streams.o "$SCION_GUEST_LIB/libSystem.B.dylib"
```

No SDK, library binary, user data or logs are included in this handoff.

## Native checkpoint (not final)

An authorized native Windows ARM64 run of the original 21-check fixture
passed 19/21. Both failures were the documented invalid descriptor cases:
`isatty(-1)` and `ioctl(-1,TIOCGWINSZ)` returned ENOTTY rather than EBADF.
All ordinary pipe, FIONREAD, EOF and stdout redirection assertions passed.
The integrated guest library distinguishes invalid and closed descriptors (EBADF) from ordinary non-terminal descriptors (ENOTTY). All 23 updated fixture assertions passed natively on Windows ARM64. No PTY, window size, interactive shell, or integrated VS Code terminal is claimed.
