/* Plain Darwin kevent, including a wait before any socket is created.
 * All communication is local to this fixture. */
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <sys/event.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define CHECK(e) do { if (!(e)) { \
    fprintf(stderr, "FAIL kqueue %d: %s (errno %d)\n", __LINE__, #e, errno); return 1; \
} } while (0)
enum Phase { UserOnly, AddSocket, UserWithSocket, LastClose };
static int queue, pair[2];
static enum Phase phase;

static void *trigger(void *unused) {
    (void)unused;
    usleep(30000);
    struct kevent change;
    if (phase == AddSocket) {
        // The waiter started with no socket interest. Adding this filter
        // must wake it and rebuild the readiness set before the write.
        EV_SET(&change, pair[0], EVFILT_READ, EV_ADD, 0, 0, (void *)9);
        if (kevent(queue, &change, 1, NULL, 0, NULL)) return (void *)1;
        usleep(20000);
        if (write(pair[1], "A", 1) != 1) return (void *)2;
    } else if (phase == LastClose) {
        if (close(queue)) return (void *)3;
    } else {
        EV_SET(&change, 33, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
        if (kevent(queue, &change, 1, NULL, 0, NULL)) return (void *)4;
    }
    return NULL;
}

int main(void) {
    struct kevent change, event;
    struct timespec delay = {0, 20000000}, before, after;
    queue = kqueue();
    CHECK(queue >= 0);
    CHECK(!clock_gettime(CLOCK_MONOTONIC, &before));
    CHECK(kevent(queue, NULL, 0, &event, 1, &delay) == 0);
    CHECK(!clock_gettime(CLOCK_MONOTONIC, &after));
    CHECK((after.tv_sec - before.tv_sec) * 1000000000LL + after.tv_nsec - before.tv_nsec >= 10000000);
    EV_SET(&change, 33, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, (void *)17);
    CHECK(!kevent(queue, &change, 1, NULL, 0, NULL));
    for (phase = UserOnly; phase <= LastClose; ++phase) {
        if (phase == AddSocket) CHECK(!socketpair(AF_UNIX, SOCK_STREAM, 0, pair));
        if (phase == LastClose) {
            CHECK(!close(pair[0]));
            CHECK(!close(pair[1]));
        }
        pthread_t thread;
        CHECK(!pthread_create(&thread, NULL, trigger, NULL));
        int rc = kevent(queue, NULL, 0, &event, 1, NULL);
        if (phase == LastClose) {
            CHECK(rc == -1 && errno == EBADF);
        } else if (phase == AddSocket) {
            CHECK(rc == 1 && event.filter == EVFILT_READ && event.ident == (unsigned)pair[0]);
            CHECK(event.udata == (void *)9);
            char byte;
            CHECK(read(pair[0], &byte, 1) == 1 && byte == 'A');
        } else {
            CHECK(rc == 1 && event.filter == EVFILT_USER && event.ident == 33 && event.udata == (void *)17);
        }
        void *result = NULL;
        CHECK(!pthread_join(thread, &result) && !result);
    }
    puts("KQUEUE OK: timeout, user wake, dynamic socket registration, mixed wake and last close");
    return 0;
}
