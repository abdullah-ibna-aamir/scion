# Windows ARM64 child descriptors

The native ARM64 host applies Darwin `posix_spawn` file actions in order. `STARTUPINFOEXW` limits inherited Windows handles to those selected for the child. When the list is empty the host disables handle inheritance. Each destination gets its own handle, so closing one child descriptor leaves other duplicates usable.

Ordinary launches keep standard input, output and error. A launch with `POSIX_SPAWN_CLOEXEC_DEFAULT` starts with no inherited descriptors unless file actions request them. Mach-O children can receive explicit files and pipes at descriptor numbers 0 through 16383 using `addopen`, `adddup2` and `addinherit_np`. Subsequent `addclose` actions remove them. Unlisted descriptors above 2 remain private even without that flag. This is a limited compatibility implementation. Guest `fcntl(F_SETFD)` does not yet track close-on-exec state.

Only a Scion Mach-O child consumes the temporary `SCION_SPAWN_FDS` startup map. The parent removes caller-provided startup keys case-insensitively. The child checks the handle type and inheritance flag, clears that flag, then removes the map before starting guest code. The map is limited to 32766 bytes. The private `SCION_RAW_ARGS` marker keeps the Darwin executable path and subsequent arguments intact, including spaces in guest paths. The guest never sees these startup keys.

## Socketpairs

Up to 256 explicit stream or datagram socketpair descriptors can be forwarded to one Mach-O child, including standard input and output. Only sockets created by Scion's socketpair implementation qualify. The host uses [WSADuplicateSocketW](https://learn.microsoft.com/en-us/windows/win32/api/winsock2/nf-winsock2-wsaduplicatesocketw) for the new child PID while the child is suspended. The child receives the provider information in an anonymous read-only mapping, recreates each endpoint with [WSASocketW](https://learn.microsoft.com/en-us/windows/win32/api/winsock2/nf-winsock2-wsasocketw), and releases the mapping before running guest code.

The child inherits the initial nonblocking mode. Multiple child descriptors for one endpoint share socket state and ownership. Scion records nonblocking flags separately in each process, so later changes in one process may leave the cached flag in another process stale. The Windows host implements these local pairs over loopback.

Windows PE programs receive only ordinary standard handles. Explicit high descriptors for PE children, socketpairs for PE children, unrelated network sockets, directories, kqueues, and relative opens following a working directory change return Darwin `ENOTSUP`. See [parent and child Mach IPC](../arm64-ports/README.md) for the separate service transport.

## Verification

Run in PowerShell from the Scion repository root. Set `$llvm` to the extracted ARM64 LLVM-MinGW folder and `$stage` to a native Scion build with a sibling `lib` directory.

~~~powershell
$out = 'out/spawn'
./compat/arm64-spawn/build.ps1 -LlvmBin "$llvm/bin" -GuestLib "$stage/lib" -Out $out
$hostExe = (Resolve-Path "$stage/scion.exe").Path
$guest = (Resolve-Path "$out/spawn-test").Path
& "$out/handle-test.exe" $hostExe $guest
if ($LASTEXITCODE -ne 0) { throw "Spawn verification failed ($LASTEXITCODE)" }
~~~

The native launcher first confirms a baseline child can see an inheritable read-only handle to its own executable. It then starts Scion with that handle still inheritable. The Mach-O test spawns a native grandchild which must be unable to see the same file object. The probe compares volume and file identifiers, so a reused Windows handle value does not count as a leak.

The same invocation exercises Mach-O self-spawn, chained descriptor changes, two-way pipe traffic, EOF, a duplicated `/dev/zero`, environment filtering, a rejected closed source and an empty descriptor set. It also checks socketpair standard streams, duplicated datagram endpoints, nonblocking mode, argument preservation and rejection of an ordinary network socket. Expect `HANDLE FILTER OK`, `SPAWN OK`, `SOCKETPAIR SPAWN OK` and `INHERITANCE OK`. Run `& $hostExe $guest` for only the Mach-O checks.

The probe intentionally grants its baseline process an extra handle. Use a disposable test directory and a trusted build. Restricted handle inheritance does not sandbox guest code.
