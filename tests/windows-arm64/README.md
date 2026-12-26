# Windows ARM64 smoke tests

Use PowerShell 7 on a Windows ARM64 PC. Set `LLVM_MINGW` to the root of an
extracted LLVM-MinGW distribution with Clang and LLD. Run from the repo root.
The default host is `bin\win-arm64\scion.exe` with its guest libraries in
`bin\win-arm64\lib`. Pass `-Scion` to select a different host.

The dictionary and undo manager regressions require Foundation built from
this checkout. If starting from stock Scion 0.4.1 libraries, prepare a
disposable test host and update its Foundation library first.

```powershell
.\scripts\build-foundation-arm64.ps1
Copy-Item .\out\foundation-arm64\Foundation.dylib .\bin\win-arm64\lib\Foundation.dylib -Force
```

```powershell
# Core command-line tests
.\tests\windows-arm64\run.ps1 -NoGui

# Add a private directory and bidirectional AF_UNIX socket test
.\tests\windows-arm64\run.ps1 -NoGui -LocalSocket

# Also verify process-lock symlinks on machines that allow creating them
.\tests\windows-arm64\run.ps1 -NoGui -LocalSocket -Symlinks

# Add Mach memory and port tests with the current libScionPorts.dylib
.\tests\windows-arm64\run.ps1 -NoGui -LocalSocket -Symlinks -MachMemory

# Check 16 KiB pages, stack guards, shared files, partial unmaps and Mach mappings
.\tests\windows-arm64\run.ps1 -NoGui -Pages

# Full headless suite against a packaged host
.\tests\windows-arm64\run.ps1 -Scion '.\package\scion.exe' -NoGui -LocalSocket -Symlinks -MachMemory -Pages -Supplements

# Also check Auto Layout and AppKit drawing
.\tests\windows-arm64\run.ps1

# Optionally launch a trusted extracted Hex Fiend app with a 256-byte sample
.\tests\windows-arm64\run.ps1 -HexFiend '.\local\Hex Fiend.app'
```

The runner cross-compiles the fixtures from source and checks the Windows
host and compiled Mach-O architectures, native execution trace, expected
output and exit code. Exit codes 37 and 42 are intentional in some cases.
The optional Hex Fiend check uses Scion's GUI test mode to verify a visible
window and one open sample document. Editing and saving require separate
interactive testing. Scion runs guest code with your Windows permissions.

Each run writes `results.json`, stdout, stderr and compiled fixtures in a
new subdirectory of `out\tests-win-arm64`. Use `-OutDir` to change the
parent directory and `-TimeoutSec` to adjust the default 30 seconds per case.

`-Supplements` adds fixtures for Mach ports, dispatch, run loops, CFMachPort,
network configuration, power events, TLS client callbacks, Core Foundation, malloc zones,
file creation, unavailable sandbox policies, process spawning and bundle paths.
The process test uses an inheritable handle to its own executable to verify
that unrelated host handles stay out of a native grandchild. It uses the libraries in
the selected host's lib directory directly. The compiled fixtures and
logs live in the run's `supplements` subdirectory and their results appear
in the same JSON report as the other tests.

The `signal_self` fixture checks sigaction/raise, SA_SIGINFO, signal() dispositions, self-directed pthread_kill and the current native ARM64 cross-thread ENOTSUP boundary. This is not asynchronous-signal or signal-mask support.

### AppKit editor workflow

The normal GUI suite also builds `appkit-editor-smoke.m`. It creates its own
visible, bounded editor window, opens a generated 80-line UTF-8 file, modifies
the selection, verifies opt-in undo/redo restores text and selection, verifies that scrolling changes the visible offset, invokes
its own save button, checks the edited output, resizes and requires an actual
window paint. The runner independently compares the saved bytes and checks
that the original file was not changed. This does not operate on personal
documents, invoke another app, or inject system-wide input. Expected native
exit 37 and `APPKIT EDITOR OK` with a nonzero paint count.

This is ordinary AppKit editor functionality, not a test of the VS Code
workbench itself.

The accompanying icon fixture uses a small original PNG embedded in its source.
It verifies PNG decoding and two colour samples, 2x drawing into an offscreen
bitmap and transparent margins. It opens no files or windows. Expected native
exit 37 and `APPKIT ICON OK`.

Text-view undo is opt-in and currently uses a view-owned NSUndoManager; edit
history stores affected attributed ranges rather than the whole document.
Disabling undo or resetting the text clears the local history; secure field
editors never keep it. This basic implementation does not yet share a window's
or delegate's undo manager. See the public Apple AppKit undo guide:
https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/UndoArchitecture/Articles/AppKitUndo.html

The menu hierarchy fixture checks submenu ownership, hidden-ancestor visibility,
explicit and inherited menu appearance, detached and deallocated parent
bookkeeping, and menu action validation and shortcut dispatch. All events are
synthetic and sent only to the fixture's menu objects, not desktop input.
Verified on physical Windows ARM64: 26 named PASS checks, exit 0 and native
direct execution. Expected marker `MENU HIERARCHY OK`.

### Focused ordinary GUI regression

To run only the standalone synthetic AppKit controls, layout, editor, icon,
keyboard and font fixtures (without the unrelated systems or application
stress suites):

```powershell
.\tests\windows-arm64\run.ps1 -Llvm <llvm-directory> -Scion <native-scion.exe> -OutDir <scratch> -OrdinaryGuiOnly
```

The focused mode uses fresh test files and profile, bounded native executions,
and the same test functions as the full suite. It produces `results.json` and
requires each test's expected exit code, marker and direct ARM64 trace.

The named pasteboard fixture uses two private application-local named boards,
not the host/general clipboard. It verifies ordered multi-item writes, type
union, newline-joined text, binary and property-list snapshots, requested class
filtering, URL representations without accessing contents, and independent
board state. Native Windows ARM64: 63 named checks passed, exit 0. Expected
marker `NAMED PASTEBOARD OK`. General/system clipboard, cross-process sharing,
rich text and lazy owners remain outside this fixture.
