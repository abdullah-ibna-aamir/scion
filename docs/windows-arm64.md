# Scion on Windows ARM64

See [Electron and Visual Studio Code](windows-arm64-electron.md) for verified command-line support, desktop limitations and isolated worker probes.

This branch adds a native Windows ARM64 backend to Scion. A Windows ARM64 host loads the arm64 Mach-O slice of a macOS program, binds its imports and runs its instructions on the CPU. The host uses Scion's Objective-C runtime, guest libraries and Windows UI bridge. Intel-only and arm64e-only programs are unsupported.

## Try a trusted bundle

Follow [the packaging instructions](packaging-windows-arm64.md) to build the portable folder. Open Hex Fiend.exe to start the original Hex Fiend application with a 256-byte sample. The Windows launcher supplies a file path and a separate guest profile. It contains no hex editor. Drag a disposable copy of another local file onto that executable to try it.

Use scion.exe for other extracted applications. A raw DMG is a disk image. The loader expects a Mach-O executable or an extracted .app directory.

~~~powershell
.\bin\Scion-Windows-ARM64\scion.exe 'D:\Apps\Example.app'
~~~

Programs execute with the Windows user's permissions. Scion does not isolate an untrusted program, enforce the Apple sandbox or verify code signatures. Keep diagnostics local. File paths, window titles and application output may contain personal information.

## Diagnose startup

The probe creates a fresh profile, restricts inherited environment variables, collects output and requests that Scion's AppKit report windows after three seconds. It bounds the run with a timeout. A program with its own message loop may never use this reporting path.

~~~powershell
.\scripts\probe-win-arm64.ps1 -Scion '.\bin\Scion-Windows-ARM64\scion.exe' -App 'D:\Apps\Example.app'
~~~

The result separates the imports missing at load time from those actually reached during execution. A function name in the export table says nothing about specific behavior. An unresolved import might also remain unused. Test real workflows for every target.

Use `-WindowReportSeconds 15` for a longer startup test. Zero disables the AppKit timer and leaves the external timeout in place. A process that returns zero with no visible windows fails the window check. The report records unrecognized Objective-C selectors and Mach errors separately from missing imports. Child exit diagnostics are best effort because abrupt termination can stop a child before it reports its status.

## Implementation notes

* The native backend translates Darwin thread-local pointer reads to Windows TLS loads in mapped memory. Direct Darwin syscall instructions trap. The loader binds symbols, including Objective-C metadata, in memory. It never saves a patched app binary.
* Windows ARM64 and Darwin ARM64 agree on the small set of fixed-arity host calls used by this backend. Variadic calls, blocks and most Objective-C dispatch stay inside guest libraries.
* Normal Darwin ARM64 pages are 16 KiB. Anonymous allocations track partial unmaps within Windows reservations. Named shared views have separate send rights and protection checks. Replication of immutable executable pages is supported for a reserved destination. General writable remapping remains unsupported.
* The release libraries are drawn from Scion v0.4.1. The build recompiles Foundation and AppKit, then adds guest libraries for memory zones, Core Foundation, bundle APIs, local Mach messages and run loops. Some libraries are universal binaries. Only the ARM64 slice runs here.
* The optional .app.scion-links file records verified internal bundle paths for filesystems without HFS+ links. It supports opening paths under directory aliases. It does not reproduce macOS directory enumeration or readlink for those virtual names.
* A startup diagnostic can set `SCION_TRACE=parent` to limit verbose loading logs to the parent, `SCION_CHILD_DIAGNOSTICS=1` for child runtime errors or `SCION_TRACE_ERRORS=1` for host call failures. Traces are local developer data and may contain paths or app output.
* The host uses a separate stack reservation allowance for the main guest guard. The zone registry owns over-aligned allocations and tracks their base pointers for resizing and release.
* Shared file mappings use Windows section objects. The requested bytes must be within the file. Bounds and permissions remain in force after partial unmaps. Windows can restrict resizing a mapped file. Shared executable views and MS_INVALIDATE are unsupported.
* Darwin file locks arbitrate between Scion processes in the same Windows user session. Native Windows programs do not participate. Keep each test profile private to the emulator.
* [Child processes](../compat/arm64-spawn/README.md) receive explicit handle grants. [Mach messages](../compat/arm64-ports/README.md) can carry reply rights and memory entries within one process. Parent-child communication is limited to inline messages and a one-time reply. Cross-process descriptors, authenticated audit tokens and general Mach RPC remain unsupported.
* The Secure Transport client uses Schannel over guest callbacks. The system validates the server certificate and name. Client certificates, manual trust overrides and custom cipher lists return errors. The automated fixture uses in-memory callbacks and needs no network.
* The host leaves default URL associations unchanged. Registration requests return an error to the caller.

## Scope

Hex Fiend is the first end-to-end test. Opening an existing file, selecting one byte, replacing it and saving were verified against the file on disk. Plugins, every menu action, large files and data recovery are untested.

ChatGPT for macOS 26.1215.22330 is a diagnostic target. Its original launcher loads the Codex Framework, starts Chromium and Node, opens its resources, spawns Mac helpers and can display startup errors. A local initialization request to the original command-line helper succeeded over standard input and output. A longer desktop probe reached Chromium's fatal GPU startup check after repeated helper failures. Graphics and network helpers reported failed sandbox initialization. A three-second run may exit with zero windows before this failure.

The desktop app is unusable at this stage. Login, messaging and Mac-specific features have not been tested. Darwin sandbox policy enforcement, Apple code identities, protected Mach audit trailers and Keychain services are unavailable. The package excludes ChatGPT and all of its helpers.

AppKit supports in-process accessibility references, a subset of per-thread layer transactions, bitmap selection and drawing, and named color spaces with limited SDR conversion. The graphics helpers cannot supply a remote compositing surface. The spell checker uses the installed Windows spelling providers. User interface dictionaries, global keyboard monitoring, biometric prompts and an interactive correction popover are outside the tested feature set.

For a trusted extracted copy, run the [local server check](../tests/windows-arm64/probe-app-server.ps1) independently of the desktop diagnostic. It starts a disposable profile, sends an initialization exchange, closes standard input and checks the exit status. It sends no chat messages.

~~~powershell
$bundle = 'D:\Apps\ChatGPT.app'
$hostExe = '.\bin\Scion-Windows-ARM64\scion.exe'
$cli = Join-Path $bundle 'Contents\Resources\codex-cli\CodexCLI.app\Contents\MacOS\codex'
.\tests\windows-arm64\probe-app-server.ps1 -Scion $hostExe -Executable $cli
~~~

Run the [native host and guest tests](../tests/windows-arm64/README.md) before and after changing the runtime.
