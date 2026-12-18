/* Guest-only file and sandbox API contract. Never apply a real policy here. */
extern int creat(const char *, unsigned short), open(const char *, int, ...);
extern int close(int), unlink(const char *), puts(const char *), getpid(void), *__error(void);
extern int pipe(int *), dup(int), dup2(int,int), setenv(const char *,const char *,int);
extern char *strstr(const char *,const char *);
extern long read(int, void *, unsigned long), write(int, const void *, unsigned long);
extern void *sandbox_create_params(void);
extern int sandbox_set_param(void *, const char *, const char *);
extern void sandbox_free_params(void *), sandbox_free_error(char *);
extern void *sandbox_compile_string(const char *, void *, char **);
extern int sandbox_apply(const void *), sandbox_check(int, const char *, int, ...);
extern int sandbox_init(const char *, unsigned long, char **);
extern int sandbox_init_with_parameters(const char *, unsigned long, const char *const *, char **);
extern int thread_switch(unsigned, int, unsigned);
extern unsigned long long mach_absolute_time(void);
#define REQUIRE(x) do { if (!(x)) { puts("FAIL " #x); return __LINE__; } } while (0)

static int check_thread_switch(void) {
    REQUIRE(thread_switch(0,-1,0)==4 && thread_switch(0,6,0)==4);
    REQUIRE(thread_switch(1,4,1)==46 && thread_switch(1,5,1)==46);
    REQUIRE(!thread_switch(0,0,0) && !thread_switch(0xffffffff,0,0));
    REQUIRE(!thread_switch(0,1,1)); /* Chromium spin-wait */
    REQUIRE(!thread_switch(0,4,1));
    REQUIRE(!thread_switch(0,2,0));
    unsigned long long start=mach_absolute_time();
    REQUIRE(!thread_switch(0,2,8));
    REQUIRE(mach_absolute_time()-start>=8000000);
    start=mach_absolute_time();
    REQUIRE(!thread_switch(0,3,2000));
    unsigned long long elapsed=mach_absolute_time()-start;
    REQUIRE(elapsed>=2000000 && elapsed<1000000000);
    REQUIRE(!thread_switch(0,5,1));
    puts("THREAD SWITCH OK: scheduler yield, temporary depression and timed waits");
    return 0;
}

static int check_diagnostics(void) {
    const char *mode = "SCION_CHILD_DIAGNOSTICS";
    const char *pairs[] = {"private-key","private-value","another-key","another-value",0};
    void *p = sandbox_create_params();
    REQUIRE(p && !sandbox_set_param(p,pairs[0],pairs[1]));
    int ends[2], saved = dup(2);
    REQUIRE(saved>=0 && !pipe(ends) && dup2(ends[1],2)==2 && !close(ends[1]));
    REQUIRE(!setenv(mode,"0",1));
    REQUIRE(sandbox_init("disabled-policy",0,0)==-1 && *__error()==45);
    REQUIRE(!setenv(mode,"1",1));
    REQUIRE(!sandbox_compile_string("(version 1)(deny default)",p,0) && *__error()==45);
    REQUIRE(sandbox_init_with_parameters("private policy fixture",0,pairs,0)==-1 && *__error()==45);
    REQUIRE(sandbox_init("private-name",1,0)==-1 && *__error()==45);
    REQUIRE(sandbox_apply((void *)1)==-1 && *__error()==45);
    /* Probe reads cannot turn rejected input into a guest fault. */
    REQUIRE(sandbox_init_with_parameters((void *)1,0,(void *)1,0)==-1 && *__error()==45);
    static char overlong[65537];
    for (int i=0;i<65536;++i) overlong[i]='x';
    REQUIRE(!sandbox_compile_string(overlong,p,0) && *__error()==45);
    REQUIRE(dup2(saved,2)==2 && !close(saved));
    char log[4096] = {0};
    unsigned long used = 0;
    while (used<sizeof(log)-1) {
        long n=read(ends[0],log+used,sizeof(log)-1-used);
        REQUIRE(n>=0);
        if (!n) break;
        used+=(unsigned long)n;
    }
    REQUIRE(used<sizeof(log)-1 && !close(ends[0]));
    sandbox_free_params(p);
    REQUIRE(!strstr(log,"private") && !strstr(log,"another") && !strstr(log,"disabled") &&
            !strstr(log,"(version") && !strstr(log,"xxxx"));
    int lines=0;
    for(char *s=log; (s=strstr(s,"[scion:sandbox] pid=")); ++s) ++lines;
    REQUIRE(lines==6);
    REQUIRE(strstr(log,"api=sandbox_compile_string type=source params=1 bytes=25 sha256="
                       "1461895e6bcd6c38bd544c1de59e38271d7a934e98626e287e5277a2e4e045c0 errno=45"));
    REQUIRE(strstr(log,"api=sandbox_init_with_parameters type=source params=2 bytes=22 sha256="
                       "78864aebd2fa495d138955a5ddb8da0395bed1ef19517ff00fa32bee7ae7cf8e errno=45"));
    REQUIRE(strstr(log,"api=sandbox_init type=opaque params=0 bytes=-1 sha256=unavailable"));
    REQUIRE(strstr(log,"api=sandbox_apply type=compiled params=0 bytes=-1 sha256=unavailable"));
    REQUIRE(strstr(log,"api=sandbox_init_with_parameters type=source params=-1 bytes=-1 sha256=unavailable"));
    REQUIRE(strstr(log,"api=sandbox_compile_string type=source params=1 bytes=-1 sha256=unavailable"));
    puts("SANDBOX PROBE OK: explicit opt-in, bounded reads, redaction and refusals");
    return 0;
}
int main(void) {
    REQUIRE(!check_thread_switch());
    int fd = creat("darwin.tmp",0600);
    REQUIRE(fd >= 0 && write(fd,"xyz",3) == 3 && close(fd) == 0);
    fd = creat("darwin.tmp",0600);
    REQUIRE(fd >= 0 && write(fd,"a",1) == 1 && close(fd) == 0);
    fd = open("darwin.tmp",0);
    char buf[3];
    REQUIRE(fd >= 0 && read(fd,buf,3) == 1 && buf[0] == 'a' && !close(fd));
    REQUIRE(!unlink("darwin.tmp"));
    void *p = sandbox_create_params();
    REQUIRE(p && !sandbox_set_param(p,"name","example"));
    REQUIRE(sandbox_set_param(p,"name","duplicate") != 0);
    REQUIRE(sandbox_check(getpid(),0,0) == 0);
    char *error = 0;
    REQUIRE(!sandbox_compile_string("(version 1)(deny default)",p,&error) && error && *error);
    REQUIRE(*__error() == 45);
    sandbox_free_error(error);
    sandbox_free_params(p);
    error = 0;
    REQUIRE(sandbox_init_with_parameters("",0,0,&error) != 0 && error);
    sandbox_free_error(error);
    REQUIRE(sandbox_apply(0) != 0);
    REQUIRE(!check_diagnostics());
    puts("DARWIN OK: creat truncates and unsupported sandbox policies fail");
    return 0;
}
