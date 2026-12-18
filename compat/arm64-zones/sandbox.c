/* Darwin guest sandbox ABI. The Windows backend must independently
 * authorize transport or confirm enforcement. Fail closed otherwise. */
#include <stddef.h>
#include <stdint.h>
extern void *calloc(size_t, size_t), *realloc(void *, size_t);
extern void free(void *);
extern char *strdup(const char *);
extern char *getenv(const char *);
extern int strcmp(const char *, const char *), getpid(void), *__error(void);
extern long write(int, const void *, unsigned long);
extern int snprintf(char *, size_t, const char *, ...);
extern uint32_t mach_task_self_;
extern int mach_vm_read_overwrite(uint32_t, uint64_t, uint64_t, uint64_t, uint64_t *);
extern unsigned char *CC_SHA256(const void *, uint32_t, unsigned char *);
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

/* The developer probe opts in through SCION_CHILD_DIAGNOSTICS=1. Do not
 * dereference unchecked application pointers even for diagnostics. Keep
 * all user-provided strings, keys, values and paths out of the output. */
enum { MAX_SOURCE = 65536, MAX_PARAMS = 256 };
static int copy_for_probe(void *dest, uintptr_t src, size_t size) {
    uint64_t got = 0;
    return src && src <= UINTPTR_MAX - size &&
           !mach_vm_read_overwrite(mach_task_self_,src,size,(uintptr_t)dest,&got) && got == size;
}
#include "policy.inc"
static int param_count(const Params *params, const char *const *pairs) {
    if (params) {
        Params copy;
        if (!copy_for_probe(&copy,(uintptr_t)params,sizeof(copy)) ||
            copy.size % 2 || copy.size > MAX_ENTRIES*2) return -1;
        return (int)(copy.size / 2);
    }
    if (!pairs) return 0;
    uintptr_t base = (uintptr_t)pairs;
    if (base > UINTPTR_MAX - (2*MAX_PARAMS+1)*sizeof(*pairs)) return -1;
    for (int i=0; i<=MAX_PARAMS; ++i) {
        uintptr_t key;
        if (!copy_for_probe(&key,base+2*i*sizeof(*pairs),sizeof(key))) return -1;
        if (!key) return i;
    }
    return -1;
}
static int source_digest(const char *source, char text[65]) {
    static const char hex[] = "0123456789abcdef";
    uintptr_t address = (uintptr_t)source;
    if (!source || address > UINTPTR_MAX-MAX_SOURCE) return -1;
    unsigned char *copy = calloc(1,MAX_SOURCE);
    if (!copy) return -1;
    int length = -1;
    for (unsigned i=0; i<MAX_SOURCE;) {
        /* A short string may end at the last readable byte of a page. */
        unsigned chunk = 256 - ((address+i) & 255);
        if (chunk > MAX_SOURCE-i) chunk = MAX_SOURCE-i;
        if (!copy_for_probe(copy+i,address+i,chunk)) break;
        unsigned end = i+chunk;
        while (i<end && copy[i]) ++i;
        if (i == end) continue;
        unsigned char digest[32];
        if (!CC_SHA256(copy,i,digest)) break;
        for (unsigned j=0; j<32; ++j) {
            text[2*j] = hex[digest[j] >> 4];
            text[2*j+1] = hex[digest[j] & 15];
        }
        text[64] = 0;
        length = (int)i;
        break;
    }
    free(copy);
    return length;
}
static void diagnose(const char *api, const char *type, const char *source,
                     const Params *params, const char *const *pairs) {
    const char *mode = getenv("SCION_CHILD_DIAGNOSTICS");
    if (!mode || strcmp(mode,"1")) return;
    char digest[65] = "unavailable", line[256];
    int bytes = source_digest(source,digest);
    int count = param_count(params,pairs);
    int n = snprintf(line,sizeof(line),
        "[scion:sandbox] pid=%d api=%s type=%s params=%d bytes=%d sha256=%s errno=%d\n",
        getpid(),api,type,count,bytes,digest,NOT_SUPPORTED);
    if (n>0 && (size_t)n<sizeof(line)) write(2,line,(unsigned long)n);
}
static int unavailable(char **error) {
    static const char msg[] = "Scion: Darwin sandbox policy unavailable on this host\n";
    if (error) *error = strdup(msg);
    write(2, msg, sizeof msg - 1);
    return fail(NOT_SUPPORTED);
}
void *sandbox_compile_string(const char *profile, Params *params, char **error) {
    ScionPolicyRecord record;
    if (params && collect_policy(profile,params,NULL,&record)) {
        Profile *result=prepare_record(&record);
        if (result) {
            if (error) *error=NULL;
            return result;
        }
    }
    diagnose("sandbox_compile_string","source",profile,params,NULL);
    unavailable(error);
    return NULL;
}
void sandbox_free_error(char *msg) { free(msg); }
void sandbox_free_profile(void *profile) {
    release_profile(profile);
}
int sandbox_apply(const void *profile) {
    Profile copy;
    ScionPolicyRecord record;
    if (copy_for_probe(&copy,(uintptr_t)profile,sizeof(copy)) && !copy.builtin &&
        copy.size==sizeof(record) && copy_for_probe(&record,(uintptr_t)copy.data,sizeof(record)) &&
        record.role==SCION_POLICY_RENDERER && enforce_record(&record)) return 0;
    diagnose("sandbox_apply","compiled",NULL,NULL,NULL);
    return unavailable(NULL);
}
int sandbox_init_with_parameters(const char *profile, uint64_t flags,
                                 const char *const *params, char **error) {
    ScionPolicyRecord record;
    if (!flags && params && collect_policy(profile,NULL,params,&record) &&
        (record.role==SCION_POLICY_GPU || record.role==SCION_POLICY_NETWORK) &&
        enforce_record(&record)) {
        if (error) *error=NULL;
        return 0;
    }
    diagnose("sandbox_init_with_parameters",flags ? "opaque" : "source",
             flags ? NULL : profile,NULL,params);
    return unavailable(error);
}
int sandbox_init(const char *profile, uint64_t flags, char **error) {
    diagnose("sandbox_init",flags ? "opaque" : "source",flags ? NULL : profile,NULL,NULL);
    return unavailable(error);
}
int sandbox_check(int pid, const char *operation, int type, ...) {
    if (pid == getpid() && !operation && !type)
        return __atomic_load_n(&applied,__ATOMIC_ACQUIRE)==1;
    return fail(NOT_SUPPORTED);
}
