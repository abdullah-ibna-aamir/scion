/* A process-local name and rights table for the ARM64 guest. Direct
 * children may receive explicit host grants to a published service.
 * Guest names and Windows handles never serve as transport credentials.
 */
#include <errno.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/mig.h>
#include <mach/mach_vm.h>
#include <mach/notify.h>
#include <mach/semaphore.h>
#include <mach/sync_policy.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <unistd.h>
#include "bridge.h"

enum { COUNT = SCION_PORT_SLOTS, MAX_REFS = 65535, MAX_MESSAGE = 1024*1024, MAX_BUFFER = 16*1024*1024 };
typedef struct Message {
    struct Message *next;
    uint64_t reply, channelReply;
    struct Message *localOnce;
    mach_port_name_t localReply;
    mach_msg_size_t size, extra;
    uint32_t senderPid;
    _Alignas(8) uint8_t data[];
} Message;
typedef struct Waiter {
    struct Waiter *next;
    int claimed;
} Waiter;
typedef struct {
    mach_port_name_t name;
    mach_port_name_t set;
    uint32_t refs, makes, qlimit, flags;
    uint64_t context;
    enum { RECEIVE, SET, DEAD, SEMAPHORE, SEND_ONCE, REMOTE, REMOTE_ONCE, PID_ONLY } kind;
    Message *head, *tail;
    uint32_t queued, sequence;
    Waiter *first, *last;
    uint32_t tokens;
    ScionPortEvent wake, dispatchWake;
    unsigned registrations;
    Message *death, *noSenders, *once;
    unsigned reservations, inFlight;
    unsigned published, holdsGrant;
    uint64_t remote, awaiting;
    uint64_t channel;
    uint64_t relayRoute;
    unsigned channelPending, channelSender;
    uint32_t foreignPid;
    Message *pending;
} Port;

static Port ports[COUNT];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static size_t buffered;
static void kq_notify(mach_port_name_t name, mach_port_name_t set);
static void unpublish_locked(mach_port_name_t name);
static uint32_t next = 0x50000000u;  /* distinct from Scion thread names */
static void detach_ipc_locked(Port *p);
static void abandon_remote_reply(uint64_t token);
static int remote_lookup_locked(const char *service, mach_port_t *out);
static void export_ipc_locked(const char *service, Port *p);
static void unexport_ipc_locked(Port *p);
extern void scion_ipc_close(uint64_t) __attribute__((weak_import));
extern int64_t scion_ipc_channel(uint64_t,unsigned,uint32_t) __attribute__((weak_import));
static int transfer_channel_locked(mach_msg_port_descriptor_t *,unsigned);
enum { RELAY_MARKER=0x5352 };
static void detach_channel_locked(Port *);
static void discard_channel_reply_locked(Message *);

/* The host owns memory entries and their lifetime. Explicitly reject
 * foreign names on older hosts without the corresponding entry points. */
extern int scion_memory_deallocate(unsigned, unsigned) __attribute__((weak_import));
extern int scion_memory_mod_refs(unsigned, unsigned, unsigned, int) __attribute__((weak_import));
static int memory_entry(mach_port_name_t name) { return (name >> 28) == 6; }
static int file_entry(mach_port_name_t name) { return (name >> 28) == 7; }
extern int scion_fileport(int,unsigned,int) __attribute__((weak_import));
int fileport_makeport(int fd,mach_port_t *out) {
    if (!out) return EINVAL;
    int rc=scion_fileport ? scion_fileport(0,0,fd) : -ENOTSUP;
    *out=rc>0 ? (mach_port_t)rc : MACH_PORT_NULL;
    return rc<0 ? -rc : 0;
}
int fileport_makefd(mach_port_t name) {
    int rc=file_entry(name)&&scion_fileport ? scion_fileport(1,name,0) : -EINVAL;
    if (rc<0) { errno=-rc; return -1; }
    return rc;
}

#define CHECK_TASK() do { if (task != mach_task_self()) return KERN_INVALID_TASK; } while (0)
static void unlock_notify(void);
#define RETURN(code) do { kern_return_t rc_ = (code); unlock_notify(); return rc_; } while (0)
#define LOOKUP() \
    CHECK_TASK(); \
    pthread_mutex_lock(&lock); \
    Port *p = lookup(name); \
    if (!p) RETURN(KERN_INVALID_NAME)
#define RECEIVE_ONLY() if (p->kind != RECEIVE) RETURN(KERN_INVALID_RIGHT)

static Port *lookup(mach_port_name_t name) {
    Port *p = &ports[name % COUNT];
    return name && p->name == name && !p->channelPending ? p : NULL;
}

int scion_port_watch(unsigned name, ScionPortEvent event) {
    pthread_mutex_lock(&lock);
    Port *p = lookup(name);
    if (!p || p->kind != RECEIVE) RETURN(-1);
    p->wake = event;
    RETURN((int)p->queued);
}

int scion_dispatch_port_watch(unsigned name, ScionPortEvent event) {
    pthread_mutex_lock(&lock);
    Port *p = lookup(name);
    if (!p || p->kind != RECEIVE) RETURN(-1);
    p->dispatchWake = event;
    RETURN((int)p->queued);
}

static kern_return_t create_locked(mach_port_name_t *name, Port value) {
    for (size_t i = 0; i < COUNT; ++i) {
        uint32_t n = next++;
        if (next == 0x60000000u) next = 0x50000000u;
        Port *p = &ports[n % COUNT];
        if (p->name) continue;
        value.name = n;
        *p = value;
        *name = n;
        return KERN_SUCCESS;
    }
    return KERN_RESOURCE_SHORTAGE;
}
static kern_return_t create(mach_port_name_t *name, Port value) {
    pthread_mutex_lock(&lock);
    RETURN(create_locked(name, value));
}

kern_return_t mach_port_construct(ipc_space_t task, mach_port_options_ptr_t opt,
                                  mach_port_context_t context, mach_port_name_t *name) {
    CHECK_TASK();
    if (!opt || !name) return KERN_INVALID_ARGUMENT;
    *name = MACH_PORT_NULL;
    const uint32_t supported = MPO_CONTEXT_AS_GUARD | MPO_QLIMIT | MPO_INSERT_SEND_RIGHT |
                                MPO_STRICT | MPO_IMMOVABLE_RECEIVE | MPO_TEMPOWNER |
                                MPO_IMPORTANCE_RECEIVER;
    if (opt->flags & ~supported) return KERN_NOT_SUPPORTED;
    if ((opt->flags & MPO_STRICT) && !(opt->flags & MPO_CONTEXT_AS_GUARD)) return KERN_INVALID_ARGUMENT;
    uint32_t qlimit = (opt->flags & MPO_QLIMIT) ? opt->mpl.mpl_qlimit : MACH_PORT_QLIMIT_DEFAULT;
    if (qlimit > MACH_PORT_QLIMIT_MAX) return KERN_INVALID_VALUE;
    unsigned send = !!(opt->flags & MPO_INSERT_SEND_RIGHT);
    return create(name, (Port){.kind=RECEIVE, .flags=opt->flags, .context=context,
                                .qlimit=qlimit, .refs=send, .makes=send});
}

kern_return_t mach_port_allocate(ipc_space_t task, mach_port_right_t right, mach_port_name_t *name) {
    CHECK_TASK();
    if (!name) return KERN_INVALID_ARGUMENT;
    *name = MACH_PORT_NULL;
    switch (right) {
    case MACH_PORT_RIGHT_RECEIVE: return create(name, (Port){.kind=RECEIVE, .qlimit=MACH_PORT_QLIMIT_DEFAULT});
    case MACH_PORT_RIGHT_PORT_SET: return create(name, (Port){.kind=SET});
    case MACH_PORT_RIGHT_DEAD_NAME: return create(name, (Port){.kind=DEAD, .refs=1});
    default: return KERN_INVALID_VALUE;
    }
}

/* MIG caches an ordinary receive right in thread-specific storage. A
 * timeout discards that right so a late reply cannot satisfy the next RPC.
 * Pthread exit must do the same, even if the user never returned the port. */
static pthread_key_t migKey;
static int migKeyReady;
static void release_mig_reply(void *value) {
    mach_port_name_t name = (mach_port_name_t)(uintptr_t)value;
    if (name) mach_port_mod_refs(mach_task_self(),name,MACH_PORT_RIGHT_RECEIVE,-1);
}
mach_port_name_t mach_reply_port(void) {
    mach_port_name_t name = MACH_PORT_NULL;
    mach_port_allocate(mach_task_self(),MACH_PORT_RIGHT_RECEIVE,&name);
    return name;
}
mach_port_t mig_get_reply_port(void) {
    pthread_mutex_lock(&lock);
    if (!migKeyReady) {
        if (pthread_key_create(&migKey,release_mig_reply)) RETURN(MACH_PORT_NULL);
        migKeyReady = 1;
    }
    mach_port_name_t name = (mach_port_name_t)(uintptr_t)pthread_getspecific(migKey);
    Port *p = lookup(name);
    if (!p || p->kind != RECEIVE) {
        if (create_locked(&name,(Port){.kind=RECEIVE,.qlimit=MACH_PORT_QLIMIT_DEFAULT}))
            RETURN(MACH_PORT_NULL);
        if (pthread_setspecific(migKey,(void *)(uintptr_t)name)) {
            *lookup(name) = (Port){0};
            RETURN(MACH_PORT_NULL);
        }
    }
    RETURN(name);
}
void mig_put_reply_port(mach_port_t name) {
    (void)name; /* A successful RPC preserves the thread's cached right. */
}
void mig_dealloc_reply_port(mach_port_t name) {
    pthread_mutex_lock(&lock);
    void *cached = migKeyReady ? pthread_getspecific(migKey) : NULL;
    if (cached) pthread_setspecific(migKey,NULL);
    pthread_mutex_unlock(&lock);
    if (cached) {
        release_mig_reply(cached);
        if (name != (mach_port_name_t)(uintptr_t)cached) mach_port_deallocate(mach_task_self(),name);
    }
}

static uint32_t rights(const Port *p) {
    if (p->kind == SET) return MACH_PORT_TYPE_PORT_SET;
    if (p->kind == SEMAPHORE || p->kind == PID_ONLY) return MACH_PORT_TYPE_SEND;
    if (p->kind == SEND_ONCE || p->kind == REMOTE_ONCE) return MACH_PORT_TYPE_SEND_ONCE;
    if (p->kind == REMOTE) return MACH_PORT_TYPE_SEND | (p->death ? MACH_PORT_TYPE_DNREQUEST : 0);
    if (p->kind == DEAD) return MACH_PORT_TYPE_DEAD_NAME;
    return MACH_PORT_TYPE_RECEIVE | (p->refs ? MACH_PORT_TYPE_SEND : 0) |
           (p->death ? MACH_PORT_TYPE_DNREQUEST : 0);
}

kern_return_t mach_port_type(ipc_space_t task, mach_port_name_t name, mach_port_type_t *type) {
    if (!type) return KERN_INVALID_ARGUMENT;
    if (file_entry(name)) {
        CHECK_TASK();
        if (!scion_fileport || scion_fileport(3,name,0)<1) return KERN_INVALID_NAME;
        *type=MACH_PORT_TYPE_SEND;
        return KERN_SUCCESS;
    }
    LOOKUP();
    *type = rights(p);
    RETURN(KERN_SUCCESS);
}

kern_return_t mach_port_get_refs(ipc_space_t task, mach_port_name_t name, mach_port_right_t right,
                                mach_port_urefs_t *refs) {
    if (!refs || right > MACH_PORT_RIGHT_DEAD_NAME) return KERN_INVALID_ARGUMENT;
    if (file_entry(name)) {
        CHECK_TASK();
        int count=scion_fileport ? scion_fileport(3,name,0) : -1;
        if (count<1) return KERN_INVALID_NAME;
        *refs=right==MACH_PORT_RIGHT_SEND ? (unsigned)count : 0;
        return KERN_SUCCESS;
    }
    LOOKUP();
    *refs = !(rights(p) & MACH_PORT_TYPE(right)) ? 0 :
            (right == MACH_PORT_RIGHT_RECEIVE || right == MACH_PORT_RIGHT_PORT_SET) ? 1 : p->refs;
    RETURN(KERN_SUCCESS);
}

#include "memory-messages.inc"
static void discard_local_reply(Message *);
static void dequeue(Port *p) {
    Message *m = p->head;
    if (m->channelReply) discard_channel_reply_locked(m);
    if (m->reply) abandon_remote_reply(m->reply);
    if (m->localReply) discard_local_reply(m);
    mach_msg_header_t *copy = (void *)m->data;
    if (MACH_MSGH_BITS_IS_COMPLEX(copy->msgh_bits)) memory_message(copy,m->size,MEMORY_DISCARD);
    if (!(p->head = m->next)) p->tail = NULL;
    p->queued--;
    p->sequence++;
    buffered -= sizeof(*m) + m->size + m->extra;
    free(m);
}

#include "notifications.inc"
#include "local-replies.inc"

/* Removing the receiver turns outstanding send references into dead names. */
static void remove_receive(Port *p) {
    ScionPortEvent wake = p->wake, dispatchWake = p->dispatchWake;
    unsigned name = p->name;
    if (p->channel) detach_channel_locked(p);
    else if (p->remote || p->published || p->awaiting) detach_ipc_locked(p);
    orphan_locked(p);
    Message *death = p->death, *noSenders = p->noSenders;
    if (p->registrations) unpublish_locked(name);
    if (p->kind == RECEIVE || p->kind == SET) kq_notify(name,p->set);
    if (p->kind == SET) {
        for (size_t i = 0; i < COUNT; ++i)
            if (ports[i].set == p->name) ports[i].set = MACH_PORT_NULL;
    }
    while (p->head) dequeue(p);
    *p = p->refs ? (Port){.kind=DEAD, .name=p->name, .refs=p->refs} : (Port){0};
    /* A dead-name notification grants its recipient one extra user
     * reference. Destroying the entire name instead reports deletion. */
    if (p->refs && p->refs < MAX_REFS && destination_locked(death)) ++p->refs;
    Wake died = notify_locked(&death, p->refs ? MACH_NOTIFY_DEAD_NAME : MACH_NOTIFY_PORT_DELETED, name);
    Wake unused = notify_locked(&noSenders, MACH_NOTIFY_SEND_ONCE, 0);
    pthread_cond_broadcast(&changed);
    if (wake || dispatchWake || died.name || unused.name) {
        pthread_mutex_unlock(&lock);
        if (wake) wake(name, 1);
        if (dispatchWake) dispatchWake(name, 1);
        signal_observers(died);
        signal_observers(unused);
        pthread_mutex_lock(&lock);
    }
}

static kern_return_t drop_last_locked(Port *p) {
    if (p->remote || p->kind == PID_ONLY) { remove_receive(p); RETURN(KERN_SUCCESS); }
    Wake wake = {0};
    if (p->kind == SEND_ONCE) wake = abandon_once_locked(p);
    else if (p->kind == RECEIVE) wake = last_sender_locked(p);
    else *p = (Port){0};
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&lock);
    signal_observers(wake);
    return KERN_SUCCESS;
}

kern_return_t mach_port_mod_refs(ipc_space_t task, mach_port_name_t name, mach_port_right_t right,
                                 mach_port_delta_t delta) {
    CHECK_TASK();
    if (memory_entry(name)) return scion_memory_mod_refs ?
        scion_memory_mod_refs(task, name, right, delta) : KERN_INVALID_NAME;
    if (file_entry(name)) {
        if (right!=MACH_PORT_RIGHT_SEND) return KERN_INVALID_RIGHT;
        int rc=scion_fileport ? scion_fileport(2,name,delta) : -1;
        return !rc ? KERN_SUCCESS : rc==-34 ? KERN_UREFS_OVERFLOW : KERN_INVALID_NAME;
    }
    LOOKUP();
    if (right > MACH_PORT_RIGHT_DEAD_NAME || !(rights(p) & MACH_PORT_TYPE(right)))
        RETURN(KERN_INVALID_RIGHT);
    if (right == MACH_PORT_RIGHT_RECEIVE || right == MACH_PORT_RIGHT_PORT_SET) {
        if (!delta) RETURN(KERN_SUCCESS);
        if (delta != -1) RETURN(KERN_INVALID_VALUE);
        if (p->flags & MPO_CONTEXT_AS_GUARD) RETURN(KERN_PROTECTION_FAILURE);
        remove_receive(p);
    } else {
        if ((p->kind == SEND_ONCE || p->kind == REMOTE_ONCE) && delta != 0 && delta != -1)
            RETURN(KERN_INVALID_VALUE);
        int64_t n = (int64_t)p->refs + delta;
        if (n < 0) RETURN(KERN_INVALID_VALUE);
        if (n > MAX_REFS) RETURN(KERN_UREFS_OVERFLOW);
        p->refs = (uint32_t)n;
        if (!n) return drop_last_locked(p);
    }
    RETURN(KERN_SUCCESS);
}

kern_return_t mach_port_deallocate(ipc_space_t task, mach_port_name_t name) {
    CHECK_TASK();
    if (memory_entry(name)) return scion_memory_deallocate ?
        scion_memory_deallocate(task, name) : KERN_INVALID_NAME;
    if (file_entry(name)) return mach_port_mod_refs(task,name,MACH_PORT_RIGHT_SEND,-1);
    // Persistent tokens for self, host, the default processor set and clocks.
    if (!MACH_PORT_VALID(name) || name == task || name == mach_host_self() ||
        name == mach_thread_self() || name == 0x404 || name == 0x505 || name == 0x506) return KERN_SUCCESS;
    LOOKUP();
    if (!p->refs) RETURN(KERN_INVALID_RIGHT);
    if (!--p->refs) return drop_last_locked(p);
    RETURN(KERN_SUCCESS);
}

kern_return_t mach_port_destroy(ipc_space_t task, mach_port_name_t name) {
    LOOKUP();
    if (p->kind == SEND_ONCE) return drop_last_locked(p);
    if (p->flags & MPO_CONTEXT_AS_GUARD) RETURN(KERN_PROTECTION_FAILURE);
    p->refs = 0;
    remove_receive(p);
    RETURN(KERN_SUCCESS);
}

kern_return_t mach_port_destruct(ipc_space_t task, mach_port_name_t name, mach_port_delta_t delta,
                                 mach_port_context_t guard) {
    LOOKUP();
    RECEIVE_ONLY();
    if ((p->flags & MPO_CONTEXT_AS_GUARD) && p->context != guard) RETURN(KERN_PROTECTION_FAILURE);
    if (delta > 0 || (int64_t)p->refs + delta < 0) RETURN(KERN_INVALID_VALUE);
    p->refs = (uint32_t)((int64_t)p->refs + delta);
    remove_receive(p);
    RETURN(KERN_SUCCESS);
}

kern_return_t mach_port_guard(ipc_space_t task, mach_port_name_t name,
                              mach_port_context_t guard, boolean_t strict) {
    LOOKUP();
    RECEIVE_ONLY();
    if (p->flags & MPO_CONTEXT_AS_GUARD) RETURN(KERN_INVALID_ARGUMENT);
    p->flags |= MPO_CONTEXT_AS_GUARD | (strict ? MPO_STRICT : 0);
    p->context = guard;
    RETURN(KERN_SUCCESS);
}
kern_return_t mach_port_unguard(ipc_space_t task, mach_port_name_t name, mach_port_context_t guard) {
    LOOKUP();
    RECEIVE_ONLY();
    if (!(p->flags & MPO_CONTEXT_AS_GUARD) || p->context != guard) RETURN(KERN_PROTECTION_FAILURE);
    p->flags &= ~(MPO_CONTEXT_AS_GUARD | MPO_STRICT);
    p->context = 0;
    RETURN(KERN_SUCCESS);
}
kern_return_t mach_port_get_context(ipc_space_t task, mach_port_name_t name, mach_port_context_t *context) {
    if (!context) return KERN_INVALID_ARGUMENT;
    LOOKUP();
    RECEIVE_ONLY();
    *context = (p->flags & MPO_STRICT) ? 0 : p->context;
    RETURN(KERN_SUCCESS);
}
kern_return_t mach_port_set_context(ipc_space_t task, mach_port_name_t name, mach_port_context_t context) {
    LOOKUP();
    RECEIVE_ONLY();
    if (p->flags & MPO_CONTEXT_AS_GUARD) RETURN(KERN_PROTECTION_FAILURE);
    p->context = context;
    RETURN(KERN_SUCCESS);
}

/* A right transferred back into the same namespace shares its existing
 * name. Moving a send right within this space has no net effect. */
static kern_return_t transfer_send(Port *p, mach_msg_type_name_t disposition) {
    if (p->kind != RECEIVE && p->kind != REMOTE) return KERN_INVALID_RIGHT;
    if (p->kind == REMOTE && disposition == MACH_MSG_TYPE_MAKE_SEND) return KERN_INVALID_RIGHT;
    switch (disposition) {
    case MACH_MSG_TYPE_MAKE_SEND: break;
    case MACH_MSG_TYPE_COPY_SEND: if (!p->refs) return KERN_INVALID_RIGHT; break;
    case MACH_MSG_TYPE_MOVE_SEND: return p->refs ? KERN_SUCCESS : KERN_INVALID_RIGHT;
    default: return KERN_NOT_SUPPORTED;
    }
    if (p->refs == MAX_REFS) return KERN_UREFS_OVERFLOW;
    ++p->refs;
    if (disposition == MACH_MSG_TYPE_MAKE_SEND) ++p->makes;
    return KERN_SUCCESS;
}

kern_return_t mach_port_insert_right(ipc_space_t task, mach_port_name_t name, mach_port_t poly,
                                    mach_msg_type_name_t disposition) {
    LOOKUP();
    if (poly != name) RETURN(KERN_NOT_SUPPORTED);
    RETURN(transfer_send(p, disposition));
}
kern_return_t mach_port_extract_right(ipc_space_t task, mach_port_name_t name,
                                     mach_msg_type_name_t disposition, mach_port_t *poly,
                                     mach_msg_type_name_t *type) {
    if (!poly || !type) return KERN_INVALID_ARGUMENT;
    LOOKUP();
    if (disposition == MACH_MSG_TYPE_MAKE_SEND_ONCE) {
        RECEIVE_ONLY();
        int result = make_once_locked(p, poly);
        if (!result) *type = MACH_MSG_TYPE_PORT_SEND_ONCE;
        RETURN(result);
    }
    int r = transfer_send(p, disposition);
    if (!r) { *poly = p->name; *type = MACH_MSG_TYPE_PORT_SEND; }
    RETURN(r);
}
kern_return_t mach_port_set_mscount(ipc_space_t task, mach_port_name_t name, mach_port_mscount_t count) {
    LOOKUP();
    RECEIVE_ONLY();
    p->makes = count;
    RETURN(KERN_SUCCESS);
}

kern_return_t mach_port_get_attributes(ipc_space_read_t task, mach_port_name_t name,
                                      mach_port_flavor_t flavor, mach_port_info_t info,
                                      mach_msg_type_number_t *count) {
    if (!info || !count) return KERN_INVALID_ARGUMENT;
    LOOKUP();
    RECEIVE_ONLY();
    if (flavor == MACH_PORT_LIMITS_INFO) {
        if (*count < MACH_PORT_LIMITS_INFO_COUNT) RETURN(KERN_INVALID_ARGUMENT);
        info[0] = p->qlimit;
        *count = MACH_PORT_LIMITS_INFO_COUNT;
    } else if (flavor == MACH_PORT_RECEIVE_STATUS || flavor == MACH_PORT_INFO_EXT) {
        mach_msg_type_number_t required = flavor == MACH_PORT_RECEIVE_STATUS
                                        ? MACH_PORT_RECEIVE_STATUS_COUNT : MACH_PORT_INFO_EXT_COUNT;
        if (*count < required) RETURN(KERN_INVALID_ARGUMENT);
        mach_port_status_t status = {.mps_qlimit = p->qlimit, .mps_mscount = p->makes,
                                     .mps_msgcount = p->queued, .mps_seqno = p->sequence,
                                     .mps_pset = !!p->set, .mps_srights = !!(p->refs || p->inFlight),
                                     .mps_sorights = p->reservations, .mps_nsrequest = !!p->noSenders};
        if (p->flags & MPO_TEMPOWNER) status.mps_flags |= MACH_PORT_STATUS_FLAG_TEMPOWNER;
        if (p->flags & MPO_CONTEXT_AS_GUARD) status.mps_flags |= MACH_PORT_STATUS_FLAG_GUARDED;
        if (p->flags & MPO_STRICT) status.mps_flags |= MACH_PORT_STATUS_FLAG_STRICT_GUARD;
        if (p->flags & MPO_IMMOVABLE_RECEIVE) status.mps_flags |= MACH_PORT_STATUS_FLAG_GUARD_IMMOVABLE_RECEIVE;
        if (p->flags & MPO_IMPORTANCE_RECEIVER) status.mps_flags |= MACH_PORT_STATUS_FLAG_IMP_DONATION;
        /* No vouchers or kernel importance assertions can be acquired
         * through this transport. The actual boost count is always zero. */
        mach_port_info_ext_t ext = {.mpie_status=status};
        memcpy(info, &ext, required * sizeof(*info));
        *count = required;
    } else RETURN(KERN_NOT_SUPPORTED);
    RETURN(KERN_SUCCESS);
}
kern_return_t mach_port_set_attributes(ipc_space_t task, mach_port_name_t name,
                                      mach_port_flavor_t flavor, mach_port_info_t info,
                                      mach_msg_type_number_t count) {
    const int donation = flavor == MACH_PORT_IMPORTANCE_RECEIVER || flavor == MACH_PORT_DENAP_RECEIVER;
    CHECK_TASK();
    if (donation && !MACH_PORT_VALID(name)) return KERN_INVALID_RIGHT;
    LOOKUP();
    RECEIVE_ONLY();
    /* Darwin stores both opt-ins on the receive right. The setter takes
     * no data and does not itself issue a voucher or boost a thread. */
    if (donation) {
        p->flags |= MPO_IMPORTANCE_RECEIVER;
        RETURN(KERN_SUCCESS);
    }
    if (flavor != MACH_PORT_LIMITS_INFO) RETURN(KERN_NOT_SUPPORTED);
    if (!info || count < MACH_PORT_LIMITS_INFO_COUNT) RETURN(KERN_INVALID_ARGUMENT);
    if (info[0] < 0 || info[0] > MACH_PORT_QLIMIT_MAX) RETURN(KERN_INVALID_VALUE);
    p->qlimit = info[0];
    pthread_cond_broadcast(&changed);
    RETURN(KERN_SUCCESS);
}
kern_return_t mach_port_insert_member(ipc_space_t task, mach_port_name_t name, mach_port_name_t set) {
    LOOKUP();
    RECEIVE_ONLY();
    Port *target = lookup(set);
    if (!target || target->kind != SET) RETURN(KERN_INVALID_RIGHT);
    if (p->set) RETURN(p->set == set ? KERN_ALREADY_IN_SET : KERN_NOT_SUPPORTED);
    p->set = set;
    if (p->head) kq_notify(p->name,p->set);
    pthread_cond_broadcast(&changed);
    RETURN(KERN_SUCCESS);
}
kern_return_t mach_port_extract_member(ipc_space_t task, mach_port_name_t name, mach_port_name_t set) {
    LOOKUP();
    RECEIVE_ONLY();
    if (!set || p->set != set) RETURN(KERN_NOT_IN_SET);
    p->set = 0;
    pthread_cond_broadcast(&changed);
    RETURN(KERN_SUCCESS);
}

/* Darwin's libbsm field readers decode a token supplied by the caller.
 * They do not authenticate arbitrary input. A receiver must obtain its
 * token from a real audit trailer to identify the sender. */
uid_t audit_token_to_auid(audit_token_t token) { return token.val[0]; }
uid_t audit_token_to_euid(audit_token_t token) { return token.val[1]; }
gid_t audit_token_to_egid(audit_token_t token) { return token.val[2]; }
uid_t audit_token_to_ruid(audit_token_t token) { return token.val[3]; }
gid_t audit_token_to_rgid(audit_token_t token) { return token.val[4]; }
pid_t audit_token_to_pid(audit_token_t token) { return (pid_t)token.val[5]; }
int audit_token_to_asid(audit_token_t token) { return (int)token.val[6]; }
int audit_token_to_pidversion(audit_token_t token) { return (int)token.val[7]; }

/* These are Scion namespace values, never an Apple kernel identity.
 * Keep only a verified sender PID in the queue. Guest uid/gid are fixed
 * across Scion processes (libsystem.c), and there is no BSM audit session.
 * Field layout follows XNU's proc_calc_audit_token in bsd/kern/kern_prot.c. */
static unsigned trailer_size(uint32_t flags) {
    switch (flags >> 24) {
    case MACH_RCV_TRAILER_NULL: return sizeof(mach_msg_trailer_t);
    case MACH_RCV_TRAILER_SEQNO: return sizeof(mach_msg_seqno_trailer_t);
    case MACH_RCV_TRAILER_SENDER: return sizeof(mach_msg_security_trailer_t);
    case MACH_RCV_TRAILER_AUDIT: return sizeof(mach_msg_audit_trailer_t);
    case MACH_RCV_TRAILER_CTX: return sizeof(mach_msg_context_trailer_t);
    default: return 0;
    }
}
static int make_trailer(mach_msg_context_trailer_t *t, const Message *m, const Port *p,
                        unsigned bytes, mach_port_seqno_t seq) {
    *t = (mach_msg_context_trailer_t){.msgh_trailer_type=MACH_MSG_TRAILER_FORMAT_0,
                                     .msgh_trailer_size=bytes, .msgh_seqno=seq};
    if (bytes <= sizeof(mach_msg_seqno_trailer_t)) return 1;
    if (!m->senderPid || m->senderPid > INT32_MAX) return 0;
    uint32_t uid = getuid(), euid = geteuid(), gid = getgid();
    if (!uid || !euid || !gid || uid == UINT32_MAX || euid == UINT32_MAX || gid == UINT32_MAX) return 0;
    t->msgh_sender = (security_token_t){{euid,gid}};
    /* Unset audit UID, no audit session, no Darwin PID version. Neither
     * local notifications nor messages may impersonate the kernel. */
    t->msgh_audit = (audit_token_t){{UINT32_MAX,euid,gid,uid,gid,m->senderPid,0,0}};
    t->msgh_context = (p->flags & MPO_STRICT) ? 0 : p->context;
    return 1;
}
kern_return_t mach_port_peek(ipc_space_t task, mach_port_name_t name, mach_msg_trailer_type_t type,
                            mach_port_seqno_t *seq, mach_msg_size_t *size, mach_msg_id_t *id,
                            mach_msg_trailer_info_t trailer, mach_msg_type_number_t *count) {
    if (!seq || !size || !id || !trailer || !count) return KERN_INVALID_ARGUMENT;
    unsigned ts = trailer_size(type);
    if (!ts) return KERN_NOT_SUPPORTED;
    if (*count < ts) return KERN_INVALID_VALUE;
    *count = ts;
    LOOKUP();
    RECEIVE_ONLY();
    uint32_t index = *seq ? *seq - p->sequence : 0;
    if (index >= p->queued) RETURN(KERN_FAILURE);
    Message *m = p->head;
    for (uint32_t i=0; i<index; i++) m = m->next;
    mach_msg_context_trailer_t t;
    if (!make_trailer(&t,m,p,ts,p->sequence + index)) RETURN(KERN_NOT_SUPPORTED);
    *size = m->size;
    *seq = p->sequence + index;
    *id = ((mach_msg_header_t *)m->data)->msgh_id;
    memcpy(trailer, &t, ts);
    RETURN(KERN_SUCCESS);
}

/* Scion exposes monotonic nanosecond ticks and WaitOnAddress-backed
 * pthread conditions. Keep an absolute deadline across unrelated wakes.
 * Every wait releases the table lock, so callers must recheck the name. */
static uint64_t deadline_for(int timed, mach_msg_timeout_t ms) {
    return timed ? mach_absolute_time() + (uint64_t)ms*1000000 : UINT64_MAX;
}
static int wait_for_change(uint64_t deadline) {
    if (deadline == UINT64_MAX) return !pthread_cond_wait(&changed, &lock);
    uint64_t now = mach_absolute_time();
    if (now >= deadline) return 0;
    uint64_t ns = deadline - now;
    /* Windows reserves the largest DWORD timeout for INFINITE. Chunk very
     * long relative waits to keep the guest clock and host arithmetic safe. */
    if (ns > 86400000000000ULL) ns = 86400000000000ULL;
    struct timespec relative = {(time_t)(ns / 1000000000), (long)(ns % 1000000000)};
    pthread_cond_timedwait_relative_np(&changed, &lock, &relative);
    return 1;
}

/* Send rights for local semaphores live in the same namespace. Claiming a
 * waiter under the lock prevents a later caller from stealing its token.
 * A destroyed name never retains a waiting thread's stack pointer. */
kern_return_t semaphore_create(task_t task, semaphore_t *name, int policy, int initial) {
    CHECK_TASK();
    if (!name || initial < 0) return KERN_INVALID_ARGUMENT;
    if (policy != SYNC_POLICY_FIFO && policy != SYNC_POLICY_LIFO) return KERN_NOT_SUPPORTED;
    return create(name, (Port){.kind=SEMAPHORE, .tokens=(uint32_t)initial, .refs=1, .flags=(uint32_t)policy});
}
kern_return_t semaphore_destroy(task_t task, semaphore_t name) {
    LOOKUP();
    if (p->kind != SEMAPHORE) RETURN(KERN_INVALID_ARGUMENT);
    --p->refs;
    remove_receive(p);
    RETURN(KERN_SUCCESS);
}
static kern_return_t signal_locked(Port *p, int all) {
    if (!p || p->kind != SEMAPHORE) return KERN_INVALID_ARGUMENT;
    if (!p->first) {
        if (!all) {
            if (p->tokens == INT32_MAX) return KERN_RESOURCE_SHORTAGE;
            ++p->tokens;
        }
        return KERN_SUCCESS;
    }
    do {
        Waiter *w = p->first;
        if (!(p->first = w->next)) p->last = NULL;
        w->claimed = 1;
    } while (all && p->first);
    pthread_cond_broadcast(&changed);
    return KERN_SUCCESS;
}
kern_return_t semaphore_signal(semaphore_t name) {
    pthread_mutex_lock(&lock);
    RETURN(signal_locked(lookup(name), 0));
}
kern_return_t semaphore_signal_all(semaphore_t name) {
    pthread_mutex_lock(&lock);
    RETURN(signal_locked(lookup(name), 1));
}
static kern_return_t take(semaphore_t name, semaphore_t signal, const mach_timespec_t *time) {
    if (time && (uint32_t)time->tv_nsec >= 1000000000) return KERN_INVALID_VALUE;
    uint64_t deadline = time ? mach_absolute_time() + (uint64_t)time->tv_sec * 1000000000 +
                               time->tv_nsec : UINT64_MAX;
    pthread_mutex_lock(&lock);
    Port *p = lookup(name);
    if (!p || p->kind != SEMAPHORE) RETURN(KERN_INVALID_ARGUMENT);
    if (signal) {
        int rc = signal_locked(lookup(signal), 0);
        if (rc != KERN_SUCCESS) RETURN(rc);
    }
    if (p->tokens) { --p->tokens; RETURN(KERN_SUCCESS); }
    Waiter waiter = {0};
    if (p->flags == SYNC_POLICY_LIFO && p->first) {
        waiter.next = p->first;
        p->first = &waiter;
    } else {
        if (p->last) p->last->next = &waiter;
        else p->first = &waiter;
        p->last = &waiter;
    }
    while (wait_for_change(deadline)) {
        if (waiter.claimed) RETURN(KERN_SUCCESS);
        if (p->name != name || p->kind != SEMAPHORE) RETURN(KERN_TERMINATED);
    }
    Waiter *prev = NULL;
    for (Waiter *w = p->first; w != &waiter; w = w->next) prev = w;
    if (prev) prev->next = waiter.next;
    else p->first = waiter.next;
    if (p->last == &waiter) p->last = prev;
    RETURN(KERN_OPERATION_TIMED_OUT);
}
kern_return_t semaphore_wait(semaphore_t name) { return take(name, 0, NULL); }
kern_return_t semaphore_timedwait(semaphore_t name, mach_timespec_t time) { return take(name, 0, &time); }
kern_return_t semaphore_wait_signal(semaphore_t name, semaphore_t signal) {
    return signal ? take(name, signal, NULL) : KERN_INVALID_ARGUMENT;
}
kern_return_t semaphore_timedwait_signal(semaphore_t name, semaphore_t signal, mach_timespec_t time) {
    return signal ? take(name, signal, &time) : KERN_INVALID_ARGUMENT;
}

enum { BOOTSTRAP_NOT_PRIVILEGED=1100, BOOTSTRAP_NAME_IN_USE=1101,
       BOOTSTRAP_UNKNOWN_SERVICE=1102, BOOTSTRAP_SERVICE_ACTIVE=1103,
       BOOTSTRAP_NO_MEMORY=1105, BOOTSTRAP_MAX_NAME_LEN=128 };
#include "parent-ipc.inc"

/* Local inline messages and narrow parent-child transport. */
static mach_msg_return_t send_inline(mach_msg_header_t *h, mach_msg_size_t size,
                                     mach_msg_option_t opt, mach_msg_timeout_t ms) {
    if (!h) return MACH_SEND_INVALID_DATA;
    if (size < sizeof(*h) || size % 4) return MACH_SEND_MSG_TOO_SMALL;
    if (size > MAX_MESSAGE) return MACH_SEND_TOO_LARGE;
    mach_msg_type_name_t disp = MACH_MSGH_BITS_REMOTE(h->msgh_bits);
    int isComplex = !!MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits);
    if (isComplex && (size < sizeof(mach_msg_base_t) || h->msgh_local_port ||
                    MACH_MSGH_BITS_HAS_LOCAL(h->msgh_bits))) return MACH_SEND_INVALID_TYPE;
    if (h->msgh_voucher_port || MACH_MSGH_BITS_HAS_VOUCHER(h->msgh_bits)) return MACH_SEND_INVALID_VOUCHER;
    int move_once = disp == MACH_MSG_TYPE_MOVE_SEND_ONCE;
    int once = move_once || disp == MACH_MSG_TYPE_MAKE_SEND_ONCE;
    if (!once && disp != MACH_MSG_TYPE_COPY_SEND && disp != MACH_MSG_TYPE_MOVE_SEND &&
        disp != MACH_MSG_TYPE_MAKE_SEND) return MACH_SEND_INVALID_RIGHT;
    mach_port_name_t dest = h->msgh_remote_port;
    uint64_t deadline = deadline_for(opt & MACH_SEND_TIMEOUT, ms);
    pthread_mutex_lock(&lock);
    Port *endpoint = lookup(dest);
    if (endpoint && endpoint->remote) {
        if (isComplex && ((!endpoint->channel && endpoint->kind != REMOTE_ONCE) || !scion_memory_transfer ||
                          !scion_ipc_receive_from)) RETURN(MACH_SEND_INVALID_TYPE);
        int result = send_remote_locked(endpoint,h,size,disp,deadline);
        RETURN(result);
    }
    Port *p, *right = NULL;
    for (;;) {
        p = lookup(dest);
        if (move_once) {
            if (!p || p->kind != SEND_ONCE) RETURN(MACH_SEND_INVALID_RIGHT);
            right = p;
            p = destination_locked(right->once);
        }
        if (!p || p->kind != RECEIVE || (!once && disp != MACH_MSG_TYPE_MAKE_SEND && !p->refs))
            RETURN(MACH_SEND_INVALID_DEST);
        if (once) {
            if (!move_once && p->queued + p->reservations >= MACH_PORT_QLIMIT_MAX)
                RETURN(MACH_SEND_NO_BUFFER);
            break;
        }
        if (p->queued < p->qlimit && p->queued + p->reservations < MACH_PORT_QLIMIT_MAX) break;
        if (!wait_for_change(deadline)) RETURN(MACH_SEND_TIMED_OUT);
    }
    unsigned extra=0;
    int validation=ool_size(h,size,&extra);
    if (validation) RETURN(validation);
    if (sizeof(Message) + size + extra > MAX_BUFFER - buffered) RETURN(MACH_SEND_NO_BUFFER);
    Message *m = malloc(sizeof(*m) + size + extra);
    if (!m) RETURN(MACH_SEND_NO_BUFFER);
    m->next = NULL;
    m->reply = 0;
    m->channelReply = 0;
    m->localOnce = NULL;
    m->localReply = 0;
    m->size = size;
    m->extra = extra;
    m->senderPid = (uint32_t)getpid();
    memcpy(m->data, h, size);
    mach_msg_header_t *copy = (mach_msg_header_t *)m->data;
    copy->msgh_size = size;
    copy->msgh_local_port = p->name;
    copy->msgh_remote_port = MACH_PORT_NULL;
    copy->msgh_bits = MACH_MSGH_BITS(0, once ? MACH_MSG_TYPE_PORT_SEND_ONCE : MACH_MSG_TYPE_PORT_SEND);
    buffered += sizeof(*m) + size + extra;
    if (isComplex) copy->msgh_bits |= MACH_MSGH_BITS_COMPLEX;
    int error = snapshot_ool(copy,size,extra);
    if (!error) error = isComplex ? memory_message(copy,size,MEMORY_QUEUE) : queue_local_reply(m,h,p,disp);
    if (error) {
        buffered -= sizeof(*m) + size + extra;
        free(m);
        RETURN(error);
    }
    if (disp == MACH_MSG_TYPE_MOVE_SEND) --p->refs;
    if (disp == MACH_MSG_TYPE_MAKE_SEND) ++p->makes;
    if (right) {
        notify_locked(&right->once, 0, 0);
        *right = (Port){0};
    }
    Wake sent = enqueue_locked(p,m);
    Wake exhausted = once ? (Wake){0} : last_sender_locked(p);
    pthread_mutex_unlock(&lock);
    signal_observers(sent);
    signal_observers(exhausted);
    return KERN_SUCCESS;
}

/* Caller holds the table lock. Return an available member without consuming it. */
static Port *ready(Port *p) {
    if (p->kind == SET) {
        for (size_t i = 0; i < COUNT; i++)
            if (ports[i].set == p->name && ports[i].head) return &ports[i];
    }
    return p->head ? p : NULL;
}

static mach_msg_return_t deliver_locked(Port *p, mach_msg_header_t *h, mach_msg_size_t size,
                                        mach_msg_option_t opt, unsigned ts) {
    Message *m = p->head;
    mach_msg_context_trailer_t trailer;
    if (!make_trailer(&trailer,m,p,ts,p->sequence)) return MACH_RCV_INVALID_TRAILER;
    int result = KERN_SUCCESS;
    if (size < m->size + ts) {
        if (opt & MACH_RCV_LARGE) {
            if (size >= sizeof(*h)) {
                h->msgh_size = m->size;
                if (opt & MACH_RCV_LARGE_IDENTITY) h->msgh_local_port = p->name;
            }
            return MACH_RCV_TOO_LARGE;
        }
        result = MACH_RCV_TOO_LARGE;
    } else {
        /* Allocate a local reply right only on actual delivery. A peek
         * or MACH_RCV_LARGE retry cannot duplicate the capability. */
        if (m->channelReply) {
            int r = deliver_channel_reply_locked(m);
            if (r) return r;
        }
        if (m->reply) {
            mach_port_t reply;
            if (create_locked(&reply,(Port){.kind=REMOTE_ONCE,.refs=1,.remote=m->reply}))
                return MACH_RCV_HEADER_ERROR | MACH_MSG_IPC_SPACE;
            ++ipcUsers;
            ((mach_msg_header_t *)m->data)->msgh_remote_port = reply;
            m->reply = 0;
        }
        if (m->localReply) {
            int error = deliver_local_reply(m);
            if (error) return error;
        }
        mach_msg_header_t *copy = (void *)m->data;
        if (MACH_MSGH_BITS_IS_COMPLEX(copy->msgh_bits)) {
            mach_vm_address_t owned=0;
            mach_msg_ool_descriptor_t *d=ool_tail(copy,m->size);
            if (d) {
                if (!m->extra || d->size!=m->extra || d->address ||
                    mach_vm_allocate(mach_task_self(),&owned,m->extra,VM_FLAGS_ANYWHERE))
                    return MACH_RCV_BODY_ERROR | MACH_MSG_VM_SPACE;
                memcpy((void *)(uintptr_t)owned,m->data+m->size,m->extra);
            }
            int error = memory_message(copy,m->size,MEMORY_DELIVER);
            if (error) {
                if (owned) mach_vm_deallocate(mach_task_self(),owned,m->extra);
                return error;
            }
            if (d) {
                d->address=(void *)(uintptr_t)owned;
                d->deallocate=1;
            }
        }
        memcpy(h, m->data, m->size);
        copy->msgh_bits &= ~MACH_MSGH_BITS_COMPLEX; /* transferred, not discarded */
        memcpy((uint8_t *)h + m->size, &trailer, ts);
    }
    dequeue(p);
    pthread_cond_broadcast(&changed);
    return result;
}
static mach_msg_return_t receive_inline(mach_msg_header_t *h, mach_msg_size_t size,
                                       mach_port_name_t name, mach_msg_option_t opt, mach_msg_timeout_t ms) {
    if (!h && size) return MACH_RCV_INVALID_DATA;
    unsigned ts = trailer_size((uint32_t)opt);
    if (!ts) return MACH_RCV_INVALID_TRAILER;
    uint64_t deadline = deadline_for(opt & MACH_RCV_TIMEOUT, ms);
    pthread_mutex_lock(&lock);
    Port *p;
    int waited = 0;
    for (;;) {
        p = lookup(name);
        if (!p || (p->kind != RECEIVE && p->kind != SET))
            RETURN(waited ? MACH_RCV_PORT_DIED : MACH_RCV_INVALID_NAME);
        if ((p = ready(p))) break;
        if (!wait_for_change(deadline)) RETURN(MACH_RCV_TIMED_OUT);
        waited = 1;
    }
    mach_msg_return_t result = deliver_locked(p,h,size,opt,ts);
    ScionPortEvent rearm = (!result && p->head) ? p->dispatchWake : NULL;
    mach_port_name_t receiver = p->name;
    unlock_notify();
    if (rearm) rearm(receiver, 0);
    return result;
}

mach_msg_return_t mach_msg_overwrite(mach_msg_header_t *msg, mach_msg_option_t opt,
                                     mach_msg_size_t ss, mach_msg_size_t rs, mach_port_name_t name,
                                     mach_msg_timeout_t timeout, mach_port_name_t notify,
                                     mach_msg_header_t *received, mach_msg_size_t scatter_size) {
    if (scatter_size) return MACH_RCV_INVALID_DATA;
    if (notify) return (opt & MACH_SEND_MSG) ? MACH_SEND_INVALID_NOTIFY : MACH_RCV_INVALID_NOTIFY;
    if (opt & MACH_MSG_STRICT_REPLY)
        return (opt & MACH_SEND_MSG) ? MACH_SEND_INVALID_REPLY : MACH_RCV_INVALID_REPLY;
    if (opt & MACH_SEND_TRAILER) return MACH_SEND_INVALID_TRAILER;
    if (opt & MACH_SEND_MSG) {
        mach_msg_return_t r = send_inline(msg, ss, opt, timeout);
        if (r && r!=MACH_SEND_TIMED_OUT && msg && ss>=sizeof(mach_msg_base_t) &&
            MACH_MSGH_BITS_IS_COMPLEX(msg->msgh_bits) && getenv("SCION_CHILD_DIAGNOSTICS")) {
            const mach_msg_base_t *b=(const void *)msg;
            const unsigned count=b->body.msgh_descriptor_count;
            const unsigned char *p=(const void *)(b+1);
            size_t remain=ss-sizeof(*b);
            for (unsigned i=0;i<count && i<8 && remain>=12;++i) {
                unsigned type=p[11],name=0;
                if (type==MACH_MSG_PORT_DESCRIPTOR) memcpy(&name,p,4);
                fprintf(stderr,"[scion:mach] pid=%d error=%x id=%x dest=%x size=%u descriptor=%u/%u type=%u name=%x disp=%u\n",
                        getpid(),(unsigned)r,(unsigned)msg->msgh_id,msg->msgh_remote_port,ss,i+1,count,type,name,p[10]);
                unsigned step=type==MACH_MSG_PORT_DESCRIPTOR ? 12 : 16;
                if (step>remain) break;
                remain-=step;
                p+=step;
            }
        }
        if (r) return r;
    }
    if (opt & MACH_RCV_MSG) return receive_inline(received ? received : msg, rs, name, opt, timeout);
    return KERN_SUCCESS;
}
mach_msg_return_t mach_msg(mach_msg_header_t *msg, mach_msg_option_t opt,
                           mach_msg_size_t ss, mach_msg_size_t rs, mach_port_name_t name,
                           mach_msg_timeout_t timeout, mach_port_name_t notify) {
    return mach_msg_overwrite(msg, opt, ss, rs, name, timeout, notify, NULL, 0);
}
mach_msg_return_t mach_msg_send(mach_msg_header_t *h) {
    return h ? mach_msg(h, MACH_SEND_MSG, h->msgh_size, 0, 0, 0, 0) : MACH_SEND_INVALID_DATA;
}
mach_msg_return_t mach_msg_receive(mach_msg_header_t *h) {
    return h ? mach_msg(h, MACH_RCV_MSG, 0, h->msgh_size, h->msgh_local_port, 0, 0) : MACH_RCV_INVALID_DATA;
}
void mach_msg_destroy(mach_msg_header_t *h) {
    /* Drop an unsent move or the reply right of a received message.
     * A failed COPY_SEND never acquired a user reference here. */
    if (h && MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits)) destroy_memory_descriptors(h);
    if (h &&
        (MACH_MSGH_BITS_REMOTE(h->msgh_bits) == MACH_MSG_TYPE_MOVE_SEND ||
         MACH_MSGH_BITS_REMOTE(h->msgh_bits) == MACH_MSG_TYPE_MOVE_SEND_ONCE) && h->msgh_remote_port) {
        mach_port_deallocate(mach_task_self(), h->msgh_remote_port);
        h->msgh_remote_port = MACH_PORT_NULL;
    }
}

#include "kqueue.inc"

/* Each dynamic PID-qualified check-in can also receive from a direct
 * Mach-O child when the host grants it that exact service at spawn. */
typedef struct {
    mach_port_t target;
    unsigned exported;
    char service[BOOTSTRAP_MAX_NAME_LEN];
} Binding;
static Binding bindings[COUNT];
mach_port_t bootstrap_port = MACH_PORT_NULL;

static void unpublish_locked(mach_port_name_t name) {
    for (size_t i = 0; i < COUNT; ++i)
        if (bindings[i].target == name) bindings[i] = (Binding){0};
}
static Binding *binding_locked(const char *service) {
    Binding *empty = NULL;
    for (size_t i = 0; i < COUNT; ++i) {
        if (!bindings[i].target) {
            if (!empty) empty = &bindings[i];
        } else if (!strcmp(service,bindings[i].service)) return &bindings[i];
    }
    return empty;
}
static void publish_locked(Binding *b, const char *service, Port *p) {
    b->target = p->name;
    strcpy(b->service, service);
    ++p->registrations;
}
static kern_return_t service_name(mach_port_t port, const char *service, char *copy) {
    if (port != bootstrap_port) return BOOTSTRAP_NOT_PRIVILEGED;
    if (!service || !*service) return KERN_INVALID_ARGUMENT;
    for (size_t i = 0; i < BOOTSTRAP_MAX_NAME_LEN; ++i)
        if (!(copy[i] = service[i])) return KERN_SUCCESS;
    return KERN_INVALID_ARGUMENT;
}
/* With no launchd job manifest, check-in can create only a service
 * qualified with this process's own decimal pid (<name>.<pid>). */
static int process_qualified(const char *name) {
    const char *dot = strrchr(name, '.');
    if (!dot || dot == name || dot[1] < '1' || dot[1] > '9') return 0;
    uint64_t id = 0;
    for (const char *s = dot + 1; *s; ++s) {
        if (*s < '0' || *s > '9') return 0;
        id = id * 10 + (unsigned)(*s - '0');
        if (id > INT32_MAX) return 0;
    }
    return (pid_t)id == getpid();
}
kern_return_t bootstrap_look_up(mach_port_t port, const char *service, mach_port_t *out) {
    if (!out) return KERN_INVALID_ARGUMENT;
    *out = MACH_PORT_NULL;
    char key[BOOTSTRAP_MAX_NAME_LEN];
    kern_return_t kr = service_name(port, service, key);
    if (kr) return kr;
    pthread_mutex_lock(&lock);
    Binding *b = binding_locked(key);
    Port *p = b ? lookup(b->target) : NULL;
    if (!p || p->kind != RECEIVE) RETURN(remote_lookup_locked(key,out));
    kr = transfer_send(p, MACH_MSG_TYPE_MAKE_SEND);
    if (!kr) *out = p->name;
    RETURN(kr);
}
kern_return_t bootstrap_check_in(mach_port_t port, const char *service, mach_port_t *out) {
    if (!out) return KERN_INVALID_ARGUMENT;
    *out = MACH_PORT_NULL;
    char key[BOOTSTRAP_MAX_NAME_LEN];
    kern_return_t kr = service_name(port, service, key);
    if (kr) return kr;
    int dynamic = process_qualified(key);
    pthread_mutex_lock(&lock);
    Binding *b = binding_locked(key);
    if (b && b->target) RETURN(BOOTSTRAP_SERVICE_ACTIVE);
    if (!dynamic) RETURN(BOOTSTRAP_UNKNOWN_SERVICE);
    if (!b) RETURN(BOOTSTRAP_NO_MEMORY);
    kr = create_locked(out, (Port){.kind=RECEIVE, .qlimit=MACH_PORT_QLIMIT_DEFAULT});
    if (kr) RETURN(BOOTSTRAP_NO_MEMORY);
    publish_locked(b, key, lookup(*out));
    export_ipc_locked(key,lookup(*out));
    b->exported = lookup(*out)->published;
    RETURN(KERN_SUCCESS);
}
kern_return_t bootstrap_register(mach_port_t port, const char *service, mach_port_t target) {
    char key[BOOTSTRAP_MAX_NAME_LEN];
    kern_return_t kr = service_name(port, service, key);
    if (kr) return kr;
    pthread_mutex_lock(&lock);
    Binding *b = binding_locked(key);
    if (!target) {
        if (!b || !b->target) RETURN(BOOTSTRAP_UNKNOWN_SERVICE);
        Port *p = lookup(b->target);
        if (p && b->exported) unexport_ipc_locked(p);
        if (p && p->registrations) --p->registrations;
        *b = (Binding){0};
        RETURN(KERN_SUCCESS);
    }
    if (!b) RETURN(BOOTSTRAP_NO_MEMORY);
    if (b->target) RETURN(BOOTSTRAP_NAME_IN_USE);
    Port *p = lookup(target);
    if (!p || p->kind != RECEIVE || !p->refs) RETURN(KERN_INVALID_RIGHT);
    publish_locked(b, key, p);
    RETURN(KERN_SUCCESS);
}
const char *bootstrap_strerror(kern_return_t code) {
    switch (code) {
    case KERN_SUCCESS: return "Success";
    case KERN_INVALID_ARGUMENT: return "Invalid argument";
    case BOOTSTRAP_NOT_PRIVILEGED: return "Not privileged";
    case BOOTSTRAP_NAME_IN_USE: return "Name already in use";
    case BOOTSTRAP_UNKNOWN_SERVICE: return "Unknown service";
    case BOOTSTRAP_SERVICE_ACTIVE: return "Service already active";
    case BOOTSTRAP_NO_MEMORY: return "No memory";
    default: return "Bootstrap service unavailable";
    }
}
