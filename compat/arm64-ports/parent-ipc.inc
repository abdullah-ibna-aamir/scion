/* A host grant maps exactly one parent's PID-qualified check-in into a
 * direct Mach-O child's bootstrap namespace. Both peers construct their
 * own headers. A parent may grant named memory in a send-once response.
 * Local names, contexts, kernel capabilities and trailers are never copied. */
enum { IPC_LIMIT = 65536 };
_Static_assert(sizeof(mach_msg_header_t) == 24, "inline wire header");
extern int scion_ipc_publish(const char *,uint32_t) __attribute__((weak_import));
extern void scion_ipc_unpublish(uint32_t) __attribute__((weak_import));
extern int scion_ipc_lookup(const char *,uint64_t *) __attribute__((weak_import));
extern int scion_ipc_send(uint64_t,const void *,uint32_t,uint32_t) __attribute__((weak_import));
extern int scion_ipc_receive(uint32_t *,void *,uint32_t,uint64_t *,uint32_t) __attribute__((weak_import));
extern int scion_ipc_receive_from(uint32_t *,void *,uint32_t,uint64_t *,uint32_t,uint32_t *)
    __attribute__((weak_import));
extern int scion_ipc_live(uint64_t) __attribute__((weak_import));

static unsigned ipcUsers;
static int relay_ticket(uint64_t);
static int grant_relay_locked(Port *,mach_msg_header_t *,unsigned,unsigned);
static int ipcStarted;
static pthread_cond_t ipcReady = PTHREAD_COND_INITIALIZER;
static void *ipc_worker(void *unused);

static int have_transport(void) {
    return scion_ipc_publish && scion_ipc_unpublish && scion_ipc_lookup && scion_ipc_send &&
           scion_ipc_receive && scion_ipc_live && scion_ipc_close;
}

static int start_ipc_locked(void) {
    if (!ipcStarted) {
        pthread_t worker;
        if (pthread_create(&worker, NULL, ipc_worker, NULL)) return 0;
        pthread_detach(worker);
        ipcStarted = 1;
    }
    pthread_cond_signal(&ipcReady);
    return 1;
}

static void export_ipc_locked(const char *service, Port *p) {
    if (!have_transport() || scion_ipc_publish(service,p->name)) return;
    if (!start_ipc_locked()) { scion_ipc_unpublish(p->name); return; }
    p->published = 1;
    ++ipcUsers;
}
static void unexport_ipc_locked(Port *p) {
    if (!p->published) return;
    scion_ipc_unpublish(p->name);
    p->published = 0;
    --ipcUsers;
    pthread_cond_broadcast(&changed);
}

static int remote_lookup_locked(const char *service, mach_port_t *out) {
    if (!have_transport()) return BOOTSTRAP_UNKNOWN_SERVICE;
    uint64_t token = 0;
    int rc = scion_ipc_lookup(service, &token);
    if (rc || !token) return rc == -24 ? BOOTSTRAP_NO_MEMORY : BOOTSTRAP_UNKNOWN_SERVICE;
    for (size_t i=0; i<COUNT; ++i) {
        Port *p = &ports[i];
        if (p->kind != REMOTE || p->remote != token) continue;
        /* One host lease per local send name, independently of user refs. */
        scion_ipc_close(token);
        if (p->refs == MAX_REFS) return KERN_UREFS_OVERFLOW;
        ++p->refs;
        *out = p->name;
        return KERN_SUCCESS;
    }
    if (!start_ipc_locked() || create_locked(out,(Port){.kind=REMOTE,.remote=token,.refs=1})) {
        scion_ipc_close(token);
        return BOOTSTRAP_NO_MEMORY;
    }
    ++ipcUsers;
    return KERN_SUCCESS;
}

static void abandon_remote_reply(uint64_t token) {
    mach_msg_header_t notice = {.msgh_size=sizeof(notice),.msgh_id=MACH_NOTIFY_SEND_ONCE};
    if (scion_ipc_send(token,&notice,sizeof(notice),0)) scion_ipc_close(token);
}
static Wake finish_reply_locked(Port *receiver, int abandoned) {
    if (receiver->holdsGrant) scion_ipc_close(receiver->awaiting);
    receiver->holdsGrant = 0;
    receiver->awaiting = 0;
    --ipcUsers;
    return notify_locked(&receiver->pending,abandoned ? MACH_NOTIFY_SEND_ONCE : 0,0);
}
static void detach_ipc_locked(Port *p) {
    unexport_ipc_locked(p);
    if (p->awaiting) finish_reply_locked(p,0);
    if (!p->remote) return;
    --ipcUsers;
    if (p->kind == REMOTE_ONCE) {
        abandon_remote_reply(p->remote);
        return;
    }
    /* A MOVE_SEND request can consume the final client reference before
     * its reply arrives. Keep the lease for the outstanding reply only. */
    for (size_t i=0; i<COUNT; ++i) {
        Port *receiver = &ports[i];
        if (receiver->awaiting == p->remote && !receiver->holdsGrant) {
            receiver->holdsGrant = 1;
            return;
        }
    }
    scion_ipc_close(p->remote);
}

/* A direct child can receive a single unguarded receive right on its
 * parent-issued reply. Stage the entire existing queue without releasing
 * any local right. The host commits all ordinary and queued sections in
 * the same operation. No child-authored descriptor reaches this path. */
static int send_grants_locked(uint64_t reply, mach_msg_header_t *body,unsigned size) {
    mach_msg_base_t *base=(void *)body;
    mach_msg_port_descriptor_t *d=(void *)(base+1), *move=NULL;
    unsigned count=base->body.msgh_descriptor_count;
    if (count>64 || count>(size-sizeof(*base))/sizeof(*d)) return -45;
    for (unsigned i=0;i<count;++i) {
        if (d[i].type!=MACH_MSG_PORT_DESCRIPTOR) return -45;
        if (d[i].disposition==MACH_MSG_TYPE_MOVE_RECEIVE) {
            if (move) return -45;
            move=&d[i];
        }
    }
    if (!move) return scion_ipc_send(reply,body,size,0);
    if (!scion_ipc_channel) return -45;
    Port *p=lookup(move->name), *reverse=NULL;
    if (!p || p->kind!=RECEIVE || !p->refs || !p->qlimit ||
        p->flags&(MPO_CONTEXT_AS_GUARD|MPO_IMMOVABLE_RECEIVE|MPO_STRICT) ||
        p->channel || p->published || p->registrations || p->set || p->awaiting ||
        p->reservations || p->inFlight || p->noSenders || p->wake || p->dispatchWake) return -22;
    if (p->queued>8) return -45;
    for (Message *m=p->head;m;m=m->next) {
        if (m->reply || m->channelReply || m->localOnce || m->extra || m->size>IPC_LIMIT ||
            m->senderPid!=(uint32_t)getpid()) return -45;
        if (!m->localReply) continue;
        if (m!=p->head || MACH_MSGH_BITS_IS_COMPLEX(((mach_msg_header_t *)m->data)->msgh_bits))
            return -45;
        reverse=lookup(m->localReply);
        if (!reverse || reverse==p || reverse->kind!=RECEIVE || !reverse->inFlight ||
            reverse->channel || reverse->awaiting || reverse->published || reverse->registrations)
            return -22;
    }
    int64_t token=scion_ipc_channel(reply,5,reverse ? reverse->name : 0);
    if (token<=0) return -45;
    int rc=0;
    for (Message *m=p->head;m;m=m->next) {
        mach_msg_header_t *h=(void *)m->data, saved=*h;
        *h=(mach_msg_header_t){.msgh_bits=saved.msgh_bits&MACH_MSGH_BITS_COMPLEX,
                               .msgh_size=m->size,.msgh_id=saved.msgh_id};
        rc=scion_ipc_send(token,h,m->size,m->localReply);
        *h=saved;
        if (rc) break;
    }
    *move=(mach_msg_port_descriptor_t){.name=p->qlimit,.disposition=MACH_MSG_TYPE_MOVE_RECEIVE};
    if (!rc) rc=scion_ipc_send(reply,body,size,0);
    if (rc) { scion_ipc_channel(token,6,0); return rc==-35 ? -45 : rc; }
    if (reverse) {
        /* The queued handshake already owns one in-flight send right. */
        reverse->channel=token;
        reverse->channelSender=1;
        ++ipcUsers;
    }
    while (p->head) {
        Message *m=p->head;
        p->head=m->next;
        buffered-=sizeof(*m)+m->size;
        free(m);
    }
    *p=(Port){.kind=REMOTE,.name=p->name,.remote=token,.channel=token,
              .refs=p->refs,.death=p->death};
    ++ipcUsers;
    pthread_cond_broadcast(&changed);
    return 0;
}

/* The host reserves at most one in-flight transaction per granted link.
 * Waits release the guest table lock. A close or slot reuse during the
 * wait must never grant access to the successor's channel. */
static int send_remote_locked(Port *endpoint, const mach_msg_header_t *h, uint32_t size,
                              mach_msg_type_name_t disp, uint64_t deadline) {
    if (size > IPC_LIMIT) return MACH_SEND_TOO_LARGE;
    if (h->msgh_bits & ~(MACH_MSGH_BITS_LOCAL_MASK | MACH_MSGH_BITS_REMOTE_MASK | MACH_MSGH_BITS_COMPLEX))
        return MACH_SEND_INVALID_HEADER;
    int once = endpoint->kind == REMOTE_ONCE;
    if (once ? disp != MACH_MSG_TYPE_MOVE_SEND_ONCE :
               (disp != MACH_MSG_TYPE_COPY_SEND && disp != MACH_MSG_TYPE_MOVE_SEND))
        return MACH_SEND_INVALID_RIGHT;
    mach_port_t reply = h->msgh_local_port;
    unsigned local = MACH_MSGH_BITS_LOCAL(h->msgh_bits);
    int handshake=reply && relay_ticket(endpoint->channel) && local==MACH_MSG_TYPE_MAKE_SEND &&
                  !MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits);
    if (!handshake && (reply ? (once || endpoint->channel || local != MACH_MSG_TYPE_MAKE_SEND_ONCE) : local != 0))
        return MACH_SEND_INVALID_REPLY;
    unsigned extra=0;
    int validation=ool_size(h,size,&extra);
    if (validation) return validation;
    if (extra && !endpoint->channel) return MACH_SEND_INVALID_TYPE;
    mach_msg_header_t *body = malloc(size+extra);
    if (!body) return MACH_SEND_NO_BUFFER;
    memcpy(body,h,size);
    *body = (mach_msg_header_t){.msgh_id=h->msgh_id,.msgh_size=size,
                                .msgh_bits=h->msgh_bits & MACH_MSGH_BITS_COMPLEX};
    validation=snapshot_ool(body,size,extra);
    if (validation) { free(body); return validation; }
    uint64_t token = endpoint->remote;
    mach_port_t dest = endpoint->name;
    int result;
    for (;;) {
        if (endpoint->name != dest || endpoint->remote != token) { result = MACH_SEND_INVALID_DEST; break; }
        Port *receiver = reply ? lookup(reply) : NULL;
        if (reply && (!receiver || receiver->kind != RECEIVE || receiver->channel ||
                      receiver->published || receiver->awaiting)) {
            result = MACH_SEND_INVALID_REPLY;
            break;
        }
        if (handshake && (receiver->inFlight || receiver->relayRoute ||
            receiver->flags&(MPO_CONTEXT_AS_GUARD|MPO_IMMOVABLE_RECEIVE|MPO_STRICT))) {
            result=MACH_SEND_INVALID_REPLY;
            break;
        }
        Message *pending = receiver && !handshake ? reserve_locked(receiver) : NULL;
        if (receiver && !handshake && !pending) { result = MACH_SEND_NO_BUFFER; break; }
        int rc = once && body->msgh_bits==MACH_MSGH_BITS_COMPLEX ?
                 send_grants_locked(token,body,size) :
                 endpoint->channel && body->msgh_bits==MACH_MSGH_BITS_COMPLEX ?
                 grant_relay_locked(endpoint,body,size,extra) : scion_ipc_send(token,body,size+extra,reply);
        if (!rc) {
            if (handshake) {
                receiver->channel=token;
                receiver->channelSender=1;
                ++receiver->inFlight;
                ++receiver->makes;
                ++ipcUsers;
            } else if (receiver) {
                receiver->awaiting = token;
                receiver->pending = pending;
                ++ipcUsers;
            }
            if (once) {
                *endpoint = (Port){0};
                --ipcUsers;
            } else if (disp == MACH_MSG_TYPE_MOVE_SEND && !--endpoint->refs) {
                remove_receive(endpoint);
            }
            result = MACH_MSG_SUCCESS;
            break;
        }
        if (pending) notify_locked(&pending,0,0);
        if (rc == -2) {
            remove_receive(endpoint);
            result = MACH_SEND_INVALID_DEST;
            break;
        }
        if (rc != -35) {
            result = rc == -40 ? MACH_SEND_TOO_LARGE : rc == -45 ? MACH_SEND_INVALID_TYPE :
                     rc == -22 ? MACH_SEND_INVALID_RIGHT : MACH_SEND_NO_BUFFER;
            break;
        }
        uint64_t now = mach_absolute_time();
        if (now >= deadline) { result = MACH_SEND_TIMED_OUT; break; }
        uint64_t retry = now + 5000000;
        wait_for_change(retry < deadline ? retry : deadline);
    }
    free(body);
    return result;
}

#include "channel.inc"

static Wake accept_ipc_locked(mach_port_t dest, mach_msg_header_t *h,
                              uint32_t size, uint64_t reply, uint32_t senderPid) {
    Port *p = lookup(dest);
    if (p && p->kind==RECEIVE && p->channel)
        return accept_channel_locked(p,h,size,reply,senderPid);
    /* Only the verified host response path can import queued memory
     * references. It has already replaced every descriptor with a new local
     * name. Release all of them if the receiver closed in the meantime. */
    int memory = size >= sizeof(mach_msg_base_t) && h->msgh_bits == MACH_MSGH_BITS_COMPLEX &&
                 senderPid && scion_ipc_receive_from;
    if (memory && reply) {
        int error=import_channel_locked(h,size,reply);
        reply=0;
        if (error) {
            memory_message(h,size,MEMORY_DISCARD);
            return p && p->awaiting ? finish_reply_locked(p,1) : (Wake){0};
        }
    }
    if (!p || p->kind != RECEIVE || (!p->published && !p->awaiting) || (reply && !p->published) ||
        size < sizeof(*h) || size > IPC_LIMIT || size % 4 || h->msgh_size != size ||
        (h->msgh_bits && (!memory || !p->awaiting)) ||
        h->msgh_local_port || h->msgh_remote_port || h->msgh_voucher_port) {
        /* A channel may have been destroyed between transport receive
         * and locking this table. Drop its handshake send right directly.
         * Only an actual send-once token gets an abandonment message. */
        if (reply && (!scion_ipc_channel || scion_ipc_channel(reply,3,0)))
            abandon_remote_reply(reply);
        if (memory) memory_message(h,size,MEMORY_DISCARD);
        return (Wake){0};
    }
    int response = !!p->awaiting;
    if (!response) {
        while (p->name == dest && p->published &&
               (p->queued >= p->qlimit || p->queued + p->reservations >= MACH_PORT_QLIMIT_MAX))
            pthread_cond_wait(&changed,&lock);
        if (p->name != dest || !p->published) {
            if (reply) abandon_remote_reply(reply);
            return (Wake){0};
        }
    }
    Message *m = sizeof(*m) + size <= MAX_BUFFER - buffered ? malloc(sizeof(*m)+size) : NULL;
    if (!m) {
        if (reply) abandon_remote_reply(reply);
        if (memory) memory_message(h,size,MEMORY_DISCARD);
        return response ? finish_reply_locked(p,1) : (Wake){0};
    }
    if (response) finish_reply_locked(p,0);
    m->next = NULL;
    m->size = size;
    m->extra = 0;
    m->reply = reply;
    m->channelReply = 0;
    m->senderPid = senderPid;
    m->localReply = 0;
    m->localOnce = NULL;
    memcpy(m->data,h,size);
    mach_msg_header_t *copy = (void *)m->data;
    copy->msgh_local_port = dest;
    copy->msgh_bits = MACH_MSGH_BITS(reply ? MACH_MSG_TYPE_PORT_SEND_ONCE : 0,
                                    response ? MACH_MSG_TYPE_PORT_SEND_ONCE : MACH_MSG_TYPE_PORT_SEND);
    if (memory) copy->msgh_bits |= MACH_MSGH_BITS_COMPLEX;
    buffered += sizeof(*m) + size;
    return enqueue_locked(p,m);
}

static void *ipc_worker(void *unused) {
    (void)unused;
    static _Alignas(8) uint8_t bytes[IPC_LIMIT+OOL_LIMIT];
    for (;;) {
        pthread_mutex_lock(&lock);
        while (!ipcUsers) pthread_cond_wait(&ipcReady,&lock);
        pthread_mutex_unlock(&lock);
        uint32_t dest = 0, senderPid = 0;
        uint64_t reply = 0;
        int n = scion_ipc_receive_from ?
            scion_ipc_receive_from(&dest,bytes,sizeof(bytes),&reply,250,&senderPid) :
            scion_ipc_receive(&dest,bytes,sizeof(bytes),&reply,250);
        if (n > 0) {
            pthread_mutex_lock(&lock);
            Wake wake = accept_ipc_locked(dest,(void *)bytes,(uint32_t)n,reply,senderPid);
            pthread_mutex_unlock(&lock);
            signal_observers(wake);
        }
        /* Check the original host grant, never a PID or a reused name. */
        pthread_mutex_lock(&lock);
        for (size_t i=0; i<COUNT; ++i) {
            Port *p = &ports[i];
            if (p->channel) check_channel_locked(p);
            else if (p->remote && !scion_ipc_live(p->remote)) remove_receive(p);
            else if (p->awaiting && !scion_ipc_live(p->awaiting)) {
                Wake abandoned = finish_reply_locked(p,1);
                pthread_mutex_unlock(&lock);
                signal_observers(abandoned);
                pthread_mutex_lock(&lock);
            }
        }
        pthread_mutex_unlock(&lock);
        if (n < 0) usleep(10000);
    }
}
