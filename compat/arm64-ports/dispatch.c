/* Local Mach receive notifications and child-process exit sources.
 * Keep Scion's libSystem source objects, target queues, contexts, handlers,
 * suspension and activation. The host saves the two original entry points
 * before installing these wrappers. Compare type object addresses, not
 * kind numbers: the stock library shares SRC_INERT across several types. */
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include "bridge.h"

extern dispatch_source_t scion_dispatch_original_create(dispatch_source_type_t, uintptr_t,
                                                        unsigned long, dispatch_queue_t)
    __attribute__((weak_import));
extern void scion_dispatch_original_cancel(dispatch_source_t) __attribute__((weak_import));
extern uint64_t scion_child_watch_open(uint32_t) __attribute__((weak_import));
extern int scion_child_watch_check(uint64_t) __attribute__((weak_import));
extern void scion_child_watch_close(uint64_t) __attribute__((weak_import));

typedef struct Subscription {
    struct Subscription *next;
    dispatch_source_t source;
    unsigned port;
    uint64_t child;
} Subscription;
static Subscription *subscriptions;
static pthread_mutex_t sourceLock = PTHREAD_MUTEX_INITIALIZER;

static int has_port(unsigned name) {
    for (Subscription *s = subscriptions; s; s = s->next)
        if (s->port == name) return 1;
    return 0;
}
static void dispose(Subscription *s) {
    dispatch_release(s->source);
    free(s);
}
static void on_port(unsigned name, int dead) {
    /* Port callbacks arrive with the port lock released. Merging data
     * queues work in libSystem and never calls the client synchronously. */
    pthread_mutex_lock(&sourceLock);
    Subscription **slot = &subscriptions;
    while (*slot) {
        Subscription *s = *slot;
        if (s->port != name) { slot = &s->next; continue; }
        if (dead) {
            *slot = s->next;
            scion_dispatch_original_cancel(s->source);
            dispose(s);
        } else {
            dispatch_source_merge_data(s->source, 1);
            slot = &s->next;
        }
    }
    pthread_mutex_unlock(&sourceLock);
}

static void check_exit(void *info);
static void schedule_check(Subscription *s) {
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC),
                     dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), s, check_exit);
}
static void check_exit(void *info) {
    Subscription *s = info;
    pthread_mutex_lock(&sourceLock);
    if (!s->child) {
        /* Cancellation removed the registration. This timer still owned
         * the context and the retained source until it reached the queue. */
        pthread_mutex_unlock(&sourceLock);
        dispose(s);
        return;
    }
    int status = scion_child_watch_check(s->child);
    if (!status) {
        schedule_check(s);
        pthread_mutex_unlock(&sourceLock);
        return;
    }
    Subscription **link = &subscriptions;
    while (*link && *link != s) link = &(*link)->next;
    if (*link) *link = s->next;
    pthread_mutex_unlock(&sourceLock);
    scion_child_watch_close(s->child);
    if (status == 1) dispatch_source_merge_data(s->source, DISPATCH_PROC_EXIT);
    else scion_dispatch_original_cancel(s->source);
    dispose(s);
}

dispatch_source_t scion_dispatch_source_create(dispatch_source_type_t type, uintptr_t handle,
                                                unsigned long mask, dispatch_queue_t queue) {
    if (!type || !scion_dispatch_original_create || !scion_dispatch_original_cancel) return NULL;
    int mach = type == DISPATCH_SOURCE_TYPE_MACH_RECV;
    if (!mach && type != DISPATCH_SOURCE_TYPE_PROC)
        return scion_dispatch_original_create(type, handle, mask, queue);
    if (!handle || handle > UINT32_MAX) return NULL;
    if (mach && mask) return NULL;
    if (!mach && (handle > INT32_MAX || mask != DISPATCH_PROC_EXIT ||
                  !scion_child_watch_open || !scion_child_watch_check || !scion_child_watch_close))
        return NULL;

    Subscription *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    int queued = 0;
    if (!mach) {
        /* The opaque token pins one tracked child even if waitpid reaps
         * it or Windows reuses its PID. Observing exit never reaps it. */
        s->child = scion_child_watch_open((uint32_t)handle);
        if (!s->child) { free(s); return NULL; }
    }
    pthread_mutex_lock(&sourceLock);
    if (mach) {
        s->port = (unsigned)handle;
        queued = scion_dispatch_port_watch(s->port, on_port);
        if (queued < 0) { pthread_mutex_unlock(&sourceLock); free(s); return NULL; }
    }
    s->source = scion_dispatch_original_create(type, handle, mask, queue);
    if (!s->source) {
        if (mach && !has_port(s->port)) scion_dispatch_port_watch(s->port, NULL);
        pthread_mutex_unlock(&sourceLock);
        if (s->child) scion_child_watch_close(s->child);
        free(s);
        return NULL;
    }
    dispatch_source_t result = s->source;
    dispatch_retain(result);
    s->next = subscriptions;
    subscriptions = s;
    if (!mach) schedule_check(s);
    else if (queued) dispatch_source_merge_data(result, 1);
    pthread_mutex_unlock(&sourceLock);
    return result;
}

void scion_dispatch_source_cancel(dispatch_source_t source) {
    if (!source || !scion_dispatch_original_cancel) return;
    pthread_mutex_lock(&sourceLock);
    Subscription **slot = &subscriptions;
    while (*slot && (*slot)->source != source) slot = &(*slot)->next;
    Subscription *s = *slot;
    if (s) {
        *slot = s->next;
        if (s->port) {
            if (!has_port(s->port)) scion_dispatch_port_watch(s->port, NULL);
            dispose(s);
        } else {
            scion_child_watch_close(s->child);
            s->child = 0; /* the already queued check owns the context */
        }
    }
    pthread_mutex_unlock(&sourceLock);
    scion_dispatch_original_cancel(source);
}
