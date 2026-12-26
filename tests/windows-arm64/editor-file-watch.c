/* Ordinary editor workspace lifecycle, using two independent nonrecursive watches.
 * All paths are owned by this test. Waits are bounded; subscriptions request only
 * the specific notes each operation needs. An idle return is not a positive. */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <unistd.h>

static const struct timespec immediate = {0, 0}, bounded = {2, 0};
static int subscribe(int q, int fd, unsigned flags, unsigned notes, uintptr_t cookie) {
    struct kevent c;
    EV_SET(&c, (uintptr_t)fd, EVFILT_VNODE, flags, notes, 0, (void *)cookie);
    return kevent(q, &c, 1, NULL, 0, NULL);
}
static int quiet(int q) {
    struct kevent e;
    return kevent(q, NULL, 0, &e, 1, &immediate) == 0;
}
static int expect(int q, int fd, unsigned notes, uintptr_t cookie) {
    struct kevent e = {0};
    int n = kevent(q, NULL, 0, &e, 1, &bounded);
    if (n == 1 && e.ident == (uintptr_t)fd && e.filter == EVFILT_VNODE &&
        !(e.flags & EV_ERROR) && e.fflags == notes && e.udata == (void *)cookie)
        return 1;
    fprintf(stderr, "expected fd=%d notes=%u cookie=%u; got count=%d fd=%u filter=%d notes=%u flags=%u cookie=%u\n",
            fd, notes, (unsigned)cookie, n, (unsigned)e.ident, (int)e.filter, e.fflags,
            (unsigned)e.flags, (unsigned)(uintptr_t)e.udata);
    return 0;
}
static int write_text(const char *path, int flags, const char *s) {
    int fd = open(path, flags | O_WRONLY, 0600);
    if (fd < 0) return -1;
    int ok = write(fd, s, strlen(s)) == (ssize_t)strlen(s);
    return close(fd) == 0 && ok ? 0 : -1;
}
#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "editor file watch line %d: %s (errno %d)\n", __LINE__, #expr, errno); goto done; } } while (0)

int main(void) {
    char dir[] = "/tmp/scion-editor-watch-XXXXXX";
    char doc[128], moved[128], draft[128], text[4] = {0};
    int dq = -1, fq = -1, d = -1, f = -1, replacement = -1, ok = 0;
    if (!mkdtemp(dir)) { perror("mkdtemp"); return 1; }
    snprintf(doc, sizeof doc, "%s/document", dir);
    snprintf(moved, sizeof moved, "%s/renamed", dir);
    snprintf(draft, sizeof draft, "%s/draft", dir);

    CHECK((d = open(dir, O_RDONLY)) >= 0 && (dq = kqueue()) >= 0 && (fq = kqueue()) >= 0);
    CHECK(subscribe(dq, d, EV_ADD | EV_CLEAR, NOTE_WRITE, 11) == 0 && quiet(dq));
    CHECK(write_text(doc, O_CREAT | O_EXCL, "seed") == 0);
    CHECK(expect(dq, d, NOTE_WRITE, 11) && quiet(dq));
    CHECK((f = open(doc, O_RDONLY)) >= 0);

    /* Unreported append, then EV_ADD with a new cookie. Preserve the event
       once, deliver with the updated cookie, and don't create a duplicate. */
    CHECK(subscribe(fq, f, EV_ADD | EV_CLEAR, NOTE_WRITE | NOTE_EXTEND, 21) == 0 && quiet(fq));
    CHECK(write_text(doc, O_APPEND, "+") == 0);
    CHECK(subscribe(fq, f, EV_ADD | EV_CLEAR, NOTE_WRITE | NOTE_EXTEND, 22) == 0);
    CHECK(expect(fq, f, NOTE_WRITE | NOTE_EXTEND, 22) && quiet(fq));

    /* A separate, closed writer edits in place: this is not another append.
       A reader viewing the watched file should not subsequently trip the watch. */
    CHECK(subscribe(fq, f, EV_ADD | EV_CLEAR, NOTE_WRITE | NOTE_EXTEND, 23) == 0);
    CHECK(write_text(doc, 0, "edit") == 0);
    CHECK(expect(fq, f, NOTE_WRITE, 23) && quiet(fq));
    CHECK(read(f, text, sizeof text) == sizeof text && !memcmp(text, "edit", sizeof text));
    CHECK(quiet(fq));

    CHECK(subscribe(fq, f, EV_ADD | EV_CLEAR, NOTE_RENAME, 24) == 0 && quiet(fq));
    CHECK(rename(doc, moved) == 0);
    CHECK(expect(fq, f, NOTE_RENAME, 24) && quiet(fq));
    CHECK(expect(dq, d, NOTE_WRITE, 11) && quiet(dq));

    /* The descriptor stays attached to the renamed file. A sibling creation
       or edit is not a deletion of the watched file. */
    CHECK(subscribe(fq, f, EV_ADD | EV_CLEAR, NOTE_DELETE, 25) == 0);
    CHECK(write_text(draft, O_CREAT | O_EXCL, "new!") == 0);
    CHECK(expect(dq, d, NOTE_WRITE, 11) && quiet(fq));
    CHECK(unlink(moved) == 0);
    CHECK(expect(fq, f, NOTE_DELETE, 25) && quiet(fq));
    CHECK(expect(dq, d, NOTE_WRITE, 11) && quiet(dq));
    { int closed_fd = f; CHECK(close(f) == 0); f = -1;
      CHECK(subscribe(fq, closed_fd, EV_DELETE, 0, 0) == -1 && errno == ENOENT); }

    /* Common save-by-replacement: the editor must reread the pathname. A
       directory notification is not a promise that an old fd retargets. */
    CHECK(write_text(doc, O_CREAT | O_EXCL, "old!") == 0);
    CHECK(expect(dq, d, NOTE_WRITE, 11) && quiet(dq));
    CHECK(rename(draft, doc) == 0);
    CHECK(expect(dq, d, NOTE_WRITE, 11) && quiet(dq));
    CHECK((replacement = open(doc, O_RDONLY)) >= 0);
    CHECK(read(replacement, text, sizeof text) == sizeof text && !memcmp(text, "new!", sizeof text));
    CHECK(quiet(fq));

    CHECK(subscribe(fq, replacement, EV_ADD | EV_CLEAR, NOTE_EXTEND, 26) == 0);
    CHECK(write_text(doc, 0, "same") == 0 && quiet(fq));
    CHECK(write_text(doc, O_APPEND, "!") == 0 && expect(fq, replacement, NOTE_EXTEND, 26));
    CHECK(subscribe(fq, replacement, EV_DELETE, 0, 0) == 0);
    CHECK(write_text(doc, O_APPEND, "!") == 0 && quiet(fq));
    CHECK(subscribe(dq, d, EV_DELETE, 0, 0) == 0);
    CHECK(unlink(doc) == 0 && quiet(dq));
    ok = 1;
done:
    if (replacement >= 0 && close(replacement)) ok = 0;
    if (f >= 0 && close(f)) ok = 0;
    if (d >= 0 && close(d)) ok = 0;
    if (fq >= 0 && close(fq)) ok = 0;
    if (dq >= 0 && close(dq)) ok = 0;
    unlink(draft); unlink(moved); unlink(doc);
    if (rmdir(dir)) { perror("clean workspace"); ok = 0; }
    if (ok) puts("EDITOR FILE WATCH OK: directory entries, in-place edit, pending update, rename, delete, atomic replacement and cleanup");
    return ok ? 0 : 1;
}
