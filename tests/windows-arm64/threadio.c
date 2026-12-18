#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>

static pthread_key_t key;
static char token, parent_token;
static int worker_value;

static void *worker(void *arg) {
    if (pthread_getspecific(key) || pthread_setspecific(key, arg) || pthread_getspecific(key) != &token)
        return NULL;
    worker_value = 1234;
    return arg;
}
int main(int argc, char **argv) {
    pthread_t thread;
    if (pthread_key_create(&key, NULL) || pthread_setspecific(key, &parent_token)) return 1;
    if (pthread_create(&thread, NULL, worker, &token)) return 2;
    void *value = NULL;
    if (pthread_join(thread, &value)) return 3;
    if (value != &token || worker_value != 1234 || pthread_getspecific(key) != &parent_token) return 4;
    pthread_key_delete(key);
    puts("PTHREAD TLS OK");
    fflush(stdout);
    const char *name = argc > 1 ? argv[1] : "scion-arm64-smoke.txt";
    int fd = open(name, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0) return 5;
    static const char payload[] = "SCION ARM64 FILE IO";
    int ok = write(fd, payload, sizeof(payload)) == sizeof(payload);
    close(fd);
    char result[sizeof(payload)];
    fd = open(name, O_RDONLY);
    if (fd < 0) return 6;
    ok = ok && read(fd, result, sizeof(result)) == sizeof(result);
    close(fd);
    if (unlink(name)) return 7;
    if (!ok || memcmp(payload, result, sizeof(payload))) return 8;
    puts("FILE IO OK");
    return 0;
}
