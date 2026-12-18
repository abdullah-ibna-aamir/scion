/* ARM64 Mach-O self-spawn tests. An optional second argument names the
 * Windows probe. Only the native launcher sets the sentinel environment. */
#include <spawn.h>
#include <sys/wait.h>
#include <sys/socket.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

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
static int pair_child(const char *arg) {
    CHECK(!getenv("SCION_SPAWN_SOCKETS") && !getenv("SCION_RAW_ARGS"));
    CHECK(arg && !strcmp(arg,"/posix/path with spaces"));
    char buf[8];
    CHECK((fcntl(74,F_GETFL,0) & O_NONBLOCK) != 0);
    CHECK(read(74,buf,1)==-1 && errno==EAGAIN);
    CHECK(!fcntl(74,F_SETFL,0));
    CHECK(!(fcntl(75,F_GETFL,0) & O_NONBLOCK));
    CHECK(send(75,"dgram",5,0)==5);
    CHECK(!close(74) && !close(75));
    CHECK(read(0,buf,4)==4 && !memcmp(buf,"ping",4));
    CHECK(!close(0) && !close(73));
    CHECK(write(1,"pong",4)==4 && !close(1));
    return 0;
}
static int run_pairs(const char *exe) {
    int stream[2], datagram[2];
    CHECK(!socketpair(AF_UNIX,SOCK_STREAM,0,stream));
    CHECK(!socketpair(AF_UNIX,SOCK_DGRAM,0,datagram));
    CHECK(!fcntl(datagram[1],F_SETFL,O_NONBLOCK));
    posix_spawn_file_actions_t fa;
    CHECK(!posix_spawn_file_actions_init(&fa));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,stream[1],0));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,0,1));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,1,73));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,datagram[1],74));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,74,75));
    CHECK(!posix_spawn_file_actions_addclose(&fa,stream[1]));
    CHECK(!posix_spawn_file_actions_addclose(&fa,datagram[1]));
    char *av[] = {(char *)exe,"pair","/posix/path with spaces",NULL};
    char *env[] = {"Scion_Spawn_Sockets=caller-value",NULL};
    pid_t pid;
    CHECK(!posix_spawn(&pid,exe,&fa,NULL,av,env));
    CHECK(!close(stream[1]) && !close(datagram[1]));
    CHECK(write(stream[0],"ping",4)==4);
    CHECK(!reap(pid));
    char reply[8];
    CHECK(read(stream[0],reply,4)==4 && !memcmp(reply,"pong",4));
    CHECK(read(stream[0],reply,1)==0);
    CHECK(recv(datagram[0],reply,sizeof(reply),0)==5 && !memcmp(reply,"dgram",5));
    CHECK(!close(stream[0]) && !close(datagram[0]));
    int other = socket(AF_INET,SOCK_STREAM,0);
    CHECK(other>=0);
    CHECK(!posix_spawn_file_actions_destroy(&fa) && !posix_spawn_file_actions_init(&fa));
    CHECK(!posix_spawn_file_actions_adddup2(&fa,other,77));
    CHECK(posix_spawn(&pid,exe,&fa,NULL,av,env)==ENOTSUP);
    CHECK(!close(other) && !posix_spawn_file_actions_destroy(&fa));
    puts("SOCKETPAIR SPAWN OK: stream stdio, datagram, aliases, nonblocking, EOF and unrelated socket rejection");
    return 0;
}
/* libuv-style child stdio uses three independent stream pairs. A normal
 * process return must preserve queued bytes even after dup2 changes fd 1.
 * Deliberately leave one unread byte of stdin and all aliases open. */
static int stream_child(int reset) {
    char gate;
    CHECK(read(0,&gate,1)==1 && gate=='x');
    int out = dup(1);
    CHECK(out>2 && dup2(2,1)==1);
    CHECK(write(out,"out",3)==3);
    if (reset) {
        struct linger linger = {1,0};
        CHECK(!setsockopt(2,SOL_SOCKET,SO_LINGER,&linger,sizeof(linger)));
    } else CHECK(write(1,"err",3)==3);
    return 0;
}
static int run_stream_exit(const char *exe, int reset) {
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attr;
    CHECK(!posix_spawn_file_actions_init(&actions));
    CHECK(!posix_spawnattr_init(&attr));
    CHECK(!posix_spawnattr_setflags(&attr,POSIX_SPAWN_CLOEXEC_DEFAULT));
    int streams[3][2];
    for (int i=0; i<3; ++i) {
        CHECK(!socketpair(AF_UNIX,SOCK_STREAM,0,streams[i]));
        CHECK(!posix_spawn_file_actions_adddup2(&actions,streams[i][1],i));
    }
    char *av[] = {(char *)exe,reset==2 ? "error-stream" : reset ? "abortive-stream":"normal-stream",NULL};
    pid_t pid;
    CHECK(!posix_spawn(&pid,exe,&actions,&attr,av,NULL));
    CHECK(!posix_spawn_file_actions_destroy(&actions));
    CHECK(!posix_spawnattr_destroy(&attr));
    for (int i=0; i<3; ++i) {
        CHECK(!close(streams[i][1]));
        CHECK(!fcntl(streams[i][0],F_SETFL,O_NONBLOCK));
    }
    CHECK(write(streams[0][0],"xy",2)==2);
    if (reset == 2) {
        int status = 0;
        CHECK(waitpid(pid,&status,0)==pid && WIFEXITED(status) && WEXITSTATUS(status)==134);
    } else CHECK(!reap(pid));
    for (int i=0; i<3; ++i) {
        char bytes[8];
        int used=0, result=-1;
        for (int tries=0; tries<500; ++tries) {
            result = (int)read(streams[i][0],bytes+used,sizeof(bytes)-used);
            if (result>0) { used+=result; continue; }
            if (result<0 && errno==EAGAIN) { usleep(1000); continue; }
            break;
        }
        if (reset==1 && i==2) CHECK(result==-1 && errno==ECONNRESET);
        else {
            CHECK(result==0);
            if (i) CHECK(used==3 && !memcmp(bytes,i==1?"out":"err",3));
            else CHECK(!used);
        }
        CHECK(!close(streams[i][0]));
    }
    return 0;
}
static int term_byte(int fd) {
    for (int i=0; i<1000; ++i) {
        unsigned char value;
        int n=(int)read(fd,&value,1);
        if (n==1) return value;
        if (!n) return -3; // EOF, distinct from a zero byte of a binary PID
        if (errno!=EAGAIN) return -1;
        usleep(2000);
    }
    return -2;
}
static int term_caught;
static void term_simple(int sig) {
    __atomic_store_n(&term_caught,sig,__ATOMIC_RELEASE);
}
static void term_action(int sig, siginfo_t *info, void *context) {
    int valid = sig==SIGTERM && info && info->si_signo==sig && info->si_code==SI_USER &&
                info->si_pid>0 && context;
    __atomic_store_n(&term_caught,valid ? info->si_pid : -1,__ATOMIC_RELEASE);
}
static int term_child(const char *mode) {
    int ignore = !strcmp(mode,"ignore") || !strcmp(mode,"kill");
    int caught = !strcmp(mode,"catch");
    int simple = !strcmp(mode,"simple");
    struct sigaction action = {0};
    if (ignore) action.sa_handler=SIG_IGN;
    if (simple) action.sa_handler=term_simple;
    if (caught) {
        action.sa_sigaction=term_action;
        action.sa_flags=SA_SIGINFO|SA_RESETHAND;
    }
    CHECK(!sigaction(SIGTERM,&action,NULL));
    CHECK(!fcntl(1,F_SETFL,O_NONBLOCK));
    CHECK(write(1,"rq",2)==2);
    if (ignore) {
        CHECK(term_byte(1)=='x');
        CHECK(write(1,"i",1)==1);
        return 0;
    }
    for (int i=0; i<1000; ++i) {
        int sender=__atomic_exchange_n(&term_caught,0,__ATOMIC_ACQUIRE);
        if (sender && simple) return sender==SIGTERM ? 0 : 42;
        if (sender) CHECK(write(1,&sender,sizeof(sender))==sizeof(sender));
        usleep(2000);
    }
    return 42; // fail if the receiver never sees the default action
}
static int run_term(const char *exe,const char *mode) {
    int stream[2], status=-1;
    CHECK(!socketpair(AF_UNIX,SOCK_STREAM,0,stream));
    posix_spawn_file_actions_t actions;
    CHECK(!posix_spawn_file_actions_init(&actions));
    CHECK(!posix_spawn_file_actions_adddup2(&actions,stream[1],1));
    pid_t pid;
    char *args[]={(char *)exe,"term",(char *)mode,NULL};
    CHECK(!posix_spawn(&pid,exe,&actions,NULL,args,NULL));
    CHECK(!posix_spawn_file_actions_destroy(&actions));
    CHECK(!close(stream[1]) && !fcntl(stream[0],F_SETFL,O_NONBLOCK));
    CHECK(term_byte(stream[0])=='r');
    int forced=!strcmp(mode,"kill"), ignore=!strcmp(mode,"ignore");
    CHECK(!kill(pid,forced ? SIGKILL : SIGTERM));
    if (ignore) {
        usleep(30000);
        CHECK(!waitpid(pid,&status,WNOHANG));
        CHECK(write(stream[0],"x",1)==1);
    } else if (!strcmp(mode,"catch")) {
        CHECK(term_byte(stream[0])=='q');
        int sender=0;
        for (size_t i=0; i<sizeof(sender); ++i) {
            int c=term_byte(stream[0]);
            CHECK(c>=0);
            ((unsigned char *)&sender)[i]=(unsigned char)c;
        }
        CHECK(sender==getpid());
        CHECK(!kill(pid,SIGTERM)); // SA_RESETHAND restored the default
    }
    int done=0;
    for (int i=0; i<1000 && !done; ++i) {
        done=waitpid(pid,&status,WNOHANG);
        if (!done) usleep(2000);
    }
    CHECK(done==pid);
    if (ignore || !strcmp(mode,"simple")) CHECK(WIFEXITED(status) && WEXITSTATUS(status)==0);
    else CHECK(WIFSIGNALED(status) && WTERMSIG(status)==(forced ? SIGKILL : SIGTERM));
    if (!forced) {
        if (strcmp(mode,"catch")) CHECK(term_byte(stream[0])=='q');
        if (ignore) CHECK(term_byte(stream[0])=='i');
        CHECK(term_byte(stream[0])==-3);
    }
    CHECK(!close(stream[0]));
    return 0;
}
int main(int argc, char **argv) {
    if (argc==3 && !strcmp(argv[1],"term")) return term_child(argv[2]);
    if (argc==2 && !strcmp(argv[1],"normal-stream")) return stream_child(0);
    if (argc==2 && !strcmp(argv[1],"error-stream")) return stream_child(0) ? 1 : 134;
    if (argc==2 && !strcmp(argv[1],"abortive-stream")) return stream_child(1);
    if (argc==3 && !strcmp(argv[1],"pair")) return pair_child(argv[2]);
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
    CHECK(!run_pairs(argv[0]));
    CHECK(!run_stream_exit(argv[0],0));
    CHECK(!run_stream_exit(argv[0],1));
    CHECK(!run_stream_exit(argv[0],2));
    puts("STREAM EXIT OK: queued stdout and stderr, aliases, EOF and explicit reset");
    CHECK(!run_term(argv[0],"default"));
    CHECK(!run_term(argv[0],"ignore"));
    CHECK(!run_term(argv[0],"simple"));
    CHECK(!run_term(argv[0],"catch"));
    CHECK(!run_term(argv[0],"kill"));
    puts("SIGTERM OK: clean EOF, ignore, sender PID, handler reset and SIGKILL");
    return 0;
}
