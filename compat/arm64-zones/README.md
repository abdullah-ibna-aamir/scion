# ARM64 guest malloc zones

This supplement fills gaps in Scion's ARM64 guest libSystem. It uses the guest allocator for storage. Chromium registers a delegating zone, removes the old default zone and expects the new zone at slot zero. Removing a zone moves the last registered zone into the vacated slot. The test exercises that sequence and verifies zeroing, alignment, reallocation, bookkeeping, overflow and destruction.

## Build and test

Run from the repository root with LLVM for Windows ARM64. The guest library directory must already contain Scion's libSystem.B.dylib. The linker uses its Darwin driver and clang targets arm64-apple-macos11. The test build also runs a Windows ARM64 copy of the fixture.

~~~powershell
.\compat\arm64-zones\build.ps1 -LlvmBin $llvmBin -GuestLib .\bin\lib -Out .\out\zones -Test
Copy-Item .\out\zones\libScionZones.dylib .\bin\lib\
.\bin\scion.exe .\out\zones\zone-test
.\bin\scion.exe .\out\zones\locks-test
.\bin\scion.exe .\out\zones\darwin-test
.\bin\scion.exe .\out\zones\policy-test
~~~

The host loads libScionZones.dylib after libSystem.B.dylib. The two pre-existing zone exports in libSystem must point to the new library. Other symbols are available through the loader's fallback search. No guest-side constructors are required.

## Scope

- Up to 256 zones, in-process enumeration with a per-thread snapshot valid until that thread's next call. Remote tasks and custom memory readers return an error.
- The built-in zones advertise version 6. Zone callbacks support aligned allocations, block-size probes for tracked blocks, basic statistics and freeing live blocks during destruction. The purgeable zone has independent identity. It has no VM purge policy.
- Ordinary libSystem malloc calls still use Scion's original allocator. Pointers outside the explicit zone registry retain Scion's default-zone convention. Use matching zone allocation and release functions for zone-tracked storage. Ordinary free does not update the supplement's records.
- Initial memory reservations, most introspection callbacks, allocation flags and pressure policies remain unsupported. No cross-process memory access, permissions or sandbox behavior are changed.

Field offsets follow the [public malloc zone ABI](https://github.com/apple-oss-distributions/libmalloc/blob/main/include/malloc/malloc.h).

## Advisory file locks

The native ARM64 host and this supplement must be built together. The guest forwards Darwin locking requests to the host and preserves the original variadic calling convention for the remaining libSystem commands. The host identifies a regular file by its Windows volume serial number and file ID. Two Scion processes under the same Windows user and session coordinate through a user-only shared table. Ordinary reads and writes remain possible while holding a lock.

- F_GETLK reports the first conflicting byte range, lock type and process ID. F_SETLK fails immediately on a conflict. F_SETLKW waits and retries, releasing the descriptor table mutex between attempts. Shared and exclusive ranges support SEEK_SET, SEEK_CUR, SEEK_END, negative lengths, partial unlocks and a zero length through EOF.
- Closing any descriptor opened on the same file releases that process's POSIX locks. Whole-file flock locks belong to an open file description and survive until its last duplicate closes. A contended, blocking flock upgrade releases its old shared lock while waiting for exclusive access. The host checks process creation time as well as the PID when reclaiming abandoned locks.
- Each file supports 256 ranges after adjacent equal ranges are merged. Exceeding this limit returns ENOLCK and leaves earlier locks intact. Locking requires a regular file opened through the native host with a stable file ID. Pipes, directories and descriptors imported without open-description metadata are unsupported.
- The table coordinates Scion guests only. Native Windows programs, other users, other sessions and remote machines do not participate. Keep a database private to one such group. The adapter has no deadlock detection or signal interruption support for blocking waits.

The locks-test fixture starts Mach-O children that independently reopen a temporary file. It covers SQLite-style pending, reserved and shared byte ranges, contention, conflict reporting, range splitting and merging, capacity, process exit, blocking acquisition and duplicate descriptors. A passing run prints LOCKS OK. It tests the locking protocol independently of SQLite.

## Scheduler

The guest implements [Mach thread_switch](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/syscall_subr.c) with a Windows scheduler yield, a temporary priority reduction or a timed wait. WAIT uses milliseconds and DISPATCH_CONTENTION uses microseconds. Windows timer granularity can extend a wait. DEPRESS lowers the caller's priority to at most BELOW_NORMAL for one [SwitchToThread](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-switchtothread) call, then restores the original priority. Windows has no separate deadline for this temporary reduction.

The scheduler chooses the next thread. There is no directed handoff. The private OS-lock operations return KERN_NOT_SUPPORTED for a nonzero owner because Scion cannot boost its I/O priority. The darwin-test fixture covers yields, wait duration and rejected options.

## Windows worker isolation and policy transport

The optional Windows isolation probe starts trusted Mach-O helpers under an independently verified low-privilege AppContainer token and job restrictions. The browser remains trusted. The Windows backend applies the same restrictive worker policy to every accepted role. This supports neither arbitrary Apple Seatbelt policies nor all of the resources permitted by those policies. An inherited handle retains its existing access rights. A private home directory by itself provides no process isolation.

The guest recognizes nine complete default-deny source fingerprints across the tested Electron 40, Electron 43 and Chromium 159 frameworks. Each fingerprint covers the common and role-specific sources. The adapter checks the source syntax, exact SHA-256, expected parameter names and count, boolean and numeric fields, bundle-relative helper path and bounded directory paths. It accepts a narrow set of parameter layouts, including a single network storage directory. A different build, a changed profile or an unknown parameter can cause refusal.

For a renderer, the browser's sandbox_compile_string serializes an approved request into the 104-byte Scion record defined in policy.h. The [Chromium serializer](https://github.com/chromium/chromium/blob/main/sandbox/mac/sandbox_serializer.cc) can carry those bytes to sandbox_apply. The broker must separately approve the record and the receiving host must match its pinned copy. For GPU and network workers, sandbox_init_with_parameters validates source directly. The record contains fixed metadata, a full source digest and a digest of the parameters in schema order. No source strings, paths or names are sent through this record. The record is private to Scion. It cannot grant permissions or establish identity.

Only the native backend can confirm enforcement in the actual worker. It checks the process role, OS parent PID, verified package token and job state. The guest reports a sandboxed process only after that confirmation. Ordinary hosts, absent hooks, unmatched policies and unsupported checks fail with ENOTSUP (45). The two environment markers are diagnostic routing hints and are insufficient for approval.

Run policy-test outside the isolated probe. Optional arguments are the paths to original framework executables. The fixture reads the common and role-specific source fragments without launching or modifying those files. It checks all three role fingerprints using synthetic parameters, then rejects changed inputs and attempts to apply them without enforcement.

## Sandbox diagnostics for developers

The developer probe sets SCION_CHILD_DIAGNOSTICS=1. In this mode the sandbox adapter adds a line marked [scion:sandbox] to standard error for each failed compilation or installation call. The line identifies the process, API, input type, parameter count, source byte count, SHA-256 digest and error code. It omits policy text, paths, parameter names and values. The digest covers the source alone, so matching digests do not imply identical permissions.

The adapter reads at most 64 KiB looking for a complete NUL-terminated source string and counts at most 256 pairs in an external parameter list. It uses the recorded count for a local parameter object. A count of -1 means the information was inaccessible or outside the limit. Compiled and opaque inputs are never hashed. The darwin-test fixture checks the opt-in behavior, redaction, digest, read limits, malformed pointers and continued refusal.
