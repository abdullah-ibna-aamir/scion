/* The host assigns a ticket only on a direct parent link. This marker
 * never enters a public send, guest receive or ordinary local queue. */
static int callback_send_ticket(uint64_t n) { return n>0x42000000 && n<=0x42000400; }
static int callback_receive_ticket(uint64_t n) { return n>0x41000000 && n<=0x41000040; }
static int relay_ticket(uint64_t n) {
    return (n>0x40000000 && n<=0x40000080) || callback_send_ticket(n) || callback_receive_ticket(n);
}
static int relay_descriptor(const mach_msg_port_descriptor_t *d) {
    return !d->type && !d->pad1 && d->pad2==RELAY_MARKER && relay_ticket(d->name) &&
        (d->disposition==MACH_MSG_TYPE_MOVE_RECEIVE || d->disposition==MACH_MSG_TYPE_MOVE_SEND);
}
static int import_relay_locked(mach_msg_header_t *h,unsigned size) {
    mach_msg_base_t *base=(void *)h;
    mach_msg_port_descriptor_t *d=(void *)(base+1);
    unsigned n=base->body.msgh_descriptor_count-(ool_tail(h,size)!=NULL);
    for (unsigned i=0;i<n;++i) {
        if (!relay_descriptor(&d[i])) continue;
        uint64_t ticket=d[i].name;
        int send=d[i].disposition==MACH_MSG_TYPE_MOVE_SEND;
        for (size_t j=0;j<COUNT;++j) if (ports[j].channel==ticket) return 0;
        Port p={.channel=ticket,.channelPending=CHANNEL_RESERVED};
        if (send) { p.kind=REMOTE; p.remote=ticket; p.refs=1; }
        else {
            p.kind=RECEIVE;
            p.qlimit=MACH_PORT_QLIMIT_MAX;
            p.channelSender=p.inFlight=1;
        }
        mach_port_t name=0;
        if (create_locked(&name,p)) return 0;
        ++ipcUsers;
        d[i].name=name;
        return 1;
    }
    return 1;
}
static int grant_relay_locked(Port *endpoint,mach_msg_header_t *body,unsigned size,unsigned extra) {
    mach_msg_base_t *b=(void *)body;
    mach_msg_port_descriptor_t *d=(void *)(b+1), *r=NULL;
    unsigned n=b->body.msgh_descriptor_count;
    if (n>64 || n>(size-sizeof(*b))/sizeof(*d)) return -45;
    if (ool_tail(body,size)) --n;
    for (unsigned i=0;i<n;++i) {
        if (d[i].type || d[i].pad2==RELAY_MARKER) return -45;
        if ((d[i].name>>28)!=5) continue;
        if (r || d[i].pad1 || d[i].pad2) return -45;
        r=&d[i];
    }
    if (!r) return scion_ipc_send(endpoint->remote,body,size+extra,0);
    int callback=n==1 && !extra && r->disposition==MACH_MSG_TYPE_MOVE_SEND;
    if ((!callback && n<2) || (relay_ticket(endpoint->channel) &&
        (callback || !callback_send_ticket(endpoint->channel))) || !endpoint->channel) return -45;
    for (unsigned i=0;i<n;++i)
        if (&d[i]!=r && !memory_entry(d[i].name)) return -22;
    Port *p=lookup(r->name);
    int send=r->disposition==MACH_MSG_TYPE_MOVE_SEND;
    if (!send && r->disposition!=MACH_MSG_TYPE_MOVE_RECEIVE) return -45;
    int sendOnly=p && p->kind==REMOTE && p->relayRoute && !p->remote && !p->channel;
    if (!p || (!sendOnly && p->kind!=RECEIVE) || !p->qlimit || p->queued || p->head || p->context ||
        p->flags&(MPO_CONTEXT_AS_GUARD|MPO_IMMOVABLE_RECEIVE|MPO_STRICT) ||
        p->channel || p->published || p->registrations || p->set || p->awaiting || p->death ||
        p->reservations || p->noSenders || p->wake || p->dispatchWake) return -22;
    int second=p->relayRoute!=0;
    if (second) {
        if (callback || p->relayRoute==endpoint->channel || sendOnly!=send ||
            (send ? (p->refs!=1 || p->inFlight) : (p->refs || p->inFlight!=1))) return -22;
    } else if (p->refs!=1 || p->inFlight) return -22;
    // Retry can release the mutex. Restore the private descriptor and
    // revalidate the source, destination and both rights on every attempt.
    r->pad2=RELAY_MARKER;
    int rc=scion_ipc_send(endpoint->remote,body,size+extra,0);
    r->pad2=0;
    if (callback) {
        // A positive callback token binds the original receive right.
        // No name chosen by another guest ever becomes a local port.
        if (rc<=0 || !callback_receive_ticket((unsigned)rc)) return rc<0 ? rc : -45;
        --p->refs;
        p->channel=(unsigned)rc;
        p->channelSender=1;
        ++p->inFlight;
        ++ipcUsers;
        return 0;
    }
    if (rc) return rc;
    if (second) {
        *p=(Port){0};
        pthread_cond_broadcast(&changed);
    } else if (send) {
        p->refs=0;
        p->inFlight=1;
        p->relayRoute=endpoint->channel;
    } else {
        // The parent retains only a send right for the second leg.
        // There is no local receive queue or peer destination yet.
        *p=(Port){.kind=REMOTE,.name=p->name,.refs=1,.qlimit=p->qlimit,.relayRoute=endpoint->channel};
    }
    return 0;
}
