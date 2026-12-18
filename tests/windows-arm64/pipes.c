/* Darwin nonblocking anonymous pipes and open file descriptions. */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s (errno %d)\n", __LINE__, #x, errno); return 1; } } while (0)

int main(void) {
    int pair[2], pending = -1, on = 1, off = 0;
    /* The Windows harness drains stdout and stderr concurrently. Exercise
     * the pending-reader case that Node's uv_pipe_open encounters. */
    int output = dup(2);
    CHECK(output >= 0);
    CHECK(!ioctl(output, FIONBIO, &on));
    CHECK(fcntl(2, F_GETFL) & O_NONBLOCK);
    CHECK(write(output, "pipe test\n", 10) == 10);
    CHECK(!ioctl(2, FIONBIO, &off));
    CHECK(!(fcntl(output, F_GETFL) & O_NONBLOCK));
    CHECK(!close(output));
    char buf[8];
    CHECK(!pipe(pair));
    int reader = dup(pair[0]), writer = dup(pair[1]);
    CHECK(reader >= 0 && writer >= 0);
    CHECK(!ioctl(reader,FIOCLEX));
    CHECK(fcntl(reader,F_GETFD) == FD_CLOEXEC && fcntl(pair[0],F_GETFD) == 0);
    CHECK(!ioctl(reader,FIONCLEX) && fcntl(reader,F_GETFD) == 0);
    CHECK(!fcntl(reader,F_SETFD,FD_CLOEXEC) && fcntl(reader,F_GETFD) == FD_CLOEXEC);
    int copy = dup(reader);
    CHECK(copy >= 0 && !fcntl(copy,F_GETFD) && !close(copy));
    int flags = fcntl(pair[0], F_GETFL);
    CHECK(flags >= 0 && !(flags & O_NONBLOCK) && (flags & O_ACCMODE) == O_RDONLY);
    CHECK(!fcntl(reader, F_SETFL, flags | O_NONBLOCK));
    CHECK(fcntl(pair[0], F_GETFL) == (flags | O_NONBLOCK));
    CHECK(!ioctl(pair[0], FIONREAD, &pending) && !pending);
    errno = 0;
    CHECK(read(pair[0], buf, sizeof(buf)) == -1 && errno == EAGAIN);
    CHECK(!ioctl(pair[0], FIONBIO, &off));
    CHECK(fcntl(reader, F_GETFL) == flags);
    CHECK(!ioctl(reader, FIONBIO, &on));
    CHECK(fcntl(pair[0], F_GETFL) == (flags | O_NONBLOCK));

    /* The write end has its own flags. Fill it until nonblocking write
     * reports EAGAIN, without assuming a particular host pipe capacity. */
    int wflags = fcntl(writer, F_GETFL);
    CHECK(wflags >= 0 && !(wflags & O_NONBLOCK) && (wflags & O_ACCMODE) == O_WRONLY);
    CHECK(!fcntl(writer, F_SETFL, wflags | O_NONBLOCK));
    CHECK(fcntl(pair[1], F_GETFL) == (wflags | O_NONBLOCK));
    char block[1024] = {0};
    int full = 0;
    for (;;) {
        errno = 0;
        ssize_t written = write(writer, block, sizeof(block));
        if (written < 0) { CHECK(errno == EAGAIN); break; }
        CHECK(written > 0 && full < 1024 * 1024);
        full += written;
    }
    CHECK(full > 0 && !ioctl(reader, FIONREAD, &pending) && pending == full);
    while (full > 0) {
        ssize_t n = read(reader, block, sizeof(block));
        CHECK(n > 0 && n <= full);
        full -= n;
    }
    CHECK(!ioctl(pair[1], FIONBIO, &off));
    CHECK(fcntl(writer, F_GETFL) == wflags);
    CHECK(fcntl(reader, F_GETFL) == (flags | O_NONBLOCK));

    CHECK(write(pair[1], "abcdef", 6) == 6);
    CHECK(!ioctl(reader, FIONREAD, &pending) && pending == 6);
    CHECK(read(pair[0], buf, 2) == 2 && !memcmp(buf, "ab", 2));
    CHECK(!close(pair[0]) && !close(pair[1]));
    CHECK(!ioctl(reader, FIONREAD, &pending) && pending == 4);
    CHECK(read(reader, buf, sizeof(buf)) == 4 && !memcmp(buf, "cdef", 4));
    errno = 0;
    CHECK(read(reader, buf, sizeof(buf)) == -1 && errno == EAGAIN);
    CHECK(write(writer, "z", 1) == 1 && !close(writer));
    CHECK(!ioctl(reader, FIONREAD, &pending) && pending == 1);
    CHECK(read(reader, buf, sizeof(buf)) == 1 && buf[0] == 'z');
    CHECK(!ioctl(reader, FIONREAD, &pending) && !pending);
    CHECK(read(reader, buf, sizeof(buf)) == 0);
    CHECK(!close(reader));
    puts("PIPES OK: shared nonblocking flags, FIONBIO, FIONREAD, EAGAIN, payload and EOF");
    return 0;
}
