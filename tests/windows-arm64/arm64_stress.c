/* Native ARM64 bridge stress test. Cross-build as a Mach-O using the SDK and libSystem. */
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <dlfcn.h>
#include <unistd.h>

enum { workers = 16, generations = 4 };
static pthread_key_t key;
static __thread uint64_t seed = 0x0123456789abcdefULL;
static __thread volatile uint64_t zero;
static int alive, destructed;
static int tokens[workers+1];

static pthread_t direct_self(void) {
    pthread_t value;
    __asm__ volatile ("mrs %0, tpidrro_el0" : "=r"(value));
    return value;
}
static void cleanup(void *v) {
    if (v && seed == (uint64_t)v && zero == (uint64_t)v + 256)
        __atomic_fetch_add(&destructed, 1, __ATOMIC_RELAXED);
}

static void *test_worker(void *v) {
    const pthread_t me = pthread_self();
    if (!me || me != direct_self() || zero || seed != 0x0123456789abcdefULL ||
        pthread_getspecific(key) || pthread_setspecific(key,v)) return NULL;
    seed = (uint64_t)v;
    zero = (uint64_t)v;
    __atomic_fetch_add(&alive,1,__ATOMIC_RELEASE);
    while (__atomic_load_n(&alive,__ATOMIC_ACQUIRE) != workers) usleep(100);
    for (int k=0; k<256; ++k) {
        if (direct_self() != me || seed != (uint64_t)v || pthread_getspecific(key) != v)
            return NULL;
        if (k % 32 == 0) usleep(100);
        ++zero;
    }
    if ((uintptr_t)v & 4u) pthread_exit(v);
    return v;
}
int main(void) {
    if (direct_self() != pthread_self() || !direct_self()) return 1;
    if (pthread_key_create(&key,cleanup) || pthread_setspecific(key,tokens+workers)) return 2;
    for (int g = 0; g < generations; ++g) {
        pthread_t threads[workers];
        alive = 0;
        for (int j=0; j<workers; ++j)
            if (pthread_create(&threads[j],NULL,test_worker,tokens+j)) return 3;
        for (int j=0; j<workers; ++j) {
            void *r = NULL;
            if (pthread_join(threads[j],&r) || r != tokens+j) return 4;
            if (seed != 0x0123456789abcdefULL || zero || pthread_getspecific(key) != tokens+workers) return 5;
        }
    }
    if (destructed != generations * workers) return 6;
    puts("TLS OK 64 threads, MRS, TLV, pthread_exit, return pointers and key destructors");
    typedef double (*convert_t)(unsigned __int128);
    convert_t c = (convert_t)dlsym(RTLD_DEFAULT, "__floatuntidf");
    if (!c || c(123) != 123.0 || c((unsigned __int128)1<<100) != 0x1p100 ||
        c(~(unsigned __int128)0) != 0x1p128) return 7;
    puts("ABI OK unsigned 128-bit input and double return");
    return 0;
}
