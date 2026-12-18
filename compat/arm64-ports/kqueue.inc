/* Guest kevent64 adapter. Scion's kevent handles real Windows sockets.
 * Local timers and port queues share the ports mutex. A private EVFILT_USER
 * signal wakes an in-progress host wait when a local condition changes. */
#include <limits.h>
#include <stdio.h>
#include <sys/stat.h>
extern uint64_t scion_kqueue_generation(int fd) __attribute__((weak_import));
extern int64_t scion_pipe_readable(int fd) __attribute__((weak_import));

typedef struct Watch {
    struct Watch *next;
    struct kevent64_s ev;
    uint64_t due, period, edge;
    int disabled, triggered, pipe;
} Watch;

typedef struct {
    uint64_t generation;
    Watch *head;
    unsigned waiting, active_index;
    int wake_fd, live;
} GuestKq;

static GuestKq queues[COUNT];
static unsigned waiting_queues;
static GuestKq *active_queues[COUNT];

/* Track distinct queues currently waiting so ordinary Mach sends
 * need not scan the entire descriptor table. Called under the port lock. */
static void begin_wait(GuestKq *q, int fd) {
    q->wake_fd = fd;
    if (q->waiting++) return;
    q->active_index = waiting_queues;
    active_queues[waiting_queues++] = q;
}
static void end_wait(GuestKq *q) {
    if (--q->waiting) return;
    GuestKq *moved = active_queues[--waiting_queues];
    active_queues[q->active_index] = moved;
    moved->active_index = q->active_index;
}

static uint64_t generation(int fd) {
    if (scion_kqueue_generation) return scion_kqueue_generation(fd);
    return kevent(fd,NULL,0,NULL,0,NULL) < 0 ? 0 : 1;
}
static void drop_watch(Watch **link) {
    Watch *w = *link;
    *link = w->next;
    free(w);
}

/* A descriptor can be reused while another dup of its old queue is open.
 * Use the host queue's identity, including for aliases first seen after
 * the original closed. A waiting call pins its slot across the host wait. */
static unsigned queue_slots;
static GuestKq *find_queue(uint64_t token) {
    for (unsigned i=0; i<queue_slots; ++i)
        if (queues[i].generation == token) return &queues[i];
    return NULL;
}
static GuestKq *queue_slot(int fd, uint64_t token) {
    if (!scion_kqueue_generation) return &queues[fd];
    GuestKq *q = find_queue(token);
    if (q) return q;
    for (unsigned i=0; i<queue_slots; ++i)
        if (!queues[i].generation) return &queues[i];

    /* No guest close callback. Reclaim in batches so a queue creation
     * loop cannot accumulate unbounded registrations or scan on each call. */
    if (queue_slots) {
        for (unsigned i=0; i<queue_slots; ++i) queues[i].live = 0;
        for (int i=0; i<COUNT; ++i) {
            uint64_t id = generation(i);
            if (id && (q=find_queue(id))) q->live = 1;
        }
        GuestKq *free_slot = NULL;
        for (unsigned i=0; i<queue_slots; ++i) {
            q = &queues[i];
            if (q->live || q->waiting) continue;
            while (q->head) drop_watch(&q->head);
            q->generation = 0;
            free_slot = q;
        }
        if (free_slot) return free_slot;
    }
    if (queue_slots == COUNT) return NULL;
    unsigned first = queue_slots;
    queue_slots += COUNT - queue_slots < 64 ? COUNT - queue_slots : 64;
    return &queues[first];
}
static Watch **find_watch(GuestKq *q, uint64_t id, int filter) {
    Watch **link = &q->head;
    while (*link && ((*link)->ev.ident != id || (*link)->ev.filter != filter)) link = &(*link)->next;
    return link;
}
static void wake_queue(GuestKq *q, int fd) {
    if (!q->waiting) return;
    int saved = errno;
    if (scion_kqueue_generation && generation(fd) != q->generation) {
        /* The last waiter could have closed its alias while an earlier
         * caller was still waiting through another descriptor. */
        for (fd=0; fd<COUNT && generation(fd)!=q->generation; ++fd) {}
        if (fd == COUNT) { errno = saved; return; }
        q->wake_fd = fd;
    }
    struct kevent trigger = {.filter=EVFILT_USER, .ident=UINTPTR_MAX, .fflags=NOTE_TRIGGER};
    kevent(fd,&trigger,1,NULL,0,NULL);
    errno = saved;
}
static void kq_notify(mach_port_name_t name, mach_port_name_t set) {
    for (unsigned i=0; i<waiting_queues; i++) {
        GuestKq *q = active_queues[i];
        if (*find_watch(q,name,EVFILT_MACHPORT) ||
            (set && *find_watch(q,set,EVFILT_MACHPORT))) wake_queue(q,q->wake_fd);
    }
}

static int apply_watch(int fd, GuestKq *q, struct kevent64_s c) {
    Watch **link = find_watch(q,c.ident,c.filter);
    Watch *w = *link;
    uint64_t period = 0;
    int pipe = 0;
    const int add = c.flags & EV_ADD, remove = c.flags & EV_DELETE;
    if (c.flags & ~(EV_ADD|EV_DELETE|EV_ENABLE|EV_DISABLE|EV_ONESHOT|EV_CLEAR|EV_DISPATCH|EV_RECEIPT))
        return ENOTSUP;
    if (!add && !w) return ENOENT;
    if (c.filter == EVFILT_MACHPORT) {
        if (c.ident > UINT32_MAX) return EINVAL;
        if (!remove) {
            Port *p = lookup((mach_port_name_t)c.ident);
            if (!p || (p->kind != RECEIVE && p->kind != SET)) return ENOENT;
            if (c.fflags && (!(c.fflags & MACH_RCV_MSG) || !trailer_size(c.fflags) ||
                (c.fflags & ~(MACH_RCV_MSG|MACH_RCV_LARGE|MACH_RCV_LARGE_IDENTITY|
                              MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_SEQNO))))) return ENOTSUP;
            if ((c.fflags & MACH_RCV_MSG) && (c.ext[1] > UINT32_MAX || (!c.ext[0] && c.ext[1]))) return EINVAL;
        }
    } else if (c.filter == EVFILT_TIMER) {
        if (c.fflags & ~(NOTE_USECONDS|NOTE_NSECONDS|NOTE_SECONDS|NOTE_LEEWAY)) return ENOTSUP;
        uint64_t scale;
        switch (c.fflags & ~NOTE_LEEWAY) {
        case NOTE_SECONDS: scale = 1000000000; break;
        case NOTE_USECONDS: scale = 1000; break;
        case NOTE_NSECONDS: scale = 1; break;
        case 0: scale = 1000000; break;
        default: return EINVAL;
        }
        if (c.data > 0 && (uint64_t)c.data > INT64_MAX / scale) return EINVAL;
        period = c.data > 0 ? scale*(uint64_t)c.data : 0;
    } else if (c.filter == EVFILT_READ || c.filter == EVFILT_WRITE) {
        if (c.ident > INT_MAX || c.fflags) return ENOTSUP;
        if (add && c.filter == EVFILT_READ && scion_pipe_readable) {
            struct stat st;
            pipe = !fstat((int)c.ident,&st) && S_ISFIFO(st.st_mode);
        } else if (w) pipe = w->pipe;
        if (!pipe) {
            struct kevent change = {.ident=c.ident, .filter=c.filter, .flags=c.flags & ~EV_RECEIPT,
                                    .data=c.data, .udata=(void *)c.udata};
            if (kevent(fd,&change,1,NULL,0,NULL) < 0) return errno;
        }
    } else if (c.filter != EVFILT_USER) return ENOTSUP;
    if (remove) {
        if (!w) return ENOENT;
        drop_watch(link);
        return 0;
    }
    if (!w) {
        w = calloc(1,sizeof(*w));
        if (!w) return ENOMEM;
        *link = w;
    }
    if (add) {
        w->ev = c;
        w->ev.flags &= EV_ONESHOT | EV_CLEAR | EV_DISPATCH;
        w->disabled = 0;
        w->triggered = 0;
        w->edge = 0;
        w->pipe = pipe;
        if (c.filter == EVFILT_TIMER) {
            w->period = period;
            w->due = mach_absolute_time() + period;
        }
        if (c.filter == EVFILT_USER) w->ev.fflags = 0;
    }
    if (c.flags & EV_ENABLE) w->disabled = 0;
    if (c.flags & EV_DISABLE) w->disabled = 1;
    if (c.filter == EVFILT_USER) {
        uint32_t value = c.fflags & NOTE_FFLAGSMASK;
        switch (c.fflags & NOTE_FFCTRLMASK) {
        case NOTE_FFAND: w->ev.fflags &= value; break;
        case NOTE_FFOR: w->ev.fflags |= value; break;
        case NOTE_FFCOPY: w->ev.fflags = value; break;
        }
        if (c.fflags & NOTE_TRIGGER) w->triggered = 1;
    }
    return 0;
}
static void delivered(Watch **link) {
    Watch *w = *link;
    if (w->ev.flags & EV_ONESHOT) drop_watch(link);
    else if (w->ev.flags & EV_DISPATCH) w->disabled = 1;
}
static int local_events(GuestKq *q, struct kevent64_s *out, int capacity, uint64_t *deadline,
                        uint64_t pipe_delay) {
    int n = 0;
    uint64_t now = mach_absolute_time();
    for (Watch **link=&q->head; *link && n<capacity;) {
        Watch *w = *link;
        struct kevent64_s e = w->ev;
        int emit = 0;
        if (!w->disabled && e.filter == EVFILT_MACHPORT) {
            Port *p = lookup((mach_port_name_t)e.ident);
            if (!p || (p->kind != RECEIVE && p->kind != SET)) {
                drop_watch(link);
                continue;
            }
            Port *member = ready(p);
            if (member) {
                e.data = member->name;
                if (e.fflags & MACH_RCV_MSG) {
                    unsigned size = member->head->size;
                    unsigned ts = trailer_size(e.fflags);
                    e.fflags = deliver_locked(member,(mach_msg_header_t *)e.ext[0],
                                              (mach_msg_size_t)e.ext[1],e.fflags,ts);
                    e.ext[1] = e.fflags ? size : size + ts;
                }
                uint64_t edge = ((uint64_t)member->name << 32) | (member->sequence + member->queued);
                emit = !(e.flags & EV_CLEAR) || (w->ev.fflags & MACH_RCV_MSG) || w->edge != edge;
                w->edge = edge;
            }
        } else if (!w->disabled && w->pipe) {
            int64_t bytes = scion_pipe_readable((int)e.ident);
            if (bytes == -EBADF) {
                drop_watch(link);
                continue;
            }
            if (bytes == -EPIPE) {
                e.flags |= EV_EOF;
                e.data = 0;
                emit = 1;
            } else if (bytes < 0) {
                e.flags |= EV_ERROR;
                e.data = -bytes;
                emit = 1;
            } else {
                e.data = bytes;
                emit = bytes > 0 && (!(e.flags & EV_CLEAR) || (uint64_t)bytes > w->edge);
                w->edge = bytes;
                /* Windows anonymous pipes are absent from WSAPoll. Only
                 * enabled pipe reads cap the host wait. Back off while idle. */
                if (!emit && now + pipe_delay < *deadline) *deadline = now + pipe_delay;
            }
        } else if (!w->disabled && e.filter == EVFILT_TIMER) {
            if (now >= w->due) {
                e.data = w->period ? 1+(now-w->due)/w->period : 1;
                w->due += w->period ? e.data*w->period : 1;
                emit = 1;
            } else if (w->due < *deadline) *deadline = w->due;
        } else if (!w->disabled && e.filter == EVFILT_USER && w->triggered) {
            if (e.flags & EV_CLEAR) w->triggered = 0;
            emit = 1;
        }
        if (emit) {
            out[n++] = e;
            delivered(link);
            if (e.flags & EV_ONESHOT) continue;
        }
        link = &w->next;
    }
    return n;
}

int kevent64(int kq, const struct kevent64_s *changes, int nchanges,
             struct kevent64_s *events, int nevents, unsigned flags,
             const struct timespec *timeout) {
    if (kq < 0 || kq >= COUNT) { errno = EBADF; return -1; }
    if (nchanges < 0 || nevents < 0 || nchanges > COUNT) { errno = EINVAL; return -1; }
    if ((nchanges && !changes) || (nevents && !events)) { errno = EFAULT; return -1; }
    if (flags & ~(KEVENT_FLAG_IMMEDIATE|KEVENT_FLAG_ERROR_EVENTS)) { errno = ENOTSUP; return -1; }
    uint64_t end = UINT64_MAX;
    if (flags & KEVENT_FLAG_IMMEDIATE) end = 0;
    else if (timeout) {
        if (timeout->tv_sec < 0 || timeout->tv_nsec < 0 || timeout->tv_nsec >= 1000000000) {
            errno = EINVAL;
            return -1;
        }
        uint64_t start = mach_absolute_time() + timeout->tv_nsec;
        if ((uint64_t)timeout->tv_sec > (INT64_MAX - start) / 1000000000) { errno = EINVAL; return -1; }
        end = start + (uint64_t)timeout->tv_sec * 1000000000;
    }
    pthread_mutex_lock(&lock);
    uint64_t token = generation(kq);
    if (!token) { errno = EBADF; RETURN(-1); }
    /* Without the host generation hook an old receive buffer could survive
     * close and descriptor reuse. Restrict that build to single-call waits. */
    if (!scion_kqueue_generation && (!nchanges || !nevents)) { errno = ENOTSUP; RETURN(-1); }
    GuestKq *q = queue_slot(kq,token);
    if (!q) { errno = ENOSPC; RETURN(-1); }
    if (!scion_kqueue_generation || token != q->generation) {
        while (q->head) drop_watch(&q->head);
        struct kevent signal = {.ident=UINTPTR_MAX, .filter=EVFILT_USER, .flags=EV_ADD|EV_CLEAR};
        if (kevent(kq,&signal,1,NULL,0,NULL) < 0) RETURN(-1);
        q->generation = token;
    }
    int n = 0;
    for (int i=0; i<nchanges; ++i) {
        struct kevent64_s c = changes[i];
        int error = apply_watch(kq,q,c);
        if (getenv("SCION_KQUEUE_TRACE")) {
            int saved = errno;
            struct stat st = {0};
            if (c.filter == EVFILT_READ || c.filter == EVFILT_WRITE) fstat((int)c.ident,&st);
            fprintf(stderr,"[scion] kevent64 fd=%d id=%llu mode=%o filter=%d flags=%x fflags=%x error=%d\n",
                    kq,(unsigned long long)c.ident,(unsigned)st.st_mode,c.filter,(unsigned)c.flags,c.fflags,error);
            errno = saved;
        }
        if (error || (c.flags & EV_RECEIPT)) {
            if (n == nevents) {
                if (error) { errno = error; RETURN(-1); }
            } else {
                c.flags |= EV_ERROR;
                c.data = error;
                events[n++] = c;
            }
        }
    }
    if (nchanges) wake_queue(q,kq);
    if (n || !nevents || (flags & KEVENT_FLAG_ERROR_EVENTS)) RETURN(n);

    uint64_t pipe_delay = 2000000;
    for (;;) {
        uint64_t deadline = end;
        n = local_events(q,events,nevents,&deadline,pipe_delay);
        if (pipe_delay < 64000000) pipe_delay *= 2;
        if (n == nevents) RETURN(n);
        if (n) deadline = 0;
        uint64_t now = mach_absolute_time();
        struct timespec delay, *wait = NULL;
        if (deadline != UINT64_MAX) {
            uint64_t ns = now >= deadline ? 0 : deadline-now;
            if (ns > 86400000000000ULL) ns = 86400000000000ULL;
            delay = (struct timespec){(time_t)(ns/1000000000),(long)(ns%1000000000)};
            wait = &delay;
        }
        struct kevent host[32];
        begin_wait(q,kq);
        pthread_mutex_unlock(&lock);
        int available = nevents - n;
        int count = kevent(kq,NULL,0,host,available < 32 ? available : 32,wait);
        int saved = errno;
        pthread_mutex_lock(&lock);
        end_wait(q);
        if (count < 0) { errno = saved; RETURN(-1); }
        if (generation(kq) != token) { errno = EBADF; RETURN(-1); }
        for (int i=0; i<count; ++i) {
            struct kevent h = host[i];
            if (h.filter == EVFILT_USER && h.ident == UINTPTR_MAX) continue;
            Watch **link = find_watch(q,h.ident,h.filter);
            if (!*link) continue;
            events[n++] = (struct kevent64_s){.ident=h.ident,.filter=h.filter,.flags=h.flags|(*link)->ev.flags,
                                              .fflags=h.fflags,.data=h.data,.udata=(uint64_t)h.udata};
            delivered(link);
        }
        if (n) RETURN(n);
        if (mach_absolute_time() >= end) RETURN(local_events(q,events,nevents,&deadline,pipe_delay));
    }
}
