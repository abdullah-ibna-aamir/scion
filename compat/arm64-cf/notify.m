/* Darwin notify(3) within one guest process. No system events are synthesized.
 * The guest dispatch runtime owns queued work and copies its wrapper block. */
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

typedef void (^Handler)(int);
extern void *_Block_copy(const void *);
extern void _Block_release(const void *);
extern void dispatch_async(void *, void (^)(void));
extern void dispatch_retain(void *);
extern void dispatch_release(void *);
extern void os_unfair_lock_lock(uint32_t *);
extern void os_unfair_lock_unlock(uint32_t *);
extern void *calloc(size_t, size_t);
extern void free(void *);
extern char *strdup(const char *);
extern int strcmp(const char *, const char *);

enum { OK=0, INVALID_NAME=1, INVALID_TOKEN=2, INVALID_REQUEST=6,
       SERVER_NOT_FOUND=9, NULL_INPUT=10, FAILED=1000000 };

typedef struct Registration {
    struct Registration *next;
    char *name;
    int token;
    uint32_t suspended;
    uint64_t state;
    bool changed, pending, scheduled;
    void *queue;
    Handler handler;
} Registration;

static uint32_t lock;
static Registration *registrations;
static uint32_t next_token = 1;

/* Call with the registry lock held. Tokens are never reused, including
 * after cancellation while the queue still owns a delivery block. */
static Registration *lookup(int token) {
    for (Registration *r = registrations; r; r = r->next)
        if (r->token == token) return r;
    return NULL;
}

static void schedule(Registration *r) {
    if (!r->handler || !r->pending || r->scheduled || r->suspended) return;
    r->scheduled = true;
    int token = r->token;
    dispatch_async(r->queue, ^{
        /* Capture only the token. Cancellation can release the registration
         * before this block runs. Retain the actual handler across a callback
         * that might post recursively or cancel its own registration. */
        Handler handler = NULL;
        os_unfair_lock_lock(&lock);
        Registration *live = lookup(token);
        if (live) {
            if (live->suspended) live->scheduled = false;
            else {
                live->pending = false;
                handler = (Handler)_Block_copy(live->handler);
            }
        }
        os_unfair_lock_unlock(&lock);
        if (!handler) return;
        handler(token);
        _Block_release(handler);
        os_unfair_lock_lock(&lock);
        live = lookup(token);
        if (live) {
            live->scheduled = false;
            schedule(live);
        }
        os_unfair_lock_unlock(&lock);
    });
}

static void dispose(Registration *r) {
    if (r->handler) _Block_release(r->handler);
    if (r->queue) dispatch_release(r->queue);
    free(r->name);
    free(r);
}

static uint32_t register_name(const char *name, int *out, void *queue, Handler handler) {
    if (!out) return NULL_INPUT;
    *out = -1;
    if (!name || !*name) return INVALID_NAME;
    Registration *r = calloc(1, sizeof(*r));
    if (!r) return FAILED;
    r->name = strdup(name);
    if (handler) {
        r->handler = (Handler)_Block_copy(handler);
        r->queue = queue;
        dispatch_retain(queue);
    }
    if (!r->name || (handler && !r->handler)) { dispose(r); return FAILED; }
    r->changed = true; // The first check always reports a change.
    os_unfair_lock_lock(&lock);
    if (next_token > INT32_MAX) {
        os_unfair_lock_unlock(&lock);
        dispose(r);
        return FAILED;
    }
    for (Registration *p = registrations; p; p = p->next)
        if (!strcmp(p->name, name)) { r->state = p->state; break; }
    r->token = (int)next_token++;
    r->next = registrations;
    registrations = r;
    *out = r->token;
    os_unfair_lock_unlock(&lock);
    return OK;
}

uint32_t notify_register_dispatch(const char *name, int *out, void *queue, Handler handler) {
    if (!queue || !handler) { if (out) *out = -1; return NULL_INPUT; }
    return register_name(name, out, queue, handler);
}
uint32_t notify_register_check(const char *name, int *out) {
    return register_name(name, out, NULL, NULL);
}
uint32_t notify_post(const char *name) {
    if (!name || !*name) return INVALID_NAME;
    os_unfair_lock_lock(&lock);
    for (Registration *r = registrations; r; r = r->next) {
        if (strcmp(r->name, name)) continue;
        r->changed = true;
        if (r->handler) { r->pending = true; schedule(r); }
    }
    os_unfair_lock_unlock(&lock);
    return OK;
}
uint32_t notify_cancel(int token) {
    os_unfair_lock_lock(&lock);
    Registration **slot = &registrations;
    while (*slot && (*slot)->token != token) slot = &(*slot)->next;
    Registration *r = *slot;
    if (r) *slot = r->next;
    os_unfair_lock_unlock(&lock);
    if (!r) return INVALID_TOKEN;
    dispose(r);
    return OK;
}
bool notify_is_valid_token(int token) {
    os_unfair_lock_lock(&lock);
    bool valid = lookup(token) != NULL;
    os_unfair_lock_unlock(&lock);
    return valid;
}
uint32_t notify_check(int token, int *changed) {
    if (!changed) return NULL_INPUT;
    os_unfair_lock_lock(&lock);
    Registration *r = lookup(token);
    if (r) { *changed = r->changed; r->changed = false; }
    uint32_t status = r ? OK : INVALID_TOKEN;
    os_unfair_lock_unlock(&lock);
    return status;
}
uint32_t notify_set_state(int token, uint64_t value) {
    os_unfair_lock_lock(&lock);
    Registration *r = lookup(token);
    if (r) {
        for (Registration *p = registrations; p; p = p->next)
            if (!strcmp(p->name, r->name)) p->state = value;
    }
    uint32_t status = r ? OK : INVALID_TOKEN;
    os_unfair_lock_unlock(&lock);
    return status;
}
uint32_t notify_get_state(int token, uint64_t *value) {
    if (!value) return NULL_INPUT;
    os_unfair_lock_lock(&lock);
    Registration *r = lookup(token);
    if (r) *value = r->state;
    uint32_t status = r ? OK : INVALID_TOKEN;
    os_unfair_lock_unlock(&lock);
    return status;
}
uint32_t notify_suspend(int token) {
    os_unfair_lock_lock(&lock);
    Registration *r = lookup(token);
    uint32_t status = !r ? INVALID_TOKEN : r->suspended == UINT32_MAX ? INVALID_REQUEST : OK;
    if (status == OK) ++r->suspended;
    os_unfair_lock_unlock(&lock);
    return status;
}
uint32_t notify_resume(int token) {
    os_unfair_lock_lock(&lock);
    Registration *r = lookup(token);
    uint32_t status = !r ? INVALID_TOKEN : !r->suspended ? INVALID_REQUEST : OK;
    if (status == OK) { --r->suspended; schedule(r); }
    os_unfair_lock_unlock(&lock);
    return status;
}

/* No notifyd. Preserve caller-owned descriptors or ports when NOTIFY_REUSE
 * was requested and never claim a registration for unsupported delivery. */
static uint32_t unavailable(const char *name, int *out) {
    if (!out) return NULL_INPUT;
    *out = -1;
    return name && *name ? SERVER_NOT_FOUND : INVALID_NAME;
}
uint32_t notify_register_file_descriptor(const char *name, int *fd, int flags, int *out) {
    if (fd && !(flags & 1)) *fd = -1;
    return unavailable(name, out);
}
uint32_t notify_register_mach_port(const char *name, uint32_t *port, int flags, int *out) {
    if (port && !(flags & 1)) *port = 0;
    return unavailable(name, out);
}
uint32_t notify_register_signal(const char *name, int signal, int *out) {
    (void)signal;
    return unavailable(name, out);
}
