/* Native CLI signal contract: public POSIX/Darwin API behavior only. */
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>

static volatile sig_atomic_t basic_calls, info_calls, bad;
static int ready, stop;
static void basic(int sig) { if (sig != SIGUSR1) bad = 1; ++basic_calls; }
static void info(int sig, siginfo_t *si, void *ctx) {
    if (sig != SIGUSR1 || !si || si->si_signo != sig || si->si_pid != getpid() || !ctx) bad = 1;
    ++info_calls;
}
static void *worker(void *unused) {
    (void)unused;
    __atomic_store_n(&ready, 1, __ATOMIC_RELEASE);
    while (!__atomic_load_n(&stop, __ATOMIC_ACQUIRE)) usleep(1000);
    return NULL;
}
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL line %d: %s (errno %d)\n", __LINE__, #x, errno); return 1; } } while (0)
int main(void) {
    struct sigaction saved, action = {0}, observed;
    CHECK(sigaction(SIGUSR1, NULL, &saved) == 0);
    action.sa_handler = basic;
    sigemptyset(&action.sa_mask);
    CHECK(sigaction(SIGUSR1, &action, NULL) == 0);
    CHECK(raise(SIGUSR1) == 0 && basic_calls == 1 && !bad);
    CHECK(pthread_kill(pthread_self(), SIGUSR1) == 0 && basic_calls == 2 && !bad);
    action.sa_sigaction = info; action.sa_flags = SA_SIGINFO;
    CHECK(sigaction(SIGUSR1, &action, NULL) == 0);
    CHECK(raise(SIGUSR1) == 0 && info_calls == 1 && !bad);
    CHECK(sigaction(SIGUSR1, NULL, &observed) == 0 && observed.sa_sigaction == info && (observed.sa_flags & SA_SIGINFO));
    CHECK(signal(SIGUSR1, SIG_IGN) != SIG_ERR);
    CHECK(raise(SIGUSR1) == 0 && info_calls == 1 && basic_calls == 2);
    CHECK(signal(SIGUSR1, basic) == SIG_IGN);
    CHECK(raise(SIGUSR1) == 0 && basic_calls == 3 && !bad);
    CHECK(signal(SIGUSR1, SIG_IGN) == basic);
    CHECK(raise(SIGUSR1) == 0 && basic_calls == 3);
    errno = 0; CHECK(signal(0, basic) == SIG_ERR && errno == EINVAL);
    CHECK(sigaction(SIGUSR1, &action, NULL) == 0);
    puts("SELF SIGNAL OK: sigaction, raise, SA_SIGINFO, signal dispositions and pthread_kill(self)");
    fflush(stdout);
    /* The native backend deliberately rejects cross-thread delivery. Test
     * that contract without delivering a fatal signal or touching other processes. */
    pthread_t thread;
    CHECK(pthread_create(&thread, NULL, worker, NULL) == 0);
    while (!__atomic_load_n(&ready, __ATOMIC_ACQUIRE)) usleep(1000);
    int exists = pthread_kill(thread, 0);
    int result = pthread_kill(thread, SIGUSR1);
    __atomic_store_n(&stop, 1, __ATOMIC_RELEASE);
    CHECK(pthread_join(thread, NULL) == 0);
    CHECK(exists == 0 && result == ENOTSUP && info_calls == 1 && !bad);
    CHECK(sigaction(SIGUSR1, &saved, NULL) == 0);
    puts("CROSS THREAD SIGNAL LIMIT: ENOTSUP (not implemented)");
    return 0;
}
