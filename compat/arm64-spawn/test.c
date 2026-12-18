/* ARM64 Mach-O self-spawn tests. An optional second argument names the
 * Windows probe. Only the native launcher sets the sentinel environment. */
#include <spawn.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return __LINE__; } } while (0)

static int reap(pid_t pid) {
    int st = -1;
    CHECK(waitpid(pid, &st, 0) == pid);
    if (st != 0) fprintf(stderr, "Child exit status %d\n", st);
    CHECK(st == 0);
    return 0;
}
static int child(const char *kind, const char *inherited) {
    CHECK(!getenv("SCION_RAW_ARGS") && !getenv("SCION_SPAWN_FDS"));
    CHECK(!getenv("scion_raw_args") && !getenv("scion_spawn_fds"));
    CHECK(getenv("SCION_FD_MARKER") && !strcmp(getenv("SCION_FD_MARKER"), "kept"));
    char bytes[8] = {0};
    if (!strcmp(kind, "empty")) {
        CHECK(read(0, bytes, 1) == -1 && errno == EBADF);
        CHECK(write(1, "Y", 1) == -1 && errno == EBADF);
        CHECK(write(2, "Z", 1) == -1 && errno == EBADF);
        return 0;
    }
    CHECK(!strcmp(kind, "guest") && inherited);
    CHECK(read(13, bytes, 1) == -1 && errno == EBADF);
    CHECK(read(51, bytes, 1) == -1 && errno == EBADF);
    CHECK(read(84, bytes, 4) == 4 && !memcmp(bytes,"ping",4));
    CHECK(read(84, bytes, 1) == 0);
    CHECK(read(atoi(inherited), bytes, 1) == 1 && bytes[0] == 'x');
    memset(bytes, 0x7f, sizeof(bytes));
    CHECK(read(52, bytes, sizeof(bytes)) == sizeof(bytes));
    for (size_t i=0; i<sizeof(bytes); ++i) CHECK(!bytes[i]);
    CHECK(write(75, "pong", 4) == 4);
    CHECK(write(1, "!", 1) == 1);
    CHECK(!close(75) && !close(1) && !close(52) && !close(84));
    return 0;
}
static int run_guest(const char *exe) {
    int in[2], out[2], extra[2];
    CHECK(!pipe(in) && !pipe(out) && !pipe(extra));
    CHECK(write(in[1], "ping", 4) == 4 && !close(in[1]));
    CHECK(write(extra[1], "x", 1) == 1 && !close(extra[1]));
    // Intentionally include mixed-case private keys. The launcher must
    // discard both before serializing its own private descriptor map.
    char *env[] = {"scion_raw_args=bad","Scion_Spawn_Fds=bad","SCION_FD_MARKER=kept",NULL};
    posix_spawnattr_t attr;
    posix_spawn_file_actions_t fa;
    CHECK(!posix_spawnattr_init(&attr));
    CHECK(!posix_spawnattr_setflags(&attr, POSIX_SPAWN_CLOEXEC_DEFAULT));
    CHECK(!posix_spawn_file_actions_init(&fa));
    CHECK(!posix_spawn_file_actions_addinherit_np(&fa,2));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,in[0],13));
    CHECK(!posix_spawn_file_actions_addclose(&fa,in[0]));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,13,84));
    CHECK(!posix_spawn_file_actions_addclose(&fa,13));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,out[1],75));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,75,1));
    CHECK(!posix_spawn_file_actions_addclose(&fa,out[1]));
    CHECK(!posix_spawn_file_actions_addinherit_np(&fa,extra[0]));
    CHECK(!posix_spawn_file_actions_addopen(&fa,51,"/dev/zero",O_RDONLY,0));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,51,52));
    CHECK(!posix_spawn_file_actions_addclose(&fa,51));
    char fd[20];
    snprintf(fd,sizeof(fd),"%d",extra[0]);
    char *argv[] = {(char *)exe,"guest",fd,NULL};
    pid_t pid;
    CHECK(!posix_spawn(&pid,exe,&fa,&attr,argv,env));
    CHECK(!posix_spawn_file_actions_destroy(&fa));
    CHECK(!close(extra[0]) && !close(in[0]) && !close(out[1]));
    CHECK(!reap(pid));
    char reply[8] = {0};
    CHECK(read(out[0],reply,sizeof(reply)) == 5 && !memcmp(reply,"pong!",5));
    CHECK(read(out[0],reply,1) == 0 && !close(out[0]));
    CHECK(!posix_spawn_file_actions_init(&fa));
    CHECK(!posix_spawn_file_actions_addclose(&fa,2));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,2,47));
    CHECK(posix_spawn(&pid,exe,&fa,&attr,argv,env) == EBADF);
    CHECK(!posix_spawn_file_actions_destroy(&fa));
    char *empty[] = {(char *)exe,"empty",NULL};
    CHECK(!posix_spawn(&pid,exe,NULL,&attr,empty,env));
    CHECK(!reap(pid));
    CHECK(!posix_spawnattr_destroy(&attr));
    puts("SPAWN OK: ordered dup2, inherit, open, close, pipe EOF, empty descriptor set and private environment");
    return 0;
}
int main(int argc, char **argv) {
    if (argc >= 2 && (!strcmp(argv[1],"guest") || !strcmp(argv[1],"empty")))
        return child(argv[1], argc >= 3 ? argv[2] : NULL);
    if (argc == 2) {
        char *av[] = {argv[1],"verify",NULL};
        pid_t pid;
        CHECK(!posix_spawn(&pid,argv[1],NULL,NULL,av,NULL));
        CHECK(!reap(pid));
        puts("HANDLE FILTER OK: native child did not inherit unrelated handle");
    }
    CHECK(!run_guest(argv[0]));
    return 0;
}
