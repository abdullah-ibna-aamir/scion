# Scion terminal stream prerequisite regression

Original source at `terminal_streams.c`, independent of the low-level Electron startup issue. Uses only public POSIX stream/terminal calls and two anonymous pipes, no existing personal files, no clipboard, no network or changes to security settings.

## Scope and status

21 distinct checks: ordinary pipe round trip, pending-byte query, partial reads, EOF after close, redirected stdout byte integrity, `isatty` and `TIOCGWINSZ` behavior for pipe/invalid descriptors. Cross-compiled and linked as ARM64 Mach-O using a previously built Scion `libSystem.B.dylib` on the cloud; 21/21 passed natively on Linux as a reference baseline. **Not run on Windows ARM64/Scion.** The current source's Windows host `hc_isatty` returns zero for invalid descriptors and guest `isatty` unconditionally maps zero to ENOTTY, so invalid fd EBADF check is expected to fail on Scion. Guest `ioctl` has no TIOCGWINSZ handling and returns ENOTTY even on invalid descriptors, so the invalid fd ioctl EBADF check is also expected to fail. These are predictions from source reading, not claimed measurements. Pipe FIONREAD and redirected output are subject to actual runtime verification.

This test does not implement or prove any PTY, terminal interactive mode, terminal resize, child shell, VS Code terminal, or VS Code workbench behavior. Existing Scion `tests/c/spawn.c` separately covers stdin/stdout via a spawned fixture and shell echo, but we did not run it here. `TIOCGETA` in guest currently returns zeroed attributes on reported terminals; passing it is not proof of terminal mode semantics.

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
This WIP branch changes guest error selection to distinguish a bad descriptor
from a valid non-terminal descriptor and adds two closed-descriptor checks.
The revised 23-case source has **not** been built or run** on the device.
No PTY, window size, interactive shell or real VS Code terminal support is
claimed. Rebuild and independently test the documented ordinary API behavior
before merging this pending work.
