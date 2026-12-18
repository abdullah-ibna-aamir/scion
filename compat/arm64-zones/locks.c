/* Darwin ARM64 places unnamed arguments on the stack. Tail-call the original
 * entry point for every other command, including zero-argument operations. */
extern int scion_original_fcntl(int, int, ...);
extern int scion_file_lock(int, int, void *);
extern int *__error(void);

__attribute__((used)) static int scion_apply_fcntl(int fd, int command, void *record) {
    int rc = scion_file_lock(fd, command, record);
    if (rc >= 0) return rc;
    *__error() = -rc;
    return -1;
}

__attribute__((naked)) int scion_fcntl(int fd, int command, ...) {
    __asm__(
        "cmp w1, #1\n"    /* F_GETFD */
        "b.ne 2f\n"
        "mov w1, #-1\n"
        "b _scion_cloexec\n"
        "2: cmp w1, #2\n" /* F_SETFD */
        "b.ne 3f\n"
        "ldr w1, [sp]\n"
        "and w1, w1, #1\n"
        "b _scion_cloexec\n"
        "3: nop\n"
        "sub w8, w1, #7\n"
        "cmp w8, #2\n"
        "b.ls 1f\n"
        "b _scion_original_fcntl\n"
        "1: ldr x2, [sp]\n"   /* F_GETLK, F_SETLK, F_SETLKW */
        "b _scion_apply_fcntl\n");
}

int scion_flock(int fd, int flags) {
    if (flags & ~15) { *__error() = 22; return -1; }
    return scion_apply_fcntl(fd, 0x100 | flags, (void *)0);
}
