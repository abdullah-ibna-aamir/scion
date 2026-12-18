/* Guest-only file and sandbox API contract. Never apply a real policy here. */
extern int creat(const char *, unsigned short), open(const char *, int, ...);
extern int close(int), unlink(const char *), puts(const char *), getpid(void), *__error(void);
extern long read(int, void *, unsigned long), write(int, const void *, unsigned long);
extern void *sandbox_create_params(void);
extern int sandbox_set_param(void *, const char *, const char *);
extern void sandbox_free_params(void *), sandbox_free_error(char *);
extern void *sandbox_compile_string(const char *, void *, char **);
extern int sandbox_apply(const void *), sandbox_check(int, const char *, int, ...);
extern int sandbox_init_with_parameters(const char *, unsigned long, const char *const *, char **);
#define REQUIRE(x) do { if (!(x)) { puts("FAIL " #x); return __LINE__; } } while (0)
int main(void) {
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
    puts("DARWIN OK: creat truncates and unsupported sandbox policies fail");
    return 0;
}
