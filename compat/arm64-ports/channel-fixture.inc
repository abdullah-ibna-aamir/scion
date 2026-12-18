/* A parent/child Mach-style rendezvous using only fresh fixture-owned
 * memory, ports and local Scion IPC. Each child receives a separate channel. */
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach/mig.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern mach_port_t bootstrap_port;
extern kern_return_t bootstrap_look_up(mach_port_t, const char *, mach_port_t *);
extern kern_return_t bootstrap_check_in(mach_port_t, const char *, mach_port_t *);
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL channel %d: %s\n", __LINE__, #x); return 1; } } while (0)

enum {
    timeout = 4000, page = 16384, span = 2 * page, rw = VM_PROT_READ | VM_PROT_WRITE,
    receiveFlags = MACH_RCV_MSG | MACH_RCV_TIMEOUT | MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT),
    sendFlags = MACH_SEND_MSG | MACH_SEND_TIMEOUT,
    requestID = 1101, mixedID, helloID, memoryID, pendingID, replyID, liveID, grantID,
    peerTaskID, checkedID, doneID
};
typedef struct {
    mach_msg_header_t h;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t ports[3];
} Transfer;
typedef struct {
    mach_msg_header_t h;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t port;
} Pending;
typedef struct {
    mach_msg_header_t h;
    uint32_t marker[4];
} Inline;
typedef struct { Transfer data; mach_msg_audit_trailer_t audit; } TransferReceipt;
typedef struct { Pending data; mach_msg_audit_trailer_t audit; } PendingReceipt;
typedef struct { Inline data; mach_msg_audit_trailer_t audit; } InlineReceipt;
typedef struct { mach_msg_header_t h; mach_msg_audit_trailer_t audit; } HelloReceipt;

_Static_assert(sizeof(mach_msg_header_t) == 24, "Darwin Mach header");
_Static_assert(sizeof(Pending) == 40 && sizeof(Inline) == 40, "queued messages");
_Static_assert(sizeof(Transfer) == 64, "two memory entries and a receive right");

static mach_msg_port_descriptor_t desc(mach_port_t port, unsigned how) {
    return (mach_msg_port_descriptor_t){ .name = port, .type = MACH_MSG_PORT_DESCRIPTOR, .disposition = how };
}
static int submit(mach_msg_header_t *message) {
    return mach_msg(message, sendFlags, message->msgh_size, 0, 0, timeout, 0);
}
static int receive(mach_port_t port, mach_msg_header_t *message, unsigned capacity) {
    return mach_msg(message, receiveFlags, 0, capacity, port, timeout, 0);
}
static int send_inline(mach_port_t port, unsigned how, int id) {
    Inline out = { .h = { .msgh_bits=MACH_MSGH_BITS(how, 0), .msgh_size=sizeof(out),
                          .msgh_remote_port=port, .msgh_id=id },
                   .marker = { 0x13572468, (uint32_t)id, 0xfffefdfc, 0x89abcdef } };
    return submit(&out.h);
}
static int expect_inline(mach_port_t port, pid_t sender, int id) {
    InlineReceipt in = {0};
    CHECK(!receive(port, &in.data.h, sizeof(in)));
    CHECK(in.data.h.msgh_size == sizeof(Inline) && in.data.h.msgh_id == id);
    CHECK(!MACH_MSGH_BITS_IS_COMPLEX(in.data.h.msgh_bits) && !in.data.h.msgh_remote_port);
    CHECK(in.audit.msgh_audit.val[5] == (uint32_t)sender);
    const uint32_t expected[] = { 0x13572468, (uint32_t)id, 0xfffefdfc, 0x89abcdef };
    CHECK(!memcmp(in.data.marker, expected, sizeof(expected)));
    return 0;
}
static int map_entry(mach_port_t name, mach_vm_address_t *address) {
    return mach_vm_map(mach_task_self(), address, span, 0, VM_FLAGS_ANYWHERE,
                       name, 0, FALSE, rw, rw, VM_INHERIT_NONE);
}
static int new_entry(mach_port_t *name, mach_vm_address_t *address, unsigned value) {
    memory_object_size_t length = span;
    CHECK(!mach_make_memory_entry_64(mach_task_self(), &length, 0, MAP_MEM_NAMED_CREATE | rw, name, 0));
    CHECK(!map_entry(*name, address));
    volatile unsigned char *bytes = (volatile unsigned char *)*address;
    bytes[0] = value;
    bytes[page] = 0;
    bytes[span - 1] = value + 1;
    return 0;
}
static int use_entry(mach_msg_port_descriptor_t descriptor, unsigned value) {
    CHECK(MACH_PORT_VALID(descriptor.name) && descriptor.type == MACH_MSG_PORT_DESCRIPTOR);
    CHECK(descriptor.disposition == MACH_MSG_TYPE_PORT_SEND);
    mach_vm_address_t address = 0;
    CHECK(!map_entry(descriptor.name, &address));
    volatile unsigned char *bytes = (volatile unsigned char *)address;
    CHECK(bytes[0] == value && bytes[span - 1] == value + 1 && !bytes[page]);
    bytes[page] = value + 2;
    CHECK(!mach_vm_deallocate(mach_task_self(), address, span));
    CHECK(!mach_port_deallocate(mach_task_self(), descriptor.name));
    CHECK(mach_port_deallocate(mach_task_self(), descriptor.name) == KERN_INVALID_NAME);
    return 0;
}
