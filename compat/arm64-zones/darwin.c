/* Guest-only libSystem additions. Keep Darwin varargs and error handling
 * on the guest side of the ARM64 ABI boundary. */
#include <stdarg.h>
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
