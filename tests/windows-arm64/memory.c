/* Mach named entries and Windows section lifetime. Build from the repo root
 * using PowerShell with $llvm set to LLVM's bin directory and $stage set to
 * a native Scion build with the current libScionPorts.dylib installed.
 *
 * New-Item -ItemType Directory -Force out/memory-test | Out-Null
 * & "$llvm/clang.exe" --no-default-config -target arm64-apple-macos11 -isysroot sdk/darwin -isystem sdk/include -O2 -Wall -Wextra -Werror -c tests/windows-arm64/memory.c -o out/memory-test/memory.o
 * & "$llvm/ld.lld.exe" -flavor darwin -arch arm64 -platform_version macos 11.0 11.0 -o out/memory-test/memory out/memory-test/memory.o "$stage/lib/libScionPorts.dylib" "$stage/lib/libSystem.B.dylib" -U _mach_make_memory_entry_64 -U _mach_vm_map -U _vm_map
 * & "$stage/scion.exe" (Resolve-Path out/memory-test/memory).Path
 */
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
#define SUCCESS(x) do { kern_return_t kr = (x); if (kr) { fprintf(stderr, "FAIL %d: %s returned %d\n", \
                       __LINE__, #x, (int)kr); return 1; } } while (0)

static kern_return_t map_entry(mach_port_t entry, mach_vm_address_t *addr,
                               mach_vm_size_t size, mach_vm_offset_t offset, vm_prot_t prot) {
    return mach_vm_map(mach_task_self(), addr, size, 0, VM_FLAGS_ANYWHERE, entry, offset,
                       FALSE, prot, prot, VM_INHERIT_NONE);
}

/* Use a checked guest read so a correctly released mapping never faults. */
static int readable(mach_vm_address_t addr) {
    unsigned char byte = 0;
    mach_vm_size_t actual = 0;
    return mach_vm_read_overwrite(mach_task_self(), addr, 1, (mach_vm_address_t)&byte, &actual)
           == KERN_SUCCESS && actual == 1;
}

static int check_views(void) {
    const mach_port_t task = mach_task_self();
    const vm_prot_t rw = VM_PROT_READ | VM_PROT_WRITE, ro = VM_PROT_READ;
    const mach_vm_size_t requested = 65568, shift = 16384;
    memory_object_size_t size = requested;
    mach_port_t writer = 0, reader = 0;
    SUCCESS(mach_make_memory_entry_64(task, &size, 0, MAP_MEM_NAMED_CREATE | rw, &writer, MACH_PORT_NULL));
    CHECK(MACH_PORT_VALID(writer) && size >= requested);
    CHECK(mach_port_mod_refs(task, writer, MACH_PORT_RIGHT_RECEIVE, 1) == KERN_INVALID_RIGHT);
    SUCCESS(mach_port_mod_refs(task, writer, MACH_PORT_RIGHT_SEND, 1));
    vm_address_t view = 0;
    SUCCESS(vm_map(task, &view, requested, 0, VM_FLAGS_ANYWHERE, writer, 0, FALSE, rw, rw, VM_INHERIT_NONE));
    CHECK(view && readable(view));
    SUCCESS(mach_port_deallocate(task, writer));
    mach_vm_address_t slice = 0;
    SUCCESS(map_entry(writer, &slice, requested-shift, shift, rw));
    CHECK(slice && slice != view + shift);
    volatile unsigned char *full = (volatile unsigned char *)view;
    volatile unsigned char *part = (volatile unsigned char *)slice;
    CHECK(full[0] == 0 && full[requested-1] == 0);
    full[shift] = 0x38;
    CHECK(part[0] == 0x38);
    part[requested-shift-1] = 0xa4;
    CHECK(full[requested-1] == 0xa4);
    mach_vm_address_t other = 0;
    CHECK(map_entry(writer, &other, size + 1, 0, rw) == KERN_INVALID_ARGUMENT);
    SUCCESS(mach_port_deallocate(task, writer));
    CHECK(mach_port_deallocate(task, writer) == KERN_INVALID_NAME);
    CHECK(map_entry(writer, &other, requested, 0, rw) == KERN_INVALID_NAME);
    CHECK(full[requested-1] == part[requested-shift-1]);

    /* Deriving a restricted entry still works after the original name was
     * released. Existing views keep the underlying section alive. */
    size = requested;
    SUCCESS(mach_make_memory_entry_64(task, &size, view, ro, &reader, MACH_PORT_NULL));
    CHECK(MACH_PORT_VALID(reader) && reader != writer && size >= requested);
    CHECK(map_entry(reader, &other, requested, 0, rw) == KERN_INVALID_RIGHT);
    CHECK(mach_vm_map(task, &other, requested, 0, VM_FLAGS_ANYWHERE, reader, 0, FALSE,
                      ro, rw, VM_INHERIT_NONE) == KERN_INVALID_RIGHT);
    mach_vm_address_t mirror = 0;
    SUCCESS(map_entry(reader, &mirror, requested, 0, ro));
    CHECK(mirror && mirror != view && mirror != slice);
    volatile const unsigned char *read_only = (volatile const unsigned char *)mirror;
    CHECK(read_only[shift] == 0x38 && read_only[requested-1] == 0xa4);
    full[0] = 0xdf;
    CHECK(read_only[0] == 0xdf);
    unsigned char input = 0xef;
    CHECK(mach_vm_write(task, mirror, (vm_offset_t)&input, 1) == KERN_PROTECTION_FAILURE);
    CHECK(read_only[0] == 0xdf);
    mach_port_t denied = 0;
    size = requested;
    CHECK(mach_make_memory_entry_64(task, &size, mirror, rw, &denied, 0) == KERN_PROTECTION_FAILURE);
    SUCCESS(vm_deallocate(task, view, requested));
    CHECK(!readable(view) && readable(slice) && readable(mirror));
    SUCCESS(map_entry(reader, &other, requested, 0, ro));
    SUCCESS(mach_port_mod_refs(task, reader, MACH_PORT_RIGHT_SEND, -1));
    CHECK(mach_port_deallocate(task, reader) == KERN_INVALID_NAME);
    part[0] = 0x99;
    CHECK(read_only[shift] == 0x99 && *(volatile unsigned char *)(other+shift) == 0x99);
    SUCCESS(mach_vm_deallocate(task, slice, requested-shift));
    CHECK(!readable(slice) && readable(other) && read_only[shift] == 0x99);
    SUCCESS(mach_vm_deallocate(task, mirror, requested));
    CHECK(!readable(mirror) && readable(other));
    SUCCESS(mach_vm_deallocate(task, other, requested));
    CHECK(!readable(other));
    return 0;
}

/* Reserve one extra slot to exercise the transport's 64-descriptor bound.
 * Only the declared descriptors and optional inline data go on the wire. */
typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t ports[65];
    mach_msg_trailer_t trailer;
} MemoryMessage;
_Static_assert(offsetof(MemoryMessage, ports) == sizeof(mach_msg_base_t), "Mach message layout");

enum { PAGE_BYTES = 16384, RW = VM_PROT_READ | VM_PROT_WRITE, RO = VM_PROT_READ };
static kern_return_t new_entry(mach_port_t *name) {
    memory_object_size_t size = 2 * PAGE_BYTES;
    return mach_make_memory_entry_64(mach_task_self(), &size, 0, MAP_MEM_NAMED_CREATE | RW, name, 0);
}
static void message(MemoryMessage *m, mach_port_t dest, unsigned count) {
    *m = (MemoryMessage){0};
    m->header.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_MAKE_SEND, 0);
    m->header.msgh_remote_port = dest;
    m->header.msgh_id = 143;
    m->header.msgh_size = sizeof(mach_msg_base_t) + count * sizeof(m->ports[0]);
    m->body.msgh_descriptor_count = count;
}
static mach_msg_port_descriptor_t right(mach_port_t name, mach_msg_type_name_t how) {
    return (mach_msg_port_descriptor_t){.name=name, .type=MACH_MSG_PORT_DESCRIPTOR, .disposition=how};
}
static mach_msg_return_t send_message(MemoryMessage *m) {
    return mach_msg(&m->header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, m->header.msgh_size, 0, 0, 0, 0);
}
static mach_msg_return_t receive_message(MemoryMessage *m, mach_port_t dest, unsigned size, int opt) {
    return mach_msg(&m->header, MACH_RCV_MSG | MACH_RCV_TIMEOUT | opt, 0, size, dest, 0, 0);
}
static int inaccessible(mach_port_t name) {
    mach_vm_address_t addr = 0;
    return map_entry(name, &addr, PAGE_BYTES, 0, RO) == KERN_INVALID_NAME &&
           mach_port_deallocate(mach_task_self(), name) == KERN_INVALID_NAME;
}

static int check_transfer(void) {
    mach_port_t task = mach_task_self(), dest, writer, reader;
    mach_vm_address_t source = 0, writable = 0, mirror = 0, denied = 0;
    SUCCESS(mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &dest));
    SUCCESS(new_entry(&writer));
    SUCCESS(map_entry(writer, &source, 2 * PAGE_BYTES, 0, RW));
    *(volatile unsigned char *)source = 0x61;
    memory_object_size_t size = PAGE_BYTES;
    SUCCESS(mach_make_memory_entry_64(task, &size, source, RO, &reader, 0));
    MemoryMessage request, received = {0};
    message(&request, dest, 2);
    request.ports[0] = right(writer, MACH_MSG_TYPE_COPY_SEND);
    request.ports[1] = right(reader, MACH_MSG_TYPE_MOVE_SEND);
    memcpy(&request.ports[2], "data", 4);
    request.header.msgh_size += 4;
    SUCCESS(send_message(&request));
    CHECK(inaccessible(reader));
    SUCCESS(map_entry(writer, &writable, PAGE_BYTES, 0, RW));
    SUCCESS(mach_vm_deallocate(task, writable, PAGE_BYTES));
    for (int i=0; i<2; ++i) {
        CHECK(receive_message(&received, dest, sizeof(received.header), MACH_RCV_LARGE) == MACH_RCV_TOO_LARGE);
        CHECK(received.header.msgh_size == request.header.msgh_size && inaccessible(reader));
    }
    SUCCESS(receive_message(&received, dest, sizeof(received), 0));
    CHECK(MACH_MSGH_BITS_IS_COMPLEX(received.header.msgh_bits));
    CHECK(received.header.msgh_size == request.header.msgh_size && received.header.msgh_id == 143);
    CHECK(received.header.msgh_local_port == dest && received.body.msgh_descriptor_count == 2);
    CHECK(!memcmp(&received.ports[2], "data", 4));
    for (unsigned i=0; i<2; ++i) {
        CHECK(received.ports[i].type == MACH_MSG_PORT_DESCRIPTOR);
        CHECK(received.ports[i].disposition == MACH_MSG_TYPE_PORT_SEND);
        CHECK(MACH_PORT_VALID(received.ports[i].name));
    }
    mach_port_t copy = received.ports[0].name, moved = received.ports[1].name;
    SUCCESS(map_entry(copy, &writable, 2 * PAGE_BYTES, 0, RW));
    SUCCESS(map_entry(moved, &mirror, PAGE_BYTES, 0, RO));
    CHECK(*(volatile unsigned char *)mirror == 0x61);
    CHECK(map_entry(moved, &denied, PAGE_BYTES, 0, RW) == KERN_INVALID_RIGHT);
    CHECK(mach_vm_map(task, &denied, PAGE_BYTES, 0, VM_FLAGS_ANYWHERE, moved, 0, FALSE,
                      RO, RW, VM_INHERIT_NONE) == KERN_INVALID_RIGHT);
    CHECK(map_entry(moved, &denied, 2 * PAGE_BYTES, 0, RO) == KERN_INVALID_ARGUMENT);
    mach_msg_destroy(&received.header);
    CHECK(inaccessible(moved));
    SUCCESS(mach_port_deallocate(task, writer));
    CHECK(inaccessible(writer) && inaccessible(copy));
    *(volatile unsigned char *)writable = 0x95;
    CHECK(*(volatile unsigned char *)mirror == 0x95 && *(volatile unsigned char *)source == 0x95);
    SUCCESS(mach_vm_deallocate(task, source, 2 * PAGE_BYTES));
    SUCCESS(mach_vm_deallocate(task, writable, 2 * PAGE_BYTES));
    SUCCESS(mach_vm_deallocate(task, mirror, PAGE_BYTES));
    CHECK(receive_message(&received, dest, sizeof(received), 0) == MACH_RCV_TIMED_OUT);
    SUCCESS(mach_port_destroy(task, dest));
    return 0;
}

static int check_discard(int destroy_port) {
    mach_port_t task = mach_task_self(), dest, copied, moved;
    SUCCESS(mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &dest));
    SUCCESS(new_entry(&copied));
    SUCCESS(new_entry(&moved));
    MemoryMessage m;
    message(&m, dest, 2);
    m.ports[0] = right(copied, MACH_MSG_TYPE_COPY_SEND);
    m.ports[1] = right(moved, MACH_MSG_TYPE_MOVE_SEND);
    SUCCESS(send_message(&m));
    CHECK(inaccessible(moved));
    if (!destroy_port) {
        CHECK(receive_message(&m, dest, sizeof(m.header), 0) == MACH_RCV_TOO_LARGE);
        CHECK(receive_message(&m, dest, sizeof(m), 0) == MACH_RCV_TIMED_OUT);
    }
    SUCCESS(mach_port_destroy(task, dest));
    SUCCESS(mach_port_deallocate(task, copied));
    CHECK(inaccessible(copied) && inaccessible(moved));
    return 0;
}

static int check_transactions(void) {
    mach_port_t task = mach_task_self(), dest, live, stale;
    SUCCESS(mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &dest));
    SUCCESS(mach_port_insert_right(task, dest, dest, MACH_MSG_TYPE_MAKE_SEND));
    SUCCESS(new_entry(&live));
    SUCCESS(new_entry(&stale));
    SUCCESS(mach_port_deallocate(task, stale));
    MemoryMessage m, received;
    message(&m, dest, 2);
    m.header.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND, 0);
    m.ports[0] = right(live, MACH_MSG_TYPE_MOVE_SEND);
    m.ports[1] = right(stale, MACH_MSG_TYPE_COPY_SEND);
    CHECK(send_message(&m) == MACH_SEND_INVALID_RIGHT);
    m.ports[1] = right(live, MACH_MSG_TYPE_MOVE_SEND); // only one reference
    CHECK(send_message(&m) == MACH_SEND_INVALID_RIGHT);
    m.ports[1] = right(live, MACH_MSG_TYPE_MAKE_SEND);
    CHECK(send_message(&m) == MACH_SEND_INVALID_TYPE);
    m.ports[1] = right(live, MACH_MSG_TYPE_COPY_SEND);
    m.ports[1].type = MACH_MSG_OOL_DESCRIPTOR;
    CHECK(send_message(&m) == MACH_SEND_INVALID_TYPE);
    m.header.msgh_size -= sizeof(m.ports[0]);
    CHECK(send_message(&m) == MACH_SEND_INVALID_TYPE);
    m.body.msgh_descriptor_count = UINT32_MAX;
    CHECK(send_message(&m) == MACH_SEND_INVALID_TYPE);
    m.header.msgh_size = sizeof(m.header);
    CHECK(send_message(&m) == MACH_SEND_INVALID_TYPE);
    message(&m, dest, 65);
    for (int i=0; i<65; ++i) m.ports[i] = right(live, MACH_MSG_TYPE_COPY_SEND);
    CHECK(send_message(&m) == MACH_SEND_INVALID_TYPE);
    CHECK(receive_message(&received, dest, sizeof(received), 0) == MACH_RCV_TIMED_OUT);
    mach_port_urefs_t refs;
    SUCCESS(mach_port_get_refs(task, dest, MACH_PORT_RIGHT_SEND, &refs));
    CHECK(refs == 1);
    mach_vm_address_t addr = 0;
    SUCCESS(map_entry(live, &addr, PAGE_BYTES, 0, RW));
    *(volatile unsigned char *)addr = 0x44;
    SUCCESS(mach_vm_deallocate(task, addr, PAGE_BYTES));
    /* Exercise the top bit of the move mask. Copies held by the queue
     * must outlive the one user reference remaining after that move. */
    m.body.msgh_descriptor_count = 64;
    m.header.msgh_size -= sizeof(m.ports[0]);
    m.ports[63].disposition = MACH_MSG_TYPE_MOVE_SEND;
    SUCCESS(mach_port_mod_refs(task, live, MACH_PORT_RIGHT_SEND, 1));
    SUCCESS(send_message(&m));
    SUCCESS(mach_port_deallocate(task, live));
    CHECK(inaccessible(live));
    SUCCESS(receive_message(&received, dest, sizeof(received), 0));
    CHECK(received.body.msgh_descriptor_count == 64);
    mach_port_t alias = received.ports[0].name;
    CHECK(MACH_PORT_VALID(alias));
    for (int i=0; i<64; ++i) {
        CHECK(received.ports[i].name == alias && received.ports[i].disposition == MACH_MSG_TYPE_PORT_SEND);
    }
    /* Each alias must supply a separate reference to this single name. */
    SUCCESS(mach_port_mod_refs(task, alias, MACH_PORT_RIGHT_SEND, -63));
    SUCCESS(map_entry(alias, &addr, PAGE_BYTES, 0, RO));
    CHECK(*(volatile unsigned char *)addr == 0x44);
    SUCCESS(mach_vm_deallocate(task, addr, PAGE_BYTES));
    SUCCESS(mach_port_deallocate(task, alias));
    CHECK(inaccessible(alias));
    SUCCESS(mach_port_destroy(task, dest));
    return 0;
}

int main(void) {
    for (int i=0; i<64; ++i) CHECK(!check_views());
    CHECK(!check_transfer());
    CHECK(!check_discard(0) && !check_discard(1));
    CHECK(!check_transactions());
    puts("MEMORY IPC OK: copy, move, restricted rights, retry, discard, rollback and 64 descriptors");
    puts("MEMORY OK: 64 live alias cycles, restricted companions, port lifetime, unmap");
    return 0;
}
