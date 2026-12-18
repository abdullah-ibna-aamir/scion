/* Guest-only libSystem additions. Keep Darwin varargs and error handling
 * on the guest side of the ARM64 ABI boundary. */
#include <stdarg.h>
extern int open(const char *, int, ...);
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
