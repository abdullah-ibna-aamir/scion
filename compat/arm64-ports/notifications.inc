/* Local send-once and notification rights. All *_locked helpers run
 * with the port table locked. Deliver callbacks only after unlocking. */
typedef struct {
    mach_port_name_t name;
    ScionPortEvent cf, dispatch;
} Wake;

static void signal_observers(Wake w) {
    if (w.cf) w.cf(w.name, 0);
    if (w.dispatch) w.dispatch(w.name, 0);
}
static Wake enqueue_locked(Port *p, Message *m) {
    if (p->tail) p->tail->next = m; else p->head = m;
    p->tail = m;
    ++p->queued;
    kq_notify(p->name,p->set);
    pthread_cond_broadcast(&changed);
    return (Wake){p->name, p->wake, p->dispatchWake};
}

/* Reserve queue capacity and storage when creating a send-once right.
 * A later last-sender transition must not silently lose a notification
 * just because the normal queue filled after registration. */
enum { NOTICE_BYTES = offsetof(mach_dead_name_notification_t, trailer) };
_Static_assert(NOTICE_BYTES == offsetof(mach_no_senders_notification_t, trailer), "notification payload size");
static Message *reserve_locked(Port *receiver) {
    size_t bytes = sizeof(Message) + NOTICE_BYTES;
    if (receiver->queued + receiver->reservations >= MACH_PORT_QLIMIT_MAX ||
        bytes > MAX_BUFFER - buffered) return NULL;
    Message *m = calloc(1, bytes);
    if (m) {
        m->size = NOTICE_BYTES;
        ((mach_msg_header_t *)m->data)->msgh_local_port = receiver->name;
        ++receiver->reservations;
        buffered += bytes;
    }
    return m;
}
static Port *destination_locked(Message *m) {
    if (!m) return NULL;
    Port *receiver = lookup(((mach_msg_header_t *)m->data)->msgh_local_port);
    return receiver && receiver->kind == RECEIVE ? receiver : NULL;
}
static Wake notify_locked(Message **right, mach_msg_id_t id, uint32_t value) {
    Message *m = *right;
    if (!m) return (Wake){0};
    *right = NULL;
    Port *receiver = destination_locked(m);
    if (receiver) --receiver->reservations;
    if (!id || !receiver) {
        buffered -= sizeof(*m) + m->size;
        free(m);
        if (receiver) pthread_cond_broadcast(&changed);
        return (Wake){0};
    }
    mach_dead_name_notification_t *n = (void *)m->data;
    if (id == MACH_NOTIFY_SEND_ONCE) {
        buffered -= m->size - sizeof(mach_msg_header_t);
        m->size = sizeof(mach_msg_header_t);
    } else {
        n->NDR = NDR_record;
        n->not_port = value; /* same offset as not_count for NO_SENDERS */
    }
    n->not_header.msgh_size = m->size;
    n->not_header.msgh_id = id;
    n->not_header.msgh_bits = MACH_MSGH_BITS(0, MACH_MSG_TYPE_PORT_SEND_ONCE);
    m->senderPid = (uint32_t)getpid();
    return enqueue_locked(receiver,m);
}
static Wake last_sender_locked(Port *p) {
    if (p->kind == RECEIVE && !p->refs && !p->inFlight)
        return notify_locked(&p->noSenders, MACH_NOTIFY_NO_SENDERS, p->makes);
    return (Wake){0};
}
static Wake abandon_once_locked(Port *p) {
    Message *right = p->once;
    *p = (Port){0};
    return notify_locked(&right, MACH_NOTIFY_SEND_ONCE, 0);
}

/* A dead destination turns user-owned send-once names into dead names.
 * A pending notification aimed at that destination can only return a
 * dead right on cancellation. Never retarget it after port slot reuse. */
static void orphan_locked(Port *receiver) {
    if (!receiver->reservations) return;
    for (size_t i = 0; i < COUNT; ++i) {
        Port *p = &ports[i];
        if (!p->name) continue;
        if (destination_locked(p->once) == receiver) {
            notify_locked(&p->once,0,0);
            *p = (Port){.name=p->name, .kind=DEAD, .refs=1};
        }
        if (destination_locked(p->death) == receiver)
            ((mach_msg_header_t *)p->death->data)->msgh_local_port = MACH_PORT_DEAD;
        if (destination_locked(p->noSenders) == receiver)
            ((mach_msg_header_t *)p->noSenders->data)->msgh_local_port = MACH_PORT_DEAD;
    }
}

static kern_return_t make_once_locked(Port *receiver, mach_port_t *out) {
    Message *m = reserve_locked(receiver);
    if (!m) return KERN_RESOURCE_SHORTAGE;
    kern_return_t result = create_locked(out, (Port){.kind=SEND_ONCE, .refs=1, .once=m});
    if (result) notify_locked(&m,0,0);
    return result;
}

kern_return_t mach_port_request_notification(ipc_space_t task, mach_port_name_t name,
        mach_msg_id_t id, mach_port_mscount_t sync, mach_port_t notify,
        mach_msg_type_name_t disposition, mach_port_t *previous) {
    CHECK_TASK();
    if (!previous || !MACH_PORT_VALID(name)) return KERN_INVALID_ARGUMENT;
    *previous = MACH_PORT_NULL;
    if (id == MACH_NOTIFY_SEND_POSSIBLE || id == MACH_NOTIFY_PORT_DESTROYED)
        return KERN_NOT_SUPPORTED;
    /* SEND_ONCE is generated on abandonment, never requested directly. */
    if (id != MACH_NOTIFY_DEAD_NAME && id != MACH_NOTIFY_NO_SENDERS) return KERN_INVALID_VALUE;
    if (notify == MACH_PORT_DEAD) return KERN_INVALID_CAPABILITY;
    if (disposition != MACH_MSG_TYPE_MAKE_SEND_ONCE && disposition != MACH_MSG_TYPE_MOVE_SEND_ONCE)
        return KERN_INVALID_VALUE;
    LOOKUP();
    if (id == MACH_NOTIFY_NO_SENDERS && p->kind != RECEIVE) RETURN(KERN_INVALID_RIGHT);
    if (p->kind != RECEIVE && p->kind != DEAD && p->kind != REMOTE) RETURN(KERN_NOT_SUPPORTED);
    if (p->kind == DEAD) {
        if (!sync || !notify) RETURN(KERN_INVALID_ARGUMENT);
        if (p->refs == MAX_REFS) RETURN(KERN_UREFS_OVERFLOW);
    }
    Message **slot = id == MACH_NOTIFY_NO_SENDERS ? &p->noSenders : &p->death;
    Message *fresh = NULL;
    Port *moved = NULL;
    if (notify) {
        Port *receiver = lookup(notify);
        if (!receiver || receiver->kind == DEAD) RETURN(KERN_INVALID_CAPABILITY);
        if (disposition == MACH_MSG_TYPE_MAKE_SEND_ONCE) {
            if (receiver->kind != RECEIVE) RETURN(KERN_INVALID_RIGHT);
            fresh = reserve_locked(receiver);
            if (!fresh) RETURN(KERN_RESOURCE_SHORTAGE);
        } else {
            if (receiver->kind != SEND_ONCE) RETURN(KERN_INVALID_RIGHT);
            moved = receiver;
            fresh = moved->once;
        }
    }
    /* Replacement is transactional. If there is no room to return the
     * old right, the new right and previous registration remain valid. */
    if (*slot) {
        if (destination_locked(*slot)) {
            int result = create_locked(previous, (Port){.kind=SEND_ONCE, .refs=1, .once=*slot});
            if (result) {
                if (!moved) notify_locked(&fresh,0,0);
                RETURN(result);
            }
        } else {
            notify_locked(slot,0,0);
            *previous = MACH_PORT_DEAD;
        }
    }
    if (moved) *moved = (Port){0};
    *slot = fresh;
    Wake wake = {0};
    if (p->kind == DEAD) {
        ++p->refs;
        wake = notify_locked(slot, MACH_NOTIFY_DEAD_NAME, name);
    } else if (id == MACH_NOTIFY_NO_SENDERS && !p->refs && sync <= p->makes) {
        wake = last_sender_locked(p);
    }
    pthread_mutex_unlock(&lock);
    signal_observers(wake);
    return KERN_SUCCESS;
}
