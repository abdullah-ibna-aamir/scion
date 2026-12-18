# Scion on Windows ARM64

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

## Implementation notes

* The native backend translates Darwin thread-local pointer reads to Windows TLS loads in mapped memory. Direct Darwin syscall instructions trap. The loader binds symbols, including Objective-C metadata, in memory. It never saves a patched app binary.
* Windows ARM64 and Darwin ARM64 agree on the small set of fixed-arity host calls used by this backend. Variadic calls, blocks and most Objective-C dispatch stay inside guest libraries.
* Normal Darwin ARM64 pages are 16 KiB. Anonymous allocations track partial unmaps within Windows reservations. Named shared views have separate send rights and protection checks. Replication of immutable executable pages is supported for a reserved destination. General writable remapping remains unsupported.
* The release libraries are drawn from Scion v0.4.1. The build recompiles Foundation and AppKit, then adds guest libraries for memory zones, Core Foundation, bundle APIs, local Mach messages and run loops. Some libraries are universal binaries. Only the ARM64 slice runs here.
* The optional .app.scion-links file records verified internal bundle paths for filesystems without HFS+ links. It supports opening paths under directory aliases. It does not reproduce macOS directory enumeration or readlink for those virtual names.

## Scope

Hex Fiend is the first end-to-end test. Opening an existing file, selecting one byte, replacing it and saving were verified against the file on disk. Plugins, every menu action, large files and data recovery are untested.

The macOS ChatGPT application is a much larger target. Its launcher and embedded Codex Framework run through part of Chromium and Node initialization. A window, authentication, messaging and macOS-only features have not been demonstrated. The application is not included. The Windows port still lacks cross-process Mach services, macOS security services, comprehensive graphics and framework coverage, and full POSIX semantics. Missing platform services should return errors rather than invented identities or permissions.

Run the [native host and guest tests](../tests/windows-arm64/README.md) before and after changing the runtime.
