/* A channel has two independent directions. Each local right owns only
 * its half of a host grant. A token is never returned in a Mach message,
 * accepted from an inline field, or interpreted as a local port name.
 * All functions here run under the process-local port table mutex. */
enum {
    CHANNEL_BIND=1, CHANNEL_CLOSE_RECEIVE=2, CHANNEL_CLOSE_SEND=3, CHANNEL_QUERY=4,
    CHANNEL_RECEIVER_LIVE=1, CHANNEL_SENDER_LIVE=2,
    CHANNEL_RESERVED=1, CHANNEL_BOUND=2, CHANNEL_PREFLIGHT=3,
    CHANNEL_MARKER=0x5343, IDENTITY_MARKER=0x5349, CHANNEL_PEER_PID=7
};

static void detach_channel_locked(Port *p) {
    uint64_t token = p->channel;
    if (!token) return;
    int sender = p->kind == REMOTE;
    p->channel = 0;
    if (sender) p->remote = 0;
    if (p->channelSender) {
        p->channelSender = 0;
        --p->inFlight;
    }
    --ipcUsers;
    if (p->kind != PID_ONLY)
        scion_ipc_channel(token,sender ? CHANNEL_CLOSE_SEND : CHANNEL_CLOSE_RECEIVE,0);
    pthread_cond_broadcast(&changed);
}

static void check_channel_locked(Port *p) {
    if (!p->channel || p->channelPending || (p->kind == RECEIVE && !p->channelSender)) return;
    if (p->kind == PID_ONLY) {
        if (scion_ipc_channel(p->channel,CHANNEL_PEER_PID,0) != p->foreignPid) remove_receive(p);
        return;
    }
    int64_t flags = scion_ipc_channel(p->channel,CHANNEL_QUERY,0);
    if (flags < 0 || flags > 3) flags = 0;
    if (p->kind == REMOTE) {
        if (!(flags & CHANNEL_RECEIVER_LIVE)) remove_receive(p);
        return;
    }
    /* Count the entire peer as a single sender. Ordinary local sends,
     * including local rights in transit, retain their own counts. */
    if (!(flags & CHANNEL_SENDER_LIVE)) {
        p->channelSender = 0;
        --p->inFlight;
        Wake w = last_sender_locked(p);
        if (w.name) {
            pthread_mutex_unlock(&lock);
            signal_observers(w);
            pthread_mutex_lock(&lock);
        }
    }
}

/* The verified transport has already mapped memory names into this
 * process. The single receive descriptor carries the queue limit instead
 * of a name. Reserve a hidden name until delivery of the entire batch. */
static int import_channel_locked(mach_msg_header_t *h, unsigned size, uint64_t token) {
    if (!scion_ipc_channel || !token) return MACH_SEND_INVALID_RIGHT;
    for (size_t i=0; i<COUNT; ++i)
        if (ports[i].kind == RECEIVE && ports[i].channel == token) return MACH_SEND_INVALID_RIGHT;
    int error = MACH_SEND_INVALID_TYPE;
    mach_msg_base_t *b = (void *)h;
    if (size < sizeof(*b) || size > IPC_LIMIT || size % 4 || h->msgh_size != size ||
        h->msgh_bits != MACH_MSGH_BITS_COMPLEX ||
        h->msgh_remote_port || h->msgh_local_port || h->msgh_voucher_port) goto fail;
    unsigned count = b->body.msgh_descriptor_count;
    mach_msg_port_descriptor_t *d = (void *)(b+1), *move = NULL;
    if (count > 64 || count > (size-sizeof(*b))/sizeof(*d)) goto fail;
    for (unsigned i=0; i<count; ++i) {
        if (d[i].type != MACH_MSG_PORT_DESCRIPTOR || d[i].pad1 || d[i].pad2) goto fail;
        if (d[i].disposition == MACH_MSG_TYPE_MOVE_RECEIVE) {
            if (move || !d[i].name || d[i].name > MACH_PORT_QLIMIT_MAX) goto fail;
            move = &d[i];
        } else if (d[i].disposition != MACH_MSG_TYPE_MOVE_SEND || !memory_entry(d[i].name)) goto fail;
    }
    if (!move) goto fail;
    mach_port_name_t name;
    if (create_locked(&name,(Port){.kind=RECEIVE,.qlimit=move->name,.channel=token,
                                   .channelPending=CHANNEL_RESERVED,.channelSender=1,.inFlight=1})) {
        error = MACH_SEND_NO_BUFFER;
        goto fail;
    }
    ++ipcUsers;
    move->name = name;
    move->pad2 = CHANNEL_MARKER;
    return 0;
fail:
    scion_ipc_channel(token,CHANNEL_CLOSE_RECEIVE,0);
    return error;
}

/* Preflight binds once, before delivering any memory references. The
 * IPC worker cannot deliver to the reserved name until we unlock. */
static int transfer_channel_locked(mach_msg_port_descriptor_t *d, unsigned action) {
    const int error = MACH_RCV_BODY_ERROR | MACH_MSG_IPC_SPACE;
    int relay=d->pad2==RELAY_MARKER;
    int sender=relay && d->disposition==MACH_MSG_TYPE_MOVE_SEND;
    if (d->type != MACH_MSG_PORT_DESCRIPTOR || (!sender && d->disposition != MACH_MSG_TYPE_MOVE_RECEIVE) ||
        d->pad1 || (!relay && d->pad2 != CHANNEL_MARKER) || !d->name || action == MEMORY_QUEUE) return error;
    if (action==MEMORY_DISCARD && relay && (d->name>>28)==4) {
        scion_ipc_channel(d->name,sender ? CHANNEL_CLOSE_SEND : CHANNEL_CLOSE_RECEIVE,0);
        return 0;
    }
    Port *p = &ports[d->name % COUNT];
    if (p->name != d->name || p->kind != (sender ? REMOTE : RECEIVE) ||
        !p->channel || !p->channelPending) return error;
    if (action == MEMORY_DISCARD) {
        detach_channel_locked(p);
        *p = (Port){0};
        d->name = 0;
        d->pad2 = 0;
        return 0;
    }
    if (action != CHANNEL_PREFLIGHT && action != MEMORY_DELIVER) return error;
    if (!sender && p->channelPending == CHANNEL_RESERVED) {
        if (scion_ipc_channel(p->channel,CHANNEL_BIND,p->name)) return error;
        p->channelPending = CHANNEL_BOUND;
    }
    if (action == MEMORY_DELIVER) {
        p->channelPending = 0;
        d->pad2 = 0;
        d->disposition = sender ? MACH_MSG_TYPE_PORT_SEND : MACH_MSG_TYPE_PORT_RECEIVE;
    }
    return 0;
}

/* The initial handshake may supply a send right for the opposite
 * direction. The message owns it until actual delivery, even after a
 * MACH_RCV_LARGE peek. Dropping the message drops only that right. */
static void discard_channel_reply_locked(Message *m) {
    if (m->channelReply) scion_ipc_channel(m->channelReply,CHANNEL_CLOSE_SEND,0);
    m->channelReply = 0;
}

static int deliver_channel_reply_locked(Message *m) {
    mach_port_name_t name;
    if (create_locked(&name,(Port){.kind=REMOTE,.remote=m->channelReply,
                                  .channel=m->channelReply,.refs=1}))
        return MACH_RCV_HEADER_ERROR | MACH_MSG_IPC_SPACE;
    ++ipcUsers;
    ((mach_msg_header_t *)m->data)->msgh_remote_port = name;
    m->channelReply = 0;
    return 0;
}

/* A single verified child identity is a local name for pid_for_task only.
 * No task control right, host process handle or IPC sending capability
 * accompanies this name. Never infer the PID from a message payload. */
kern_return_t pid_for_task(mach_port_name_t name, int *pid) {
    if (!pid) return KERN_INVALID_ARGUMENT;
    *pid = -1;
    if (name && name == mach_task_self()) {
        *pid = getpid();
        return KERN_SUCCESS;
    }
    pthread_mutex_lock(&lock);
    Port *p = lookup(name);
    if (!p || p->kind != PID_ONLY) RETURN(KERN_FAILURE);
    check_channel_locked(p);
    if (p->kind != PID_ONLY) RETURN(KERN_FAILURE);
    *pid = (int)p->foreignPid;
    RETURN(KERN_SUCCESS);
}

static int transfer_identity_locked(mach_msg_port_descriptor_t *d, unsigned action) {
    const int error = MACH_RCV_BODY_ERROR | MACH_MSG_IPC_SPACE;
    if (d->type != MACH_MSG_PORT_DESCRIPTOR || d->disposition != MACH_MSG_TYPE_MOVE_SEND ||
        d->pad1 || d->pad2 != IDENTITY_MARKER || !d->name || action == MEMORY_QUEUE) return error;
    Port *p = &ports[d->name % COUNT];
    if (p->name != d->name || p->kind != PID_ONLY || !p->channel || !p->channelPending) return error;
    if (action == CHANNEL_PREFLIGHT) return 0;
    if (action == MEMORY_DISCARD) {
        detach_channel_locked(p);
        *p = (Port){0};
        d->name = 0;
    } else if (action == MEMORY_DELIVER) {
        p->channelPending = 0;
        d->disposition = MACH_MSG_TYPE_PORT_SEND;
        check_channel_locked(p);
    } else return error;
    d->pad2 = 0;
    return 0;
}

/* The transport normalizes the sole identity descriptor. 0x203 is a
 * wire tag here, never a local task right or the identity of the peer. */
static int channel_identity_valid(mach_msg_header_t *h, uint32_t size) {
    mach_msg_base_t *b = (void *)h;
    mach_msg_port_descriptor_t *d = (void *)(b+1);
    if (size < sizeof(*b)+sizeof(*d) || size > IPC_LIMIT ||
        h->msgh_bits != MACH_MSGH_BITS_COMPLEX || b->body.msgh_descriptor_count != 1) return 0;
    return d->type == MACH_MSG_PORT_DESCRIPTOR && !d->pad1 && !d->pad2 &&
           d->disposition == MACH_MSG_TYPE_MOVE_SEND && d->name == 0x203;
}

#include "relay.inc"
/* Other complex messages carry only translated memory entries.
 * The handshake itself is an inline message. */
static int channel_memory_valid(mach_msg_header_t *h, uint32_t size) {
    mach_msg_base_t *b = (void *)h;
    if (size < sizeof(*b) || size > IPC_LIMIT || h->msgh_bits != MACH_MSGH_BITS_COMPLEX) return 0;
    unsigned count = b->body.msgh_descriptor_count;
    mach_msg_port_descriptor_t *d = (void *)(b+1);
    if (!count || count > 64 || count > (size-sizeof(*b))/sizeof(*d)) return 0;
    if (ool_tail(h,size)) --count;
    unsigned relays=0;
    for (unsigned i=0; i<count; ++i) {
        if (relay_descriptor(d+i)) {
            if (++relays>1 || callback_receive_ticket(d[i].name)) return 0;
            if (callback_send_ticket(d[i].name)) {
                if (count!=1 || b->body.msgh_descriptor_count!=1 ||
                    d[i].disposition!=MACH_MSG_TYPE_MOVE_SEND) return 0;
            } else if (count<2) return 0;
            continue;
        }
        if (d[i].type != MACH_MSG_PORT_DESCRIPTOR || d[i].pad1 || d[i].pad2 ||
            d[i].disposition != MACH_MSG_TYPE_MOVE_SEND || (!memory_entry(d[i].name) && !file_entry(d[i].name))) return 0;
    }
    return 1;
}

static Wake accept_channel_locked(Port *p, mach_msg_header_t *h, uint32_t size,
                                  uint64_t token, uint32_t senderPid) {
    mach_port_t dest = p->name;
    uint64_t channel = p->channel;
    unsigned wire=size;
    if (wire<sizeof(*h) || h->msgh_size>wire) return (Wake){0};
    size=h->msgh_size;
    unsigned extra=wire-size;
    int memory = channel_memory_valid(h,size);
    int identity = channel_identity_valid(h,size);
    mach_msg_ool_descriptor_t *ool=memory ? ool_tail(h,size) : NULL;
    if (ool ? (!extra || extra>OOL_LIMIT || ool->size!=extra || ool->address || ool->deallocate ||
               ool->copy!=MACH_MSG_VIRTUAL_COPY || ool->pad1) : extra!=0) goto drop;
    if (!channel || p->kind != RECEIVE || p->channelPending || !senderPid ||
        (token && (memory || identity || token != channel)) || size < sizeof(*h) || size > IPC_LIMIT || size % 4 ||
        h->msgh_size != size || (h->msgh_bits && !memory && !identity) ||
        h->msgh_local_port || h->msgh_remote_port || h->msgh_voucher_port) goto drop;
    while (p->name == dest && p->channel == channel &&
           (p->queued >= p->qlimit || p->queued + p->reservations >= MACH_PORT_QLIMIT_MAX))
        pthread_cond_wait(&changed,&lock);
    if (p->name != dest || p->channel != channel ||
        sizeof(Message) + wire > MAX_BUFFER - buffered) goto drop;
    Message *m = calloc(1,sizeof(*m)+wire);
    if (!m) goto drop;
    m->size = size;
    m->extra = extra;
    m->channelReply = token;
    m->senderPid = senderPid;
    memcpy(m->data,h,wire);
    mach_msg_header_t *copy = (void *)m->data;
    if (memory && !import_relay_locked(copy,size)) {
        free(m);
        goto drop;
    }
    if (identity) {
        mach_msg_port_descriptor_t *d = (void *)(m->data+sizeof(mach_msg_base_t));
        mach_port_name_t name;
        if (senderPid > INT32_MAX || senderPid == (uint32_t)getpid() ||
            scion_ipc_channel(channel,CHANNEL_PEER_PID,0) != senderPid ||
            create_locked(&name,(Port){.kind=PID_ONLY,.refs=1,.channel=channel,
                                      .foreignPid=senderPid,.channelPending=CHANNEL_RESERVED})) {
            free(m);
            goto drop;
        }
        ++ipcUsers;
        d->name = name;
        d->pad2 = IDENTITY_MARKER;
    }
    copy->msgh_local_port = dest;
    copy->msgh_bits |= MACH_MSGH_BITS(token ? MACH_MSG_TYPE_PORT_SEND : 0,MACH_MSG_TYPE_PORT_SEND);
    buffered += sizeof(*m)+wire;
    return enqueue_locked(p,m);
drop:
    if (token && token == channel) scion_ipc_channel(token,CHANNEL_CLOSE_SEND,0);
    if (memory) memory_message(h,size,MEMORY_DISCARD);
    return (Wake){0};
}
