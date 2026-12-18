# Local FSEvents on Windows ARM64

`libScionFSEvents.dylib` supplies live path notifications through the public
[Darwin stream API](https://developer.apple.com/documentation/coreservices/file_system_events).
It uses the native host's `_scion_fsevents` bridge. The bridge opens a directory
handle with `FILE_LIST_DIRECTORY` and submits overlapped
[`ReadDirectoryChangesExW`](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-readdirectorychangesexw)
requests on local NTFS. It reads names and change metadata only.

## Scope and behavior

- A client supplies absolute guest paths. Starting a stream requires existing,
  local paths below the process working directory or home directory. It rejects
  whole drives, whole home directories, UNC shares and reparse point roots.
  For a single file, the host opens its approved parent nonrecursively and
  filters the results to that file. A failed path cancels the entire start.
- Directory watches include descendants. A root that moves is retired.
  With `WatchRoot`, the guest reports a root change with event ID zero.
  A queue overflow signals that a rescan is necessary.
- One guest reader per running stream passes a single event at a time to a
  selected NSRunLoop mode or dispatch queue. Both UTF-8 names and CFArray
  names work. The host never executes an arbitrary guest callback.
  Stop cancels pending I/O and suppresses outstanding callbacks. Starting
  again opens new watches. Invalidation is permanent.
- Each process can run up to 16 streams with 32 paths each. Each path has
  a 32 KiB host buffer. At most one callback per stream awaits delivery.

## Limits

Use `kFSEventStreamEventIdSinceNow` for live events. IDs are process-local.
There is no historical journal, replay across stops, device-relative stream,
process attribution, or journal purge. The supplement rejects unsupported
create flags, including ignore-self, mark-self and extended data. It sends
changes as they arrive, without macOS latency batching, and schedules one
queue or one run-loop mode per stream. Windows metadata changes may be
reported as modifications. This scope restriction is specific to the watcher.
Scion does not sandbox other file operations.

## Build and test

Use a private stage containing an ARM64 host built with
`src/arm64_fsevents.cpp` and its matching guest libraries. From the repo root,
set `$stage` to that directory, then run these commands in PowerShell 7.

```powershell
$out = Join-Path $stage 'fsevents'
./compat/arm64-fsevents/build.ps1 -LlvmBin "$env:LLVM_MINGW/bin" -GuestLib "$stage/lib" -Out $out -Test
Copy-Item -LiteralPath "$out/libScionFSEvents.dylib" -Destination "$stage/lib" -Force
./tests/windows-arm64/run.ps1 -Llvm $env:LLVM_MINGW -Scion "$stage/scion.exe" -NoGui -Supplements
```

The `fsevents` fixture checks dynamic lookup, two roots, recursive delivery,
creation, writing, rename pairs, deletion, callback cancellation and context
ownership. It also checks queue delivery for a single file, root moves, and
rejection of missing paths and drive roots. All changes stay in fresh test
directories under the test runner's working directory.
