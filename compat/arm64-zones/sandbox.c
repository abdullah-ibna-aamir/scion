/* Darwin guest sandbox ABI. Parameter lists are local data structures.
 * Scion cannot enforce a Seatbelt policy. Fail every operation which
 * needs enforcement, in particular profile compilation and installation.
 * Do not confuse a test's private HOME directory with process isolation. */
#include <stddef.h>
#include <stdint.h>
extern void *calloc(size_t, size_t), *realloc(void *, size_t);
extern void free(void *);
extern char *strdup(const char *);
extern int strcmp(const char *, const char *), getpid(void), *__error(void);
extern long write(int, const void *, unsigned long);
enum { NO_MEMORY = 12, INVALID = 22, NOT_SUPPORTED = 45, MAX_ENTRIES = 4096 };
typedef struct { char **params; size_t size, available; } Params;
static int fail(int value) {
    *__error() = value;
    return -1;
}
Params *sandbox_create_params(void) {
    return calloc(1, sizeof(Params));
}
int sandbox_set_param(Params *p, const char *key, const char *value) {
    if (!p || !key || !*key || !value) return fail(INVALID);
    for (size_t i = 0; i < p->size; i += 2)
        if (!strcmp(p->params[i], key)) return fail(INVALID);
    if (p->size >= MAX_ENTRIES * 2) return fail(NO_MEMORY);
    if (p->available < 2) {
        size_t slots = p->size ? p->size * 2 : 16;
        char **next = realloc(p->params, (slots + 1) * sizeof(*next));
        if (!next) return fail(NO_MEMORY);
        p->params = next;
        p->available = slots - p->size;
    }
    char *k = strdup(key), *v = strdup(value);
    if (!k || !v) {
        free(k);
        free(v);
        return fail(NO_MEMORY);
    }
    p->params[p->size++] = k;
    p->params[p->size++] = v;
    p->available -= 2;
    p->params[p->size] = NULL;
    return 0;
}
void sandbox_free_params(Params *p) {
    if (!p) return;
    for (size_t i = 0; i < p->size; ++i) free(p->params[i]);
    free(p->params);
    free(p);
}
static int unavailable(char **error) {
    static const char msg[] = "Scion: Darwin sandbox policy unavailable on this host\n";
    if (error) *error = strdup(msg);
    write(2, msg, sizeof msg - 1);
    return fail(NOT_SUPPORTED);
}
void *sandbox_compile_string(const char *profile, Params *params, char **error) {
    (void)profile; (void)params;
    unavailable(error);
    return NULL;
}
void sandbox_free_error(char *msg) { free(msg); }
void sandbox_free_profile(void *profile) {
    /* No compiled profiles can originate in this implementation. */
    if (profile) fail(INVALID);
}
int sandbox_apply(const void *profile) {
    (void)profile;
    return unavailable(NULL);
}
int sandbox_init_with_parameters(const char *profile, uint64_t flags,
                                 const char *const *params, char **error) {
    (void)profile; (void)flags; (void)params;
    return unavailable(error);
}
int sandbox_init(const char *profile, uint64_t flags, char **error) {
    return sandbox_init_with_parameters(profile, flags, NULL, error);
}
int sandbox_check(int pid, const char *operation, int type, ...) {
    if (pid == getpid() && !operation && !type) return 0; /* unsandboxed */
    return fail(NOT_SUPPORTED);
}
