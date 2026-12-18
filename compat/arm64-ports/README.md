# Mach ports, parent-child messages and dispatch sources

Each ARM64 guest keeps its own port rights and message queues. A private host channel connects eligible parent and child services. Guest pthread conditions use Windows WaitOnAddress. A waiter rechecks its port name after every wake and uses Scion's monotonic clock to enforce deadlines.

## Build and test

Run from the repository root in PowerShell. Set `$llvm` to LLVM's bin directory and `$stage` to a disposable native Scion build containing the guest libraries. Stop guest applications before replacing any library.

~~~powershell
$out = 'out/ports'
./compat/arm64-ports/build.ps1 -LlvmBin $llvm -GuestLib "$stage/lib" -Out $out -Test
Copy-Item "$out/libScionPorts.dylib" "$stage/lib" -Force
& "$stage/scion.exe" (Resolve-Path "$out/ports-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/dispatch-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/parent-ipc-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/trailer-test").Path
& "$stage/scion.exe" (Resolve-Path "$out/parent-memory-test").Path
./compat/arm64-ports/test-isolated.ps1 -Scion "$stage/scion.exe" -Fixtures $out -Out "$out/isolated"
~~~

The optional isolated test stages read-only copies under a fresh package SID and runs the trailer, memory, channel and relay fixtures with a Windows low-privilege AppContainer child. Each test requires a verified isolated launch and a successful round trip. The regular parent-ipc-test also spawns a grandchild, which is intentionally prohibited in this isolation mode.

## Importance attributes

Following [XNU's port attribute setter](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/ipc/mach_port.c#L1955-L1980), MACH_PORT_IMPORTANCE_RECEIVER and MACH_PORT_DENAP_RECEIVER set the same persistent opt-in bit on a receive right. MPO_IMPORTANCE_RECEIVER sets it at construction. MACH_PORT_RECEIVE_STATUS and MACH_PORT_INFO_EXT report the bit. No vouchers are accepted, the boost count is zero and Windows scheduling priorities are unchanged.

The host redirects libSystem's existing Mach port, message and semaphore entry points to the same table. Rebuild the native host when updating from an older version. The standalone [memory regression](../../tests/windows-arm64/memory.c) also checks the Windows shared-section bridge.

## Port lifecycle notifications

The guest implements [mach_port_request_notification](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/ipc/mach_port.c) for local receive rights. It reserves a send-once message at registration and delivers through the ordinary queue, including kevent64, CF and dispatch wakeups. The [notification payloads](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/notify.h) use Darwin's native layout.

- MACH_NOTIFY_DEAD_NAME reports a receive right that died with outstanding sends. The resulting dead name gains an additional reference for the recipient. A nonzero sync permits immediate delivery for an existing dead name. Deleting the whole watched name yields MACH_NOTIFY_PORT_DELETED.
- MACH_NOTIFY_NO_SENDERS reports the make-send count when the last sender disappears. If no sender exists and the count already meets the sync threshold, delivery is immediate.
- Registration accepts MAKE_SEND_ONCE or MOVE_SEND_ONCE. Replacing or canceling a request returns its previous send-once right. A local client may move it into another registration or a single inline send. Abandoning it generates MACH_NOTIFY_SEND_ONCE automatically. A direct request for that message ID fails.

The implementation rejects requests for port-destroyed rights transfer, send-possible notifications and unsupported objects. Reserved messages count toward the shared memory budget and the hard limit of 1,024 messages per receiver.

## Receive trailers

Receive, peek and EVFILT_MACHPORT accept format-zero [Darwin trailers](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/message.h) through MACH_RCV_TRAILER_CTX. Each queue stores the sender PID separately from the message. A local send uses Scion's getpid. For direct children, the parent captures the PID from the Windows process handle at spawn. The child verifies its OS parent's identity against the inherited process object. A regular launch compares a wait-only handle to the Windows parent. An isolated launch temporarily grants limited process query access to native startup code, which verifies the live handle's PID against the kernel-reported parent of the current process. It replaces that handle with a non-inheritable wait-only duplicate before any guest code runs. Replies use a separate mapping that is read-only in the child. A legacy channel without verified sender metadata cannot supply identity trailers.

The [audit field layout](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_prot.c) uses Scion's fixed guest user and group IDs. The audit user is unset, and session and Darwin PID version fields are zero. These values describe Scion processes only. They convey no Apple signing, security or audit authority. Even locally generated notifications carry the Scion process identity. Sender-provided trailers, MAC labels, access vectors and unavailable identity fields are rejected. Strictly guarded port contexts are withheld.

## Local reply rights and memory messages

A local inline message may carry a MAKE_SEND, COPY_SEND, MOVE_SEND or MAKE_SEND_ONCE reply right. The receiver gains the right on delivery. Probing a queued message with MACH_RCV_LARGE leaves the right in the queue. Discarding the message releases it and fires applicable notifications.

Within a single Scion process, a complex message can carry up to 64 named memory entries using COPY_SEND or MOVE_SEND and an optional inline payload. All rights are checked before queuing. A moved name with no remaining user references cannot be mapped until the receiver takes delivery. The Windows mapping and its access restrictions stay with the entry. A final data descriptor may accompany the ports. A simultaneous reply right is unsupported.

## Bootstrap and direct children

The local bootstrap namespace supports registering and looking up a receive port with a send right. Dynamic check-in can create only service names ending in a dot and the current process's decimal PID. Destroying a receiver removes its published names. Unknown or foreign services remain unavailable.

When supported by the [Windows spawn bridge](../../src/arm64_spawn_ipc.inc), a PID-qualified bootstrap_check_in can also publish the service to subsequently spawned direct Mach-O children. Names may contain ASCII letters, numbers, dots, underscores and hyphens, up to 127 bytes. The host accepts four published services and up to 16 simultaneous service channels per process. Registration remains local if publication is unavailable. Names added by bootstrap_register remain private. Grants do not pass through a child to a grandchild.

The child calls bootstrap_look_up with the exact service name. Its authority comes from the channel granted at spawn. The name alone provides no access. Each channel supports one in-flight transaction. A child sends a one-way COPY_SEND or MOVE_SEND message, optionally supplying a MAKE_SEND_ONCE reply right. The parent receives a local send-once name and can issue one MOVE_SEND_ONCE reply. Both directions allow inline messages of 24 through 65,536 bytes including the header, in multiples of four. The receiver constructs its own local port names. No host handle or guest pointer is interpreted from the payload.

An event-driven guest worker queues received data in the existing local receive path and checks grant liveness. Discarding a reply right generates a send-once notification. Unregistering the service or destroying its receive right revokes access. Reusing a service name grants no authority to previously spawned children.

The parent can use a send-once reply to transfer up to 64 local memory-entry send rights, with the same COPY_SEND and MOVE_SEND rules as a local queue. It validates all entries before committing the move. The parent duplicates only whole-section read or read/write grants into its specific direct child using a private process handle. The child's handle to its parent remains wait-only. Duplicate descriptors acquire separate references to the same child-local name. Imported entries become usable on delivery. A discarded message drops its queued references. Shortened companions and write-only entries are rejected because a Windows section handle would grant more access. A live child may return whole sections issued by the parent broker. The parent resolves each ticket against its own private grants for that child. Foreign handles and rights upgrades fail.

A direct service grant may move one receive right to establish a bidirectional channel. Each direction allows eight queued messages of up to 65,536 bytes each. The parent can transfer memory entries with the initial grant or on the live channel. The child can send its own identity for PID lookup. The parent validates the child against its spawn record. This grants no foreign task control or access to its memory. The channel test covers writes through a transferred memory entry, send rights and PID lookup. The child can also transfer a fresh send right for callbacks. An inline MAKE_SEND handshake establishes the return path.

A parent can transfer an empty port's send and receive rights to two different helpers. Each transfer includes memory entries. The host routes sibling messages using that parent-approved pair and derives the sender PID from the Windows process object. The relay-test executable checks both directions, including memory grants. Pass receive-first as its only argument to test the reverse grant order.

A live channel or local queue supports one final [Mojo-style out-of-line data descriptor](https://github.com/chromium/chromium/blob/main/mojo/core/channel_mac.cc). The sender retains the source mapping. The transport snapshots up to 4 MiB from a readable source and transfers only the bytes. Each direction has one bulk buffer. Delivery creates a separate guest VM allocation that the receiver owns. An undersized receive with MACH_RCV_LARGE leaves the message queued. Discard releases the snapshot. Sender deallocation, multiple data descriptors and out-of-line port arrays are unsupported.

Fileport grants use the 0x70000000 name range. The host restricts transfers to packaged resource types and newly created anonymous scratch files. The receiver obtains a non-inheritable descriptor and cannot forward the fileport to another child. The test-fileport.ps1 script exercises the isolated child path.

The parent-ipc-test fixture launches a child and grandchild copy of the same Mach-O executable. It verifies service isolation, rejected complex requests and oversized messages, receive-buffer retries, one-shot reply delivery, abandonment and dead-name notification after revocation. The trailer test checks sender PIDs in both directions and includes misleading inline bytes to verify they remain ordinary data. The parent memory test exercises shared writable and read-only views created after spawn, atomic failure, repeated aliases, 64-entry batches, retries and discard.

## Dispatch

The dispatch adapter forwards source creation and cancellation to the host-preserved libSystem functions. It uses the original dispatch type objects, target queues, registration handlers, suspension and event coalescing. Local MACH_RECV sources support a zero mask and report queued messages. Destroying the receive right cancels them. CF and dispatch use separate observers.

PROC sources accept only DISPATCH_PROC_EXIT and only for children launched by this Scion process. The current Windows host duplicates a wait-only child handle behind an opaque token. The adapter checks it every 20 ms without consuming the exit status. Cancellation closes the token. The dispatch fixture starts a child copy of itself and checks that waitpid still receives its exit code. An absent host bridge, a foreign PID or an unsupported mask fails creation. Other dispatch source kinds retain upstream Scion behavior.

## Scope

- Up to 4,096 local entries, including port sets, dead names and FIFO or LIFO semaphores. A receive right may belong to one port set.
- Inline one-way FIFO messages support blocking waits, finite timeouts, non-consuming peeks, receive trailers and separate receive buffers. Each message is at most 1 MiB. Queues share a 16 MiB budget.
- The [Chromium WaitableEvent](https://raw.githubusercontent.com/chromium/chromium/main/base/synchronization/waitable_event_apple.cc) and [message pump](https://raw.githubusercontent.com/chromium/chromium/main/base/message_loop/message_pump_kqueue.cc) use kevent64. It monitors local Mach port readiness, receives inline messages directly into registered buffers and handles relative timers and user events. The underlying Scion kevent handles socket reads, writes and wakeups. Only enabled Windows pipe readers need periodic checks. Their interval starts at 2 ms and doubles up to 64 ms while idle.
- On a current native host, each queue has a generation number that prevents stale watches from writing into an old buffer after descriptor reuse. Older hosts without this API support single-call waits only. The adapter accepts queue descriptors below 4,096 and reserves the underlying kevent user signal for internal wakeups. Absolute timers, process and filesystem watchers, and write readiness on anonymous pipes remain unsupported. Set `SCION_KQUEUE_TRACE=1` to trace changes and error numbers.
- Local names use 0x50000000 through 0x5fffffff. Reference changes for Windows-backed memory entries in 0x60000000 through 0x6fffffff forward to the host. The table never exposes Windows handles.
- Other cross-process channels, general Mach RPC, arbitrary rights transfer, nested replies, vouchers, generalized out-of-line transfers, Apple-verified identity, launchd and external kernel notifications are unavailable. No macOS sandbox or security service is implemented here.

The relevant contracts are in [XNU port types](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/osfmk/mach/port.h), [mach_port_peek](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/osfmk/ipc/mach_port.c), [message calls](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/libsyscall/mach/mach_msg.c) and [semaphore waits](https://raw.githubusercontent.com/apple-oss-distributions/xnu/main/osfmk/kern/sync_sema.c).
