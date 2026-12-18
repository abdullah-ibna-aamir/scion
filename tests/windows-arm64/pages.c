/* Darwin ARM64 exposes 16 KiB pages. One Windows reservation granule
 * holds four of those pages, each spanning four Windows commit pages.
 * Check access via Scion's fault-safe guest Mach calls. */
#include <errno.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <pthread.h>

enum { PAGE_BYTES = 16384, QUARTER = 4096, GRANULE = 65536 };
#define FLAGS (MAP_PRIVATE | MAP_ANON)
#define RW (PROT_READ | PROT_WRITE)
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s (errno %d)\n", \
                    __LINE__, #x, errno); return 1; } } while (0)

static int read_byte(const void *addr) {
    mach_vm_size_t got = 0;
    unsigned char value = 0;
    int kr = mach_vm_read_overwrite(mach_task_self(), (mach_vm_address_t)addr,
                                    1, (mach_vm_address_t)&value, &got);
    return !kr && got == 1 ? value : -1;
}

static int write_byte(void *addr, unsigned char value) {
    return mach_vm_write(mach_task_self(), (mach_vm_address_t)addr, (vm_offset_t)&value, 1);
}

static int check_rounding(void) {
    for (size_t n=1; n<GRANULE; n+=PAGE_BYTES) {
        size_t rounded = (n + PAGE_BYTES - 1) & ~(size_t)(PAGE_BYTES - 1);
        char *p = mmap(NULL, n, RW, FLAGS, -1, 0);
        CHECK(p != MAP_FAILED && !((uintptr_t)p % PAGE_BYTES));
        for (size_t i=QUARTER-1; i<rounded; i+=QUARTER) {
            CHECK(read_byte(p+i) == 0);
            CHECK(!write_byte(p+i, 0x57));
        }
        CHECK(!mprotect(p,n,PROT_NONE));
        for (size_t i=QUARTER-1; i<rounded; i+=QUARTER) CHECK(read_byte(p+i) == -1);
        CHECK(!mprotect(p,n,PROT_READ));
        for (size_t i=QUARTER-1; i<rounded; i+=QUARTER) {
            CHECK(read_byte(p+i) == 0x57);
            CHECK(write_byte(p+i, 0x11) == KERN_PROTECTION_FAILURE);
        }
        CHECK(!munmap(p,n));
        for (size_t i=QUARTER-1; i<rounded; i+=QUARTER) CHECK(read_byte(p+i) == -1);
    }
    return 0;
}

static int check_partial_unmap(void) {
    char *p = mmap(NULL, GRANULE, RW, FLAGS, -1, 0);
    CHECK(p != MAP_FAILED);
    for (int i=0; i<4; ++i) CHECK(!write_byte(p + i*PAGE_BYTES, 30+i));
    CHECK(!munmap(p,1));
    CHECK(read_byte(p) == -1 && read_byte(p + PAGE_BYTES-1) == -1);
    for (int i=1; i<4; ++i) CHECK(read_byte(p + i*PAGE_BYTES) == 30+i);
    CHECK(!munmap(p+2*PAGE_BYTES,PAGE_BYTES));
    CHECK(read_byte(p+PAGE_BYTES) == 31 && read_byte(p+2*PAGE_BYTES) == -1);
    CHECK(read_byte(p+3*PAGE_BYTES) == 33);
    errno = 0;
    CHECK(mprotect(p+2*PAGE_BYTES,1,RW) == -1 && errno == ENOMEM);
    CHECK(read_byte(p+2*PAGE_BYTES) == -1);
    CHECK(mmap(p+2*PAGE_BYTES, 1, RW, FLAGS|MAP_FIXED, -1, 0) == p+2*PAGE_BYTES);
    CHECK(read_byte(p+2*PAGE_BYTES) == 0 && read_byte(p+3*PAGE_BYTES-1) == 0);
    CHECK(!mprotect(p+PAGE_BYTES,3*PAGE_BYTES,PROT_READ));
    CHECK(read_byte(p+3*PAGE_BYTES) == 33);
    CHECK(!munmap(p+PAGE_BYTES,3*PAGE_BYTES));

    /* A live PROT_NONE range may still be reserved without committed
     * pages. Releasing its neighbor must leave mprotect usable. */
    p = mmap(NULL, GRANULE, PROT_NONE, FLAGS, -1, 0);
    CHECK(p != MAP_FAILED);
    CHECK(!munmap(p,PAGE_BYTES));
    CHECK(!mprotect(p+PAGE_BYTES,1,RW));
    CHECK(!write_byte(p+2*PAGE_BYTES-1, 0x23));
    CHECK(read_byte(p+2*PAGE_BYTES-1) == 0x23 && read_byte(p+2*PAGE_BYTES) == -1);
    CHECK(!munmap(p+PAGE_BYTES,3*PAGE_BYTES));
    return 0;
}

static int check_file(void) {
    const char *path = "pages-private.bin";
    errno = 0;
    CHECK(mmap(NULL,PAGE_BYTES,PROT_READ,MAP_PRIVATE,-1,0) == MAP_FAILED && errno == EBADF);
    int fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0600);
    CHECK(fd >= 0);
    unsigned char data[PAGE_BYTES];
    memset(data, 0x63, sizeof(data));
    CHECK(write(fd,data,sizeof(data)) == sizeof(data));
    char *p = mmap(NULL,1,PROT_READ,MAP_PRIVATE,fd,0);
    CHECK(p != MAP_FAILED);
    CHECK(read_byte(p) == 0x63 && read_byte(p+PAGE_BYTES-1) == 0x63);
    CHECK(write_byte(p,0x22) == KERN_PROTECTION_FAILURE);
    CHECK(!munmap(p,1));
    p = mmap(NULL,PAGE_BYTES,PROT_NONE,MAP_PRIVATE,fd,0);
    CHECK(p != MAP_FAILED && read_byte(p) == -1);
    CHECK(!mprotect(p,PAGE_BYTES,RW));
    CHECK(read_byte(p) == 0x63 && read_byte(p+PAGE_BYTES-1) == 0x63);
    CHECK(!write_byte(p,0x45));
    CHECK(!munmap(p,PAGE_BYTES));
    unsigned char first = 0;
    CHECK(pread(fd,&first,1,0) == 1 && first == 0x63);
    CHECK(!close(fd));
    CHECK(!unlink(path));
    return 0;
}

static int check_mach(void) {
    mach_port_t task = mach_task_self();
    mach_vm_address_t denied = 0;
    CHECK(mach_vm_map(task,&denied,1,0,VM_FLAGS_ANYWHERE,0,0,0,RW,VM_PROT_READ,VM_INHERIT_NONE)
          == KERN_PROTECTION_FAILURE);
    memory_object_size_t capacity = GRANULE;
    mach_port_t entry = 0;
    CHECK(!mach_make_memory_entry_64(task,&capacity,0,MAP_MEM_NAMED_CREATE|RW,&entry,0));
    CHECK(mach_vm_map(task,&denied,1,0,VM_FLAGS_ANYWHERE,entry,QUARTER,0,RW,RW,VM_INHERIT_NONE)
          == KERN_INVALID_ARGUMENT);
    CHECK(!mach_port_deallocate(task,entry));
    for (int named=0; named<=1; ++named) {
        mach_port_t name = MACH_PORT_NULL;
        memory_object_size_t size = 1;
        if (named) {
            CHECK(!mach_make_memory_entry_64(task,&size,0,MAP_MEM_NAMED_CREATE|RW,&name,0));
            CHECK(size == PAGE_BYTES && MACH_PORT_VALID(name));
        }
        mach_vm_address_t address = 0;
        CHECK(!mach_vm_map(task,&address,1,0,VM_FLAGS_ANYWHERE,name,0,0,RW,RW,VM_INHERIT_NONE));
        CHECK(address && !(address % PAGE_BYTES));
        char *p = (char *)address;
        if (named) CHECK(!mach_port_deallocate(task,name));
        CHECK(read_byte(p+PAGE_BYTES-1) == 0);
        CHECK(!write_byte(p+PAGE_BYTES-1,0x81));
        CHECK(read_byte(p+PAGE_BYTES-1) == 0x81);
        CHECK(!mach_vm_deallocate(task,address,1));
        CHECK(read_byte(p) == -1 && read_byte(p+PAGE_BYTES-1) == -1);
    }
    return 0;
}

static int check_placement(void) {
    char *p = mmap(NULL, GRANULE, RW, FLAGS, -1, 0);
    CHECK(p != MAP_FAILED);
    CHECK(!write_byte(p+QUARTER, 0xfe));
    errno = 0;
    CHECK(mmap(p+QUARTER,PAGE_BYTES,RW,FLAGS|MAP_FIXED,-1,0) == MAP_FAILED && errno == EINVAL);
    CHECK(read_byte(p+QUARTER) == 0xfe);
    CHECK(!write_byte(p+PAGE_BYTES, 0x11));
    CHECK(!write_byte(p+2*PAGE_BYTES-1, 0x22));
    CHECK(!write_byte(p+2*PAGE_BYTES, 0x33));
    CHECK(mmap(p+PAGE_BYTES,1,PROT_READ,FLAGS|MAP_FIXED,-1,0) == p+PAGE_BYTES);
    CHECK(read_byte(p+PAGE_BYTES) == 0 && read_byte(p+2*PAGE_BYTES-1) == 0);
    CHECK(write_byte(p+PAGE_BYTES, 0x44) == KERN_PROTECTION_FAILURE);
    CHECK(read_byte(p+QUARTER) == 0xfe && read_byte(p+2*PAGE_BYTES) == 0x33);
    CHECK(!munmap(p,GRANULE));

    /* Use an available hint between two 64 KiB boundaries. Rounding down
     * a reservation on Windows can incorrectly commit a neighboring page. */
    uintptr_t hint = (uintptr_t)p + PAGE_BYTES;
    char *h = mmap((void *)hint,PAGE_BYTES,RW,FLAGS,-1,0);
    CHECK(h != MAP_FAILED && (uintptr_t)h >= hint && !((uintptr_t)h % PAGE_BYTES));
    CHECK(!write_byte(h+PAGE_BYTES-1, 0x56));
    if (((uintptr_t)h + PAGE_BYTES) % GRANULE) CHECK(read_byte(h+PAGE_BYTES) == -1);
    CHECK(!munmap(h,PAGE_BYTES));
    return 0;
}

int main(void) {
    CHECK(getpagesize() == PAGE_BYTES);
    pthread_t self = pthread_self();
    char *bottom = (char *)pthread_get_stackaddr_np(self) - pthread_get_stacksize_np(self);
    CHECK(!((uintptr_t)bottom & (PAGE_BYTES-1)));
    CHECK(mmap(bottom,PAGE_BYTES,RW,FLAGS|MAP_FIXED,-1,0) == bottom);
    CHECK(!write_byte(bottom,0x5A) && read_byte(bottom) == 0x5A);
    CHECK(!mprotect(bottom,PAGE_BYTES,PROT_NONE));
    CHECK(read_byte(bottom) == -1);
    CHECK(mmap(bottom+PAGE_BYTES,PAGE_BYTES,RW,FLAGS|MAP_FIXED,-1,0) == MAP_FAILED);
    CHECK(mmap(bottom,PAGE_BYTES,RW,FLAGS|MAP_FIXED,-1,0) == bottom && read_byte(bottom) == 0);
    CHECK(!mprotect(bottom,PAGE_BYTES,PROT_NONE));
    CHECK(!check_rounding());
    CHECK(!check_partial_unmap());
    CHECK(!check_placement());
    CHECK(!check_file());
    CHECK(!check_mach());
    puts("PAGES FILE AND MACH OK: private data, deferred access, anonymous and named views");
    puts("PAGES OK: 16 KiB rounding, protection, partial release, fixed mappings, hints");
    return 0;
}
