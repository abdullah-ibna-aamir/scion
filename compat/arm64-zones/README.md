# ARM64 guest malloc zones

This supplement fills gaps in Scion's ARM64 guest libSystem. It uses the guest allocator for storage. Chromium registers a delegating zone, removes the old default zone and expects the new zone at slot zero. Removing a zone moves the last registered zone into the vacated slot. The test exercises that sequence and verifies zeroing, alignment, reallocation, bookkeeping, overflow and destruction.

## Build and test

Run from the repository root with LLVM for Windows ARM64. The guest library directory must already contain Scion's libSystem.B.dylib. The linker uses its Darwin driver and clang targets arm64-apple-macos11. The test build also runs a Windows ARM64 copy of the fixture.

~~~powershell
.\compat\arm64-zones\build.ps1 -LlvmBin $llvmBin -GuestLib .\bin\lib -Out .\out\zones -Test
Copy-Item .\out\zones\libScionZones.dylib .\bin\lib\
.\bin\scion.exe .\out\zones\zone-test
~~~

The host loads libScionZones.dylib after libSystem.B.dylib. The two pre-existing zone exports in libSystem must point to the new library. Other symbols are available through the loader's fallback search. No guest-side constructors are required.

## Scope

- Up to 256 zones, in-process enumeration with a per-thread snapshot valid until that thread's next call. Remote tasks and custom memory readers return an error.
- The built-in zones advertise version 6. Zone callbacks support aligned allocations, block-size probes for tracked blocks, basic statistics and freeing live blocks during destruction. The purgeable zone has independent identity. It has no VM purge policy.
- Ordinary libSystem malloc calls still use Scion's original allocator. Pointers outside the explicit zone registry retain Scion's default-zone convention. Use matching zone allocation and release functions for zone-tracked storage. Ordinary free does not update the supplement's records.
- Initial memory reservations, most introspection callbacks, allocation flags and pressure policies remain unsupported. No cross-process memory access, permissions or sandbox behavior are changed.

Field offsets follow the [public malloc zone ABI](https://github.com/apple-oss-distributions/libmalloc/blob/main/include/malloc/malloc.h).
