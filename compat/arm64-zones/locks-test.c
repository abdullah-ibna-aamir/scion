/* ARM64 Mach-O children exercise SQLite-style advisory byte ranges using
 * public Darwin APIs. Each child reopens the file independently. */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL locks %d: %s (errno %d)\n", __LINE__, #x, errno); return 1; } } while (0)

enum { pending = 0x40000000, reserved = pending + 1, readers = pending + 2 };
static int lock_range(int fd, int command, int type, off_t pos, off_t length) {
    struct flock f = {.l_type=type, .l_start=pos, .l_len=length, .l_whence=SEEK_SET};
    return fcntl(fd,command,&f);
}
static int check_owner(int fd, off_t pos, int type, pid_t pid, off_t lo, off_t length) {
    struct flock f = {.l_type=F_WRLCK, .l_start=pos, .l_len=1, .l_whence=SEEK_SET};
    CHECK(!fcntl(fd,F_GETLK,&f) && f.l_type == type);
    if (type != F_UNLCK) CHECK(f.l_pid == pid && f.l_whence == SEEK_SET && f.l_start == lo && f.l_len == length);
    return 0;
}
static int child(char *role, char *name, pid_t parent) {
    int fd = open(name,O_RDWR);
    CHECK(fd >= 0);
    if (!strcmp(role,"sqlite")) {
        CHECK(!check_owner(fd,reserved,F_WRLCK,parent,reserved,1));
        CHECK(!check_owner(fd,readers,F_RDLCK,parent,readers,510));
        CHECK(lock_range(fd,F_SETLK,F_WRLCK,reserved,1) == -1 && errno == EAGAIN);
        CHECK(!lock_range(fd,F_SETLK,F_RDLCK,readers,510));
        CHECK(lock_range(fd,F_SETLK,F_WRLCK,readers,510) == -1 && errno == EAGAIN);
        /* Exit while holding a lock. Other processes must recover it. */
        CHECK(!lock_range(fd,F_SETLK,F_WRLCK,pending,1));
        return 0;
    }
    if (!strcmp(role,"split")) {
        CHECK(!check_owner(fd,0,F_WRLCK,parent,0,3));
        CHECK(!check_owner(fd,3,F_UNLCK,0,0,0));
        CHECK(!check_owner(fd,5,F_WRLCK,parent,5,5));
        CHECK(!check_owner(fd,10,F_RDLCK,parent,10,10));
        CHECK(!check_owner(fd,20,F_WRLCK,parent,20,0));
        CHECK(!lock_range(fd,F_SETLK,F_WRLCK,3,2));
        return 0;
    }
    if (!strcmp(role,"wait")) {
        CHECK(!check_owner(fd,0,F_WRLCK,parent,0,3));
        CHECK(pwrite(fd,"!",1,0) == 1);  /* advisory locks permit ordinary I/O */
        CHECK(!lock_range(fd,F_SETLKW,F_WRLCK,0,0));
        return 0;
    }
    if (!strcmp(role,"flock")) {
        CHECK(flock(fd,LOCK_EX|LOCK_NB) == -1 && errno == EWOULDBLOCK);
        return 0;
    }
    return 1;
}
static int run(char *self, char *role, char *name, int drop_fd) {
    char pid[32];
    snprintf(pid,sizeof(pid),"%d",getpid());
    char *args[] = {self,role,name,pid,NULL}, *env[] = {NULL};
    pid_t peer;
    CHECK(!posix_spawn(&peer,self,NULL,NULL,args,env));
    if (drop_fd >= 0) {
        char b = 0;
        for (int i=0; i<1000 && b != '!'; ++i) {
            CHECK(pread(drop_fd,&b,1,0) == 1);
            usleep(3000);
        }
        CHECK(b == '!');
        usleep(30000);
        CHECK(!close(drop_fd));
    }
    int status;
    CHECK(waitpid(peer,&status,0) == peer && WIFEXITED(status) && WEXITSTATUS(status) == 0);
    return 0;
}
static int upgrades;
static void *upgrade(void *arg) {
    int fd = *(int *)arg;
    if (!flock(fd,LOCK_EX) && !flock(fd,LOCK_UN))
        __atomic_add_fetch(&upgrades,1,__ATOMIC_RELEASE);
    return NULL;
}
static int conversions(char *name) {
    int a = open(name,O_RDWR), b = open(name,O_RDWR);
    pthread_t t1, t2;
    CHECK(a >= 0 && b >= 0 && !flock(a,LOCK_SH) && !flock(b,LOCK_SH));
    CHECK(!pthread_create(&t1,NULL,upgrade,&a) && !pthread_create(&t2,NULL,upgrade,&b));
    for (int i=0; i<200 && __atomic_load_n(&upgrades,__ATOMIC_ACQUIRE) != 2; ++i) usleep(10000);
    int result = __atomic_load_n(&upgrades,__ATOMIC_ACQUIRE);
    CHECK(!close(a) && !close(b));
    CHECK(!pthread_join(t1,NULL) && !pthread_join(t2,NULL));
    CHECK(result == 2);
    return 0;
}
static int fixture(char *self, char *name, int fd) {
    char path[1024];
    CHECK(fcntl(fd,F_GETFD) >= 0 && !fcntl(fd,F_GETPATH,path) && path[0]);
    CHECK(write(fd,"abcdefgh",8) == 8);
    CHECK(fcntl(fd,F_SETLK,(void *)0) == -1 && errno == EFAULT);
    CHECK(lock_range(-1,F_SETLK,F_WRLCK,0,1) == -1 && errno == EBADF);
    CHECK(lock_range(fd,F_SETLK,F_WRLCK,-1,1) == -1 && errno == EINVAL);
    CHECK(lock_range(fd,F_SETLK,F_WRLCK,INT64_MAX,2) == -1 && errno == EOVERFLOW);
    CHECK(lock_range(fd,F_SETLK,0,0,1) == -1 && errno == EINVAL);
    CHECK(flock(fd,LOCK_SH|LOCK_EX|LOCK_NB) == -1 && errno == EINVAL);
    CHECK(flock(fd,LOCK_EX|16) == -1 && errno == EINVAL);
    int reader = open(name,O_RDONLY);
    CHECK(reader >= 0 && lock_range(reader,F_SETLK,F_WRLCK,0,1) == -1 && errno == EBADF && !close(reader));
    int writer = open(name,O_WRONLY);
    CHECK(writer >= 0 && lock_range(writer,F_SETLK,F_RDLCK,0,1) == -1 && errno == EBADF && !close(writer));
    int pair[2];
    CHECK(!pipe(pair));
    CHECK(lock_range(pair[0],F_SETLK,F_RDLCK,0,1) == -1 && errno == ENOTSUP);
    CHECK(!close(pair[0]) && !close(pair[1]));

    /* Adjacent equal ranges must coalesce. Exhaustion on fragmented
     * ranges must preserve the last committed table. */
    for (int i=0; i<300; ++i) CHECK(!lock_range(fd,F_SETLK,F_RDLCK,i,1));
    CHECK(!lock_range(fd,F_SETLK,F_UNLCK,0,0));
    for (int i=0; i<256; ++i) CHECK(!lock_range(fd,F_SETLK,F_WRLCK,2*i,1));
    CHECK(lock_range(fd,F_SETLK,F_WRLCK,512,1) == -1 && errno == ENOLCK);
    CHECK(lock_range(fd,F_SETLK,F_WRLCK,514,1) == -1 && errno == ENOLCK);
    struct flock current = {.l_type=F_UNLCK,.l_start=-8,.l_len=1,.l_whence=SEEK_CUR};
    CHECK(!fcntl(fd,F_SETLK,&current));
    CHECK(!lock_range(fd,F_SETLK,F_WRLCK,512,1));
    CHECK(!lock_range(fd,F_SETLK,F_UNLCK,0,0));

    CHECK(!lock_range(fd,F_SETLK,F_RDLCK,readers,510));
    CHECK(!lock_range(fd,F_SETLK,F_WRLCK,reserved,1));
    CHECK(!check_owner(fd,reserved,F_UNLCK,0,0,0));  /* our own process */
    CHECK(!run(self,"sqlite",name,-1));
    CHECK(!lock_range(fd,F_SETLK,F_WRLCK,pending,512));
    CHECK(!lock_range(fd,F_SETLK,F_UNLCK,0,0));
    CHECK(!lock_range(fd,F_SETLK,F_WRLCK,0,0));
    CHECK(!lock_range(fd,F_SETLK,F_RDLCK,10,10));
    struct flock gap = {.l_type=F_UNLCK,.l_start=-3,.l_len=-2,.l_whence=SEEK_END};
    CHECK(!fcntl(fd,F_SETLK,&gap));
    CHECK(!run(self,"split",name,-1));
    int other = open(name,O_RDWR);
    CHECK(other >= 0 && !run(self,"wait",name,other));  /* any close releases POSIX locks */
    CHECK(!lock_range(fd,F_SETLK,F_WRLCK,0,0));
    CHECK(!lock_range(fd,F_SETLK,F_UNLCK,0,0));

    int alias = dup(fd);
    other = open(name,O_RDWR);
    CHECK(alias >= 0 && other >= 0);
    CHECK(!flock(fd,LOCK_SH) && !flock(other,LOCK_SH|LOCK_NB));
    CHECK(flock(alias,LOCK_EX|LOCK_NB) == -1 && errno == EWOULDBLOCK);
    CHECK(!flock(other,LOCK_UN) && !flock(alias,LOCK_EX|LOCK_NB));
    CHECK(!close(alias) && !run(self,"flock",name,-1));
    CHECK(flock(other,LOCK_SH|LOCK_NB) == -1 && errno == EWOULDBLOCK);
    CHECK(!close(fd));
    CHECK(!flock(other,LOCK_EX|LOCK_NB) && !flock(other,LOCK_UN) && !close(other));
    CHECK(!conversions(name));
    return 0;
}
int main(int argc, char **argv) {
    if (argc == 4) return child(argv[1],argv[2],atoi(argv[3]));
    char name[96];
    snprintf(name,sizeof(name),"scion-lock-test-%d.tmp",getpid());
    int fd = open(name,O_CREAT|O_EXCL|O_RDWR,0600);
    CHECK(fd >= 0);
    int rc = fixture(argv[0],name,fd);
    CHECK(!unlink(name));
    if (rc) return rc;
    puts("LOCKS OK: SQLite-style ranges, exact owner, split, wait, exit, flock and dup");
    return 0;
}
