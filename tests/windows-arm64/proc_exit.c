/* Verify EVFILT_PROC without racing startup. The child cannot exit normally
 * until its parent has registered a watch and explicitly released the gate. */
#include <errno.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/event.h>
#include <sys/wait.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s (errno %d)\n", \
    __LINE__,#x,errno); return 1; } } while (0)

enum { CHILD_EXIT = 37 };
static int reap(pid_t child) {
    int status = 0;
    pid_t got = 0;
    for (unsigned i = 0; i < 200 && !got; ++i) {
        got = waitpid(child,&status,WNOHANG);
        if (!got) usleep(10000);
    }
    CHECK(got == child && WIFEXITED(status) && WEXITSTATUS(status) == CHILD_EXIT);
    return 0;
}
static int run(const char *exe, int reapFirst) {
    int queue = kqueue();
    CHECK(queue >= 0);
    int alias = dup(queue);
    CHECK(alias >= 0 && alias != queue);

    int gate[2];
    CHECK(!pipe(gate));
    posix_spawn_file_actions_t actions;
    CHECK(!posix_spawn_file_actions_init(&actions));
    CHECK(!posix_spawn_file_actions_adddup2(&actions,gate[0],0));
    CHECK(!posix_spawn_file_actions_addclose(&actions,gate[0]));
    CHECK(!posix_spawn_file_actions_addclose(&actions,gate[1]));
    char *args[] = {(char *)exe,"wait-for-parent",NULL};
    pid_t child;
    CHECK(!posix_spawn(&child,exe,&actions,NULL,args,NULL));
    CHECK(!posix_spawn_file_actions_destroy(&actions));
    CHECK(!close(gate[0]));

    struct kevent change, event;
    int cookie = reapFirst;
    struct timespec poll = {0,0}, early = {0,10000000}, deadline = {2,0};
    EV_SET(&change,(uintptr_t)child,EVFILT_PROC,EV_ADD|EV_ONESHOT,NOTE_EXIT,0,&cookie);
    CHECK(kevent(alias,&change,1,NULL,0,&poll) == 0);
    CHECK(!close(alias));
    CHECK(kevent(queue,NULL,0,&event,1,&early) == 0);
    int status;
    CHECK(waitpid(child,&status,WNOHANG) == 0);
    CHECK(write(gate[1],"x",1) == 1 && !close(gate[1]));

    /* The event watch and waitpid own independent references to the child. */
    if (reapFirst) CHECK(!reap(child));
    CHECK(kevent(queue,NULL,0,&event,1,&deadline) == 1);
    CHECK(event.ident == (uintptr_t)child && event.filter == EVFILT_PROC);
    CHECK(!(event.flags & EV_ERROR) && (event.fflags & NOTE_EXIT));
    CHECK(event.udata == &cookie);
    CHECK(kevent(queue,NULL,0,&event,1,&poll) == 0);
    if (!reapFirst) CHECK(!reap(child));
    CHECK(kevent(queue,NULL,0,&event,1,&early) == 0);
    CHECK(!close(queue));
    return 0;
}
int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1],"wait-for-parent")) {
        char byte;
        return read(0,&byte,1) == 1 && byte == 'x' ? CHILD_EXIT : 2;
    }
    CHECK(!run(argv[0],0));
    CHECK(!run(argv[0],1));
    puts("PROC EXIT OK: kqueue alias, NOTE_EXIT, udata, one-shot and independent waitpid");
    return 0;
}
