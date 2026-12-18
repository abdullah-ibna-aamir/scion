/* Replies between local Mach ports. A queued message holds the right,
 * not a user reference. A short-buffer probe cannot acquire the right. */
static Wake deferred[COUNT];
static unsigned deferredSlots[COUNT], deferredCount;

static void defer_notice(Wake wake) {
    if (!wake.name || (!wake.cf && !wake.dispatch)) return;
    unsigned slot = wake.name % COUNT;
    if (!deferred[slot].name) deferredSlots[deferredCount++] = slot;
    deferred[slot] = wake;
}

/* Several messages may be dropped in one operation. Re-entrant observers
 * must see a consistent table after the operation has committed. */
static void unlock_notify(void) {
    while (deferredCount) {
        unsigned slot = deferredSlots[--deferredCount];
        Wake wake = deferred[slot];
        deferred[slot] = (Wake){0};
        if (!lookup(wake.name)) continue;
        pthread_mutex_unlock(&lock);
        signal_observers(wake);
        pthread_mutex_lock(&lock);
    }
    pthread_mutex_unlock(&lock);
}

static mach_msg_return_t queue_local_reply(Message *m, const mach_msg_header_t *h,
                                            Port *dest, unsigned destType) {
    mach_port_name_t name = h->msgh_local_port;
    unsigned type = MACH_MSGH_BITS_LOCAL(h->msgh_bits);
    if (!name && !type) return KERN_SUCCESS;
    Port *r = lookup(name);
    if (!r || r->kind != RECEIVE) return MACH_SEND_INVALID_REPLY;
    if (type == MACH_MSG_TYPE_MAKE_SEND_ONCE) {
        if (r == dest && r->queued + r->reservations + 1 >= MACH_PORT_QLIMIT_MAX)
            return MACH_SEND_NO_BUFFER;
        m->localOnce = reserve_locked(r);
        if (!m->localOnce) return MACH_SEND_NO_BUFFER;
    } else {
        switch (type) {
        case MACH_MSG_TYPE_MAKE_SEND:
            ++r->makes;
            break;
        case MACH_MSG_TYPE_COPY_SEND:
            if (!r->refs) return MACH_SEND_INVALID_REPLY;
            break;
        case MACH_MSG_TYPE_MOVE_SEND:
            if (r->refs <= (unsigned)(r == dest && destType == MACH_MSG_TYPE_MOVE_SEND))
                return MACH_SEND_INVALID_REPLY;
            --r->refs;
            break;
        default:
            return MACH_SEND_INVALID_REPLY;
        }
        ++r->inFlight;
    }
    m->localReply = name;
    return KERN_SUCCESS;
}

static void discard_local_reply(Message *m) {
    Port *r = lookup(m->localReply);
    if (m->localOnce)
        defer_notice(notify_locked(&m->localOnce,MACH_NOTIFY_SEND_ONCE,0));
    else if (r && r->kind == RECEIVE && r->inFlight) {
        --r->inFlight;
        defer_notice(last_sender_locked(r));
    }
    m->localReply = 0;
}

static mach_msg_return_t deliver_local_reply(Message *m) {
    mach_msg_header_t *copy = (void *)m->data;
    mach_port_name_t name = m->localReply;
    Port *r = lookup(name);
    int once = m->localOnce != NULL;
    if (!r || r->kind != RECEIVE) {
        if (once) notify_locked(&m->localOnce,0,0);
        name = MACH_PORT_DEAD;
    } else if (once) {
        if (create_locked(&name,(Port){.kind=SEND_ONCE,.refs=1,.once=m->localOnce}))
            return MACH_RCV_HEADER_ERROR | MACH_MSG_IPC_SPACE;
        m->localOnce = NULL;
    } else {
        if (r->refs == MAX_REFS || !r->inFlight)
            return MACH_RCV_HEADER_ERROR | MACH_MSG_IPC_SPACE;
        --r->inFlight;
        ++r->refs;
    }
    m->localReply = 0;
    copy->msgh_remote_port = name;
    copy->msgh_bits |= MACH_MSGH_BITS(once ? MACH_MSG_TYPE_PORT_SEND_ONCE : MACH_MSG_TYPE_PORT_SEND,0);
    return KERN_SUCCESS;
}
