/* Local IPC smoke test. No TCP port, external service or second process. */
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define CHECK(expr) do { \
    if (!(expr)) { \
        fprintf(stderr, "FAIL line %d, %s, errno %d\n", __LINE__, #expr, errno); \
        result = 1; goto cleanup; \
    } \
} while (0)

int main(int argc, char **argv) {
    int result = 0, server = -1, client = -1, peer = -1;
    int created = 0, bound = 0, linked = 0;
    char dir[32], link[64], buf[32];
    struct stat st;
    struct sockaddr_un addr = {0};
    snprintf(dir, sizeof dir, "ipc-%d", getpid());
    snprintf(link, sizeof link, "%s/lock", dir);
    snprintf(addr.sun_path, sizeof addr.sun_path, "%s/socket", dir);
    addr.sun_family = AF_UNIX;
    addr.sun_len = sizeof addr;
    const struct sockaddr *sa = (const struct sockaddr *)&addr;

    CHECK(mkdir(dir, 0700) == 0);
    created = 1;
    CHECK(stat(dir, &st) == 0);
    CHECK(S_ISDIR(st.st_mode) && (st.st_mode & 0777) == 0700);
    puts("PRIVATE DIRECTORY OK");
    CHECK((server = socket(AF_UNIX, SOCK_STREAM, 0)) >= 0);
    CHECK(bind(server, sa, sizeof addr) == 0);
    bound = 1;
    CHECK(listen(server, 1) == 0);
    CHECK((client = socket(AF_UNIX, SOCK_STREAM, 0)) >= 0);
    CHECK(connect(client, sa, sizeof addr) == 0);
    CHECK((peer = accept(server, NULL, NULL)) >= 0);
    CHECK(write(client, "ping", 4) == 4);
    CHECK(read(peer, buf, 4) == 4 && !memcmp(buf, "ping", 4));
    CHECK(write(peer, "pong", 4) == 4);
    CHECK(read(client, buf, 4) == 4 && !memcmp(buf, "pong", 4));
    CHECK(close(peer) == 0); peer = -1;
    CHECK(close(client) == 0); client = -1;
    CHECK(close(server) == 0); server = -1;
    CHECK(unlink(addr.sun_path) == 0);
    bound = 0;
    puts("LOCAL SOCKET OK");

    if (argc == 2 && !strcmp(argv[1], "links")) {
        // Chromium uses dangling relative symbolic links for process locks.
        CHECK(symlink("machine-123", link) == 0);
        linked = 1;
        memset(buf, '!', sizeof buf);
        CHECK(readlink(link, buf, 4) == 4 && !memcmp(buf, "mach!", 5));
        CHECK(readlink(link, buf, sizeof buf) == 11 && !memcmp(buf, "machine-123!", 12));
        CHECK(unlink(link) == 0);
        linked = 0;
        puts("SYMLINK OK");
    }
cleanup:
    if (peer >= 0) close(peer);
    if (client >= 0) close(client);
    if (server >= 0) close(server);
    if (bound) unlink(addr.sun_path);
    if (linked) unlink(link);
    if (created && rmdir(dir)) result = 1;
    return result;
}
