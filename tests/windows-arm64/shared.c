/* Darwin ARM64 MAP_SHARED regression. Only creates a PID-scoped fixture
 * in the test directory. Covers SQLite-style 32 KiB windows at odd offsets
 * within the Windows 64 KiB allocation granularity. */
#include <errno.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <pthread.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

enum { PAGE_BYTES = 16384, FILE_BYTES = 8*PAGE_BYTES, THREADS = 4, LOOPS = 32 };
#define RW (PROT_READ|PROT_WRITE)
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s (errno %d)\n", \
                        __LINE__,#x,errno); return 1; } } while (0)
static int probe(const void *address) {
    unsigned char value = 0;
    mach_vm_size_t got = 0;
    int kr = mach_vm_read_overwrite(mach_task_self(),(mach_vm_address_t)address,1,
                                     (mach_vm_address_t)&value,&got);
    return !kr && got == 1 ? value : -1;
}
static int store(void *address) {
    unsigned char byte = 0xfc;
    return mach_vm_write(mach_task_self(),(mach_vm_address_t)address,(vm_offset_t)&byte,1);
}
static int helper(const char *path) {
    int fd = open(path,O_RDWR);
    CHECK(fd >= 0);
    unsigned char *view = mmap(NULL,2*PAGE_BYTES,RW,MAP_SHARED,fd,2*PAGE_BYTES);
    CHECK(view != MAP_FAILED && !close(fd));
    CHECK(view[9] == 0x21 && view[PAGE_BYTES+7] == 0x35);
    view[9] = 0x7a;
    view[PAGE_BYTES+7] = 0x59;
    CHECK(!munmap(view,2*PAGE_BYTES));
    return 0;
}
struct Worker { const char *path; int slot; };
static void *worker(void *arg) {
    struct Worker *w = arg;
    for (int i=0; i<LOOPS; ++i) {
        int fd = open(w->path,O_RDWR);
        if (fd < 0) return NULL;
        unsigned char *view = mmap(NULL,PAGE_BYTES,RW,MAP_SHARED,fd,5*PAGE_BYTES);
        if (close(fd) || view == MAP_FAILED || ((uintptr_t)view & (PAGE_BYTES-1))) return NULL;
        view[20+w->slot] = (unsigned char)(i+1);
        if (munmap(view,PAGE_BYTES)) return NULL;
    }
    return arg;
}
int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1],"shared-helper")) return helper(argv[2]);
    char path[64];
    snprintf(path,sizeof(path),"shared-%d.bin",getpid());
    int fd = open(path,O_CREAT|O_EXCL|O_RDWR,0600);
    CHECK(fd >= 0 && !ftruncate(fd,FILE_BYTES));
    int ro = open(path,O_RDONLY), wo = open(path,O_WRONLY);
    CHECK(ro >= 0 && wo >= 0);
    CHECK(mmap(NULL,PAGE_BYTES,RW,MAP_SHARED,ro,0)==MAP_FAILED && errno==EACCES);
    CHECK(mmap(NULL,PAGE_BYTES,PROT_READ,MAP_SHARED,wo,0)==MAP_FAILED && errno==EACCES);
    CHECK(mmap(NULL,PAGE_BYTES,RW,MAP_SHARED,fd,4096)==MAP_FAILED && errno==EINVAL);
    CHECK(mmap(NULL,PAGE_BYTES,RW,MAP_SHARED,fd,FILE_BYTES)==MAP_FAILED && errno==EINVAL);
    CHECK(mmap(NULL,PAGE_BYTES,RW,MAP_SHARED|MAP_PRIVATE,fd,0)==MAP_FAILED && errno==EINVAL);
    CHECK(!close(wo));
    unsigned char *whole = mmap(NULL,FILE_BYTES,RW,MAP_SHARED,fd,0);
    unsigned char *view = mmap(NULL,2*PAGE_BYTES,PROT_NONE,MAP_SHARED,fd,2*PAGE_BYTES);
    unsigned char *reader = mmap(NULL,2*PAGE_BYTES,PROT_READ,MAP_SHARED,ro,2*PAGE_BYTES);
    CHECK(whole!=MAP_FAILED && view!=MAP_FAILED && reader!=MAP_FAILED);
    CHECK(!(((uintptr_t)whole|(uintptr_t)view|(uintptr_t)reader)&(PAGE_BYTES-1)));
    CHECK(!close(fd) && !close(ro));
    CHECK(probe(view)==-1 && probe(view-1)==-1 && probe(reader-1)==-1);
    CHECK(mprotect(view-PAGE_BYTES,PAGE_BYTES,RW)==-1 && errno==ENOMEM);
    CHECK(!mprotect(view,2*PAGE_BYTES,RW));
    CHECK(mprotect(reader,PAGE_BYTES,RW)==-1 && errno==EACCES);
    CHECK(store(reader)==KERN_PROTECTION_FAILURE);
    whole[2*PAGE_BYTES+9] = 0x21;
    view[PAGE_BYTES+7] = 0x35;
    CHECK(reader[9]==0x21 && reader[PAGE_BYTES+7]==0x35);
    CHECK(!mprotect(view,PAGE_BYTES,PROT_READ));
    CHECK(store(view)==KERN_PROTECTION_FAILURE && !store(view+PAGE_BYTES));
    CHECK(reader[PAGE_BYTES]==0xfc);
    CHECK(!mprotect(view,PAGE_BYTES,RW));
    CHECK(msync(view+1,PAGE_BYTES,MS_SYNC)==-1 && errno==EINVAL);
    CHECK(msync(view,PAGE_BYTES,MS_ASYNC|MS_SYNC)==-1 && errno==EINVAL);
    CHECK(msync(view,PAGE_BYTES,MS_INVALIDATE)==-1 && errno==ENOTSUP);

    // No explicit flush before spawning. The child sees live file views.
    char *args[] = {argv[0],"shared-helper",path,NULL};
    pid_t child;
    int status;
    CHECK(!posix_spawn(&child,argv[0],NULL,NULL,args,NULL));
    CHECK(waitpid(child,&status,0)==child && WIFEXITED(status) && WEXITSTATUS(status)==0);
    CHECK(reader[9]==0x7a && whole[3*PAGE_BYTES+7]==0x59);
    CHECK(!msync(view,2*PAGE_BYTES,MS_ASYNC));
    CHECK(!msync(whole,FILE_BYTES,MS_SYNC));
    CHECK(!munmap(reader,2*PAGE_BYTES) && !munmap(view,2*PAGE_BYTES));
    CHECK(probe(reader)==-1 && probe(view)==-1 && whole[2*PAGE_BYTES+9]==0x7a);
    puts("SHARED FILE OK: offset aliases, child visibility, lifetime and protection");

    pthread_t threads[THREADS];
    struct Worker workers[THREADS];
    for (int i=0; i<THREADS; ++i) {
        workers[i] = (struct Worker){path,i};
        CHECK(!pthread_create(&threads[i],NULL,worker,&workers[i]));
    }
    for (int i=0; i<THREADS; ++i) {
        void *result = NULL;
        CHECK(!pthread_join(threads[i],&result) && result == &workers[i]);
        CHECK(whole[5*PAGE_BYTES+20+i]==LOOPS);
    }
    CHECK(!msync(whole,FILE_BYTES,MS_SYNC));
    CHECK(!munmap(whole+PAGE_BYTES,PAGE_BYTES));
    CHECK(probe(whole+PAGE_BYTES)==-1 && probe(whole+2*PAGE_BYTES+9)==0x7a);
    CHECK(msync(whole,3*PAGE_BYTES,MS_SYNC)==-1 && errno==ENOMEM);
    CHECK(!mprotect(whole,PAGE_BYTES,PROT_READ));
    CHECK(mprotect(whole,3*PAGE_BYTES,RW)==-1 && errno==ENOMEM);
    CHECK(store(whole)==KERN_PROTECTION_FAILURE);
    CHECK(!munmap(whole,FILE_BYTES)); // includes the previously released page
    CHECK(probe(whole)==-1 && msync(whole,PAGE_BYTES,MS_SYNC)==-1 && errno==ENOMEM);

    fd = open(path,O_RDWR);
    unsigned char persisted = 0;
    CHECK(fd >= 0 && pread(fd,&persisted,1,2*PAGE_BYTES+9)==1 && persisted==0x7a);
    unsigned char *private = mmap(NULL,PAGE_BYTES,RW,MAP_PRIVATE,fd,2*PAGE_BYTES);
    CHECK(private != MAP_FAILED && private[9] == 0x7a);
    private[9] = 0x81;
    CHECK(!munmap(private,PAGE_BYTES));
    CHECK(pread(fd,&persisted,1,2*PAGE_BYTES+9)==1 && persisted==0x7a);
    CHECK(!ftruncate(fd,PAGE_BYTES+317));
    ro = open(path,O_RDONLY);
    CHECK(ro >= 0);
    reader = mmap(NULL,PAGE_BYTES+317,PROT_READ,MAP_SHARED,ro,0);
    CHECK(reader != MAP_FAILED && !close(ro));
    CHECK(probe(reader+PAGE_BYTES+316)==0);
    CHECK(!mprotect(reader,PAGE_BYTES+317,PROT_NONE) && probe(reader)==-1);
    CHECK(!mprotect(reader,PAGE_BYTES+317,PROT_READ));
    CHECK(mprotect(reader,PAGE_BYTES+317,RW)==-1 && errno==EACCES);
    CHECK(!munmap(reader,PAGE_BYTES+317));
    CHECK(!ftruncate(fd,PAGE_BYTES) && !close(fd) && !unlink(path));
    puts("SHARED CLEANUP OK: 128 concurrent views, partial release, msync and private isolation");
    return 0;
}
