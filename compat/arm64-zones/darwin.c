/* Guest-only libSystem additions. Keep Darwin varargs and error handling
 * on the guest side of the ARM64 ABI boundary. */
#include <stdarg.h>
#include <stdint.h>
extern int open(const char *, int, ...);
extern int scion_fd_cloexec(int,int), *__error(void);
int scion_cloexec(int fd,int flags) {
    int result = scion_fd_cloexec(fd,flags);
    if (result >= 0) return result;
    *__error() = -result;
    return -1;
}
// FIOCLEX and FIONCLEX have no trailing argument. Preserve all Darwin
// variadic arguments for requests handled by the system library.
__attribute__((naked)) int scion_ioctl(int fd, unsigned long request, ...) {
    __asm__(
        "mov w8, #0x6601\n"
        "movk w8, #0x2000, lsl #16\n"
        "sub w8, w1, w8\n"
        "cmp w8, #1\n"
        "b.ls 1f\n"
        "b _scion_original_ioctl\n"
        "1: eor w1, w8, #1\n"
        "b _scion_cloexec\n");
}
extern int vdprintf(int, const char *, va_list);
extern long write(int, const void *, unsigned long);
extern void abort(void) __attribute__((noreturn));

extern int sched_yield(void);
extern uint64_t mach_absolute_time(void);
extern int mach_wait_until(uint64_t);
extern int scion_depressed_yield(uint32_t) __attribute__((weak_import));

/* Darwin's target port is a scheduling hint. When direct handoff is
 * unavailable, yield to the scheduler as XNU does for an unrunnable hint.
 * The private OS-lock operations can also require boosting another thread,
 * which this adapter cannot perform. */
int thread_switch(uint32_t hint, int option, uint32_t interval) {
    enum { NONE=0, DEPRESS=1, WAIT=2, DISPATCH_CONTENTION=3, OSLOCK_DEPRESS=4, OSLOCK_WAIT=5 };
    enum { INVALID_ARGUMENT=4, FAILURE=5, NOT_SUPPORTED=46 };
    if (hint && (option==OSLOCK_DEPRESS || option==OSLOCK_WAIT)) return NOT_SUPPORTED;
    switch (option) {
    case NONE:
        return sched_yield() ? FAILURE : 0;
    case DEPRESS:
    case OSLOCK_DEPRESS:
        return scion_depressed_yield ? scion_depressed_yield(interval) : NOT_SUPPORTED;
    case WAIT:
    case OSLOCK_WAIT:
    case DISPATCH_CONTENTION: {
        if (!interval) return sched_yield() ? FAILURE : 0;
        /* Scion uses a 1:1 nanosecond timebase. Roundoff in Windows sleep
         * must not shorten the requested wait. Split long intervals to
         * keep a finite 0xffffffff ms request distinct from INFINITE. */
        uint64_t scale = option == DISPATCH_CONTENTION ? 1000 : 1000000;
        uint64_t now = mach_absolute_time(), deadline = now + interval * scale;
        while (now < deadline) {
            uint64_t until = deadline-now > 3600000000000ULL ? now+3600000000000ULL : deadline;
            if (mach_wait_until(until)) return FAILURE;
            now = mach_absolute_time();
        }
        return 0;
    }
    default:
        return INVALID_ARGUMENT;
    }
}

int creat(const char *path, unsigned short mode) {
    enum { WRONLY = 1, CREAT = 0x200, TRUNC = 0x400 };
    return open(path, WRONLY | CREAT | TRUNC, (int)mode);
}

__attribute__((noreturn))
void abort_report_np(const char *format, ...) {
    if (format) {
        va_list ap;
        va_start(ap, format);
        vdprintf(2, format, ap);
        va_end(ap);
        write(2, "\n", 1);
    }
    abort();
}
