# ARM64 Core Foundation event sources

This guest extension uses the Scion Foundation run loop and host clock. Version-zero sources use the same scheduling path as NSTimer. A signal records one pending callback and wakes the scheduled loops. The first eligible loop claims the callback. CFMachPort wakes those sources when the [local Mach queue](../arm64-ports/README.md) changes. Message delivery runs on the receiving loop.

## Build and test

Build and stage libScionPorts.dylib first for the Mach integration test. In PowerShell from the repository root, set `$llvm` to LLVM's bin directory and `$stage` to a disposable native Scion build containing its guest libraries.

~~~powershell
$out = 'out/runloop'
./scripts/build-foundation-arm64.ps1 -Llvm (Split-Path $llvm) -GuestDir $stage -Output "$out/foundation"
Copy-Item "$out/foundation/Foundation.dylib" "$stage/lib" -Force
./compat/arm64-runloop/build.ps1 -LlvmBin $llvm -GuestLib "$stage/lib" -Out $out -Test
Copy-Item "$out/libScionRunLoop.dylib" "$stage/lib" -Force
& "$stage/scion.exe" (Resolve-Path "$out/runloop-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/machport-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/power-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/power-events-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/reachability-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/reachability-events-test").Path
~~~

The first fixture exercises common and custom modes, repeated signals, cross-thread wakeups, observers, repeating timers, one-shot timers and context ownership. The second covers pre-queued and worker messages, callback-thread identity, invalidation inside the callback, externally destroyed ports and ownership of borrowed names.

## Timer scheduling

Foundation and libScionRunLoop share the timer registration table. Rebuild and stage both libraries together. A timer may belong to multiple modes of one loop. Removing its final mode preserves the timer and allows registration on another loop. Invalidation detaches every mode and releases the callback. The fixture checks mode-specific removal, migration between threads, order and context queries, cancellation by an earlier callback and nested run loops. The next-fire-date query excludes manual source tickets.

## System power notifications

The power-test fixture opens two Windows suspend/resume subscriptions and verifies source scheduling, deregistration and destruction. For an older host without the power bridge, pass --unsupported to power-test to verify that registration returns zero and clears both outputs. The separate power-events-test executable supplies its own test-only event provider. It delivers 40 alternating events to the real source, checking ordering, callback thread, acknowledgment and cleanup from within a callback. Neither test requests a power transition.

The [IOPMLib](https://github.com/apple-oss-distributions/IOKitUser/blob/main/pwr_mgt.subproj/IOPMLib.h) adapter uses three weak host imports. An open call creates a native subscription. A guest pthread waits for events and signals the registered source. Closing the subscription wakes the worker so that deregistration can join it. Call IODeregisterForSystemPower followed by IONotificationPortDestroy. The existing AppKit implementation provides IOServiceClose.

The adapter reports only [system sleep and completed wake](https://github.com/apple-oss-distributions/xnu/blob/main/iokit/IOKit/IOMessage.h) events. IOAllowPowerChange consumes one acknowledgment token per suspend. Windows controls sleep timing, so acknowledgment does not delay or veto sleep and the callback may run after resume. No early wake, idle-sleep negotiation or hardware control is provided.

## Address reachability

The [SCNetworkReachability](https://github.com/apple-oss-distributions/configd/blob/main/SystemConfiguration.fproj/SCNetworkReachability.h) adapter accepts Darwin IPv4 and IPv6 socket addresses. The weak host import scion_route_reachable consults the local routing table. A route sets the Reachable flag. No route yields a valid zero mask. An unavailable or unsupported query returns false. No packets are sent and route availability alone cannot establish that a service is online.

Scheduling checks the route on the next eligible run-loop turn and every second thereafter. Callbacks run on the scheduled loop for the initial state and subsequent changes. Remove each loop and mode registration before releasing the target. The basic fixture checks IPv4 and IPv6 loopback routes, default-route lookup and callback lifetime. With an older host, pass --unsupported to reachability-test. The separate reachability-events-test supplies deterministic route status changes without touching Windows routing configuration.

## Limits

Scion's observer implementation dispatches before waiting. Precise callback ordering, custom allocators and user-defined version-one source contexts are unavailable. CFMachPort accepts process-local inline queues only. The wrapper owns a name created by CFMachPortCreate. A name supplied to CFMachPortCreateWithPort remains caller-owned.

The ABI declarations follow the public [CFRunLoop](https://raw.githubusercontent.com/swiftlang/swift-corelibs-foundation/main/Sources/CoreFoundation/include/CFRunLoop.h) and [CFMachPort](https://raw.githubusercontent.com/swiftlang/swift-corelibs-foundation/main/Sources/CoreFoundation/include/CFMachPort.h) headers.
