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
#include <stdio.h>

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
    CHECK(map_entry(reader, &other, requested, 0, rw) == KERN_PROTECTION_FAILURE);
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

int main(void) {
    for (int i=0; i<64; ++i) CHECK(!check_views());
    puts("MEMORY OK: 64 live alias cycles, restricted companions, port lifetime, unmap");
    return 0;
}
