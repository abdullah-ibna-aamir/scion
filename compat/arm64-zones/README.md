# ARM64 guest malloc zones

This supplement fills gaps in Scion's ARM64 guest libSystem. It uses the guest allocator for storage. Chromium registers a delegating zone, removes the old default zone and expects the new zone at slot zero. Removing a zone moves the last registered zone into the vacated slot. The test exercises that sequence and verifies zeroing, alignment, reallocation, bookkeeping, overflow and destruction.

## Build and test

Run from the repository root with LLVM for Windows ARM64. The guest library directory must already contain Scion's libSystem.B.dylib. The linker uses its Darwin driver and clang targets arm64-apple-macos11. The test build also runs a Windows ARM64 copy of the fixture.

~~~powershell
.\compat\arm64-zones\build.ps1 -LlvmBin $llvmBin -GuestLib .\bin\lib -Out .\out\zones -Test
Copy-Item .\out\zones\libScionZones.dylib .\bin\lib\
.\bin\scion.exe .\out\zones\zone-test
.\bin\scion.exe .\out\zones\locks-test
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
