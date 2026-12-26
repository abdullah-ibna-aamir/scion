/* Original public-API terminal prerequisite regression.
 * Exercises only anonymous local pipes and redirected stdout; no user files,
 * real keyboard/clipboard, network, shell, or interactive terminal required.
 * This is NOT a PTY, terminal resize, readline, or VS Code acceptance test.
 */
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int failures, checks;
#define CHECK(name,expr) do { ++checks; errno = 0; if (!(expr)) { \
    ++failures; fprintf(stderr, "FAIL %s errno=%d\n", name, errno); \
} else printf("PASS %s\n", name); } while (0)

int main(void) {
    int p[2] = {-1,-1}, q[2] = {-1,-1}, ready = -1;
    char b[32] = {0}; struct winsize ws = {0};
    CHECK("pipe-create", pipe(p) == 0 && p[0] >= 0 && p[1] >= 0 && p[0] != p[1]);
    if (p[0] < 0 || p[1] < 0) return 1;
    CHECK("pipe-read-not-tty", isatty(p[0]) == 0 && errno == ENOTTY);
    CHECK("pipe-write-not-tty", isatty(p[1]) == 0 && errno == ENOTTY);
    CHECK("pipe-winsize-not-tty", ioctl(p[0], TIOCGWINSZ, &ws) == -1 && errno == ENOTTY);
    CHECK("pipe-initial-empty", ioctl(p[0], FIONREAD, &ready) == 0 && ready == 0);
    CHECK("pipe-write", write(p[1], "Hello\n", 6) == 6);
    CHECK("pipe-pending-six", ioctl(p[0], FIONREAD, &ready) == 0 && ready == 6);
    CHECK("pipe-partial-read", read(p[0], b, 2) == 2 && memcmp(b,"He",2) == 0);
    CHECK("pipe-pending-four", ioctl(p[0], FIONREAD, &ready) == 0 && ready == 4);
    CHECK("pipe-remainder", read(p[0], b, sizeof b) == 4 && memcmp(b,"llo\n",4) == 0);
    CHECK("pipe-empty-after-read", ioctl(p[0], FIONREAD, &ready) == 0 && ready == 0);
    CHECK("pipe-close-write", close(p[1]) == 0); p[1] = -1;
    CHECK("pipe-eof", read(p[0], b, sizeof b) == 0);
    int closed = p[0];
    CHECK("pipe-close-read", close(p[0]) == 0); p[0] = -1;
    CHECK("closed-fd-isatty-ebadf", isatty(closed) == 0 && errno == EBADF);
    CHECK("closed-fd-winsize-ebadf", ioctl(closed, TIOCGWINSZ, &ws) == -1 && errno == EBADF);
    CHECK("invalid-fd-isatty-ebadf", isatty(-1) == 0 && errno == EBADF);
    CHECK("invalid-fd-winsize-ebadf", ioctl(-1, TIOCGWINSZ, &ws) == -1 && errno == EBADF);
    CHECK("redirect-pipe-create", pipe(q) == 0 && q[0] >= 0 && q[1] >= 0);
    if (q[0] < 0 || q[1] < 0) return 1;
    fflush(stdout);
    int saved = dup(1);
    CHECK("stdout-duplicate", saved >= 0);
    if (saved < 0) return 1;
    int d = dup2(q[1], 1);
    /* Use raw write while stdout is redirected to avoid buffering the report. */
    ssize_t n = d == 1 ? write(1, "redirected\n", 11) : -1;
    int restore = dup2(saved, 1);
    close(saved); close(q[1]);
    CHECK("stdout-redirect", d == 1 && n == 11 && restore == 1);
    memset(b, 0, sizeof b);
    CHECK("stdout-exact-bytes", read(q[0], b, sizeof b) == 11 && memcmp(b,"redirected\n",11) == 0);
    CHECK("stdout-pipe-eof", read(q[0], b, sizeof b) == 0);
    close(q[0]);
    printf("STREAMS: %d/%d passed; interactive PTY not tested\n", checks-failures, checks);
    return failures ? 1 : 0;
}
