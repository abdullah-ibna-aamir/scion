# Local Mach ports and semaphores

The ARM64 guest library keeps port rights and message queues in the current Scion process. Guest pthread conditions use Windows WaitOnAddress. A waiter rechecks its port name after every wake and uses Scion's monotonic clock to enforce deadlines.

## Build and test

Run from the repository root in PowerShell. Set `$llvm` to LLVM's bin directory and `$stage` to a disposable native Scion build containing the guest libraries. Stop guest applications before replacing any library.

~~~powershell
$out = 'out/ports'
./compat/arm64-ports/build.ps1 -LlvmBin $llvm -GuestLib "$stage/lib" -Out $out -Test
Copy-Item "$out/libScionPorts.dylib" "$stage/lib" -Force
& "$stage/scion.exe" (Resolve-Path "$out/ports-test").Path
~~~

The host redirects libSystem's existing Mach port, message and semaphore entry points to the same table. Rebuild the native host when updating from an older version. The standalone [memory regression](../../tests/windows-arm64/memory.c) also checks the Windows shared-section bridge.

## Scope

- Up to 4,096 local entries, including port sets, dead names and FIFO or LIFO semaphores. A receive right may belong to one port set.
- Inline one-way FIFO messages support blocking waits, finite timeouts, non-consuming peeks, default and sequence-number trailers, and separate receive buffers. Each message is at most 1 MiB. Queues share a 16 MiB budget.
- The [Chromium WaitableEvent](https://raw.githubusercontent.com/chromium/chromium/main/base/synchronization/waitable_event_apple.cc) and [message pump](https://raw.githubusercontent.com/chromium/chromium/main/base/message_loop/message_pump_kqueue.cc) use kevent64. It monitors local Mach port readiness, receives inline messages directly into registered buffers and handles relative timers and user events. The underlying Scion kevent handles socket reads, writes and wakeups. Only enabled Windows pipe readers need periodic checks. Their interval starts at 2 ms and doubles up to 64 ms while idle.
- On a current native host, each queue has a generation number that prevents stale watches from writing into an old buffer after descriptor reuse. Older hosts without this API support single-call waits only. The adapter accepts queue descriptors below 4,096 and reserves the underlying kevent user signal for internal wakeups. Absolute timers, process and filesystem watchers, and write readiness on anonymous pipes remain unsupported. Set `SCION_KQUEUE_TRACE=1` to trace changes and error numbers.
- Local names use 0x50000000 through 0x5fffffff. Reference changes for Windows-backed memory entries in 0x60000000 through 0x6fffffff forward to the host. The table never exposes Windows handles.
- Cross-process messaging, Mach RPC, reply rights, vouchers, out-of-line descriptors, protected sender identity and audit trailers, launchd and kernel notifications are unavailable. Bootstrap lookup reports an unknown service. No macOS sandbox or security service is implemented here.

The relevant contracts are in [XNU port types](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/osfmk/mach/port.h), [mach_port_peek](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/osfmk/ipc/mach_port.c), [message calls](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/libsyscall/mach/mach_msg.c) and [semaphore waits](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/osfmk/kern/sync_sema.c).
