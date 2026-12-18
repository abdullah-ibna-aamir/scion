/* Same-process guest rights, reference counts, invalid calls and reuse. */
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/semaphore.h>
#include <mach/sync_policy.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/event.h>
#include <sys/socket.h>
#include <errno.h>
extern mach_port_t bootstrap_port;
extern kern_return_t bootstrap_look_up(mach_port_t, const char *, mach_port_t *);
extern kern_return_t bootstrap_check_in(mach_port_t, const char *, mach_port_t *);
extern const char *bootstrap_strerror(kern_return_t);

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

static mach_msg_return_t signal_port(mach_port_t port, mach_msg_id_t id, mach_msg_timeout_t ms) {
    mach_msg_header_t msg = {.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0),
                             .msgh_remote_port = port, .msgh_id = id, .msgh_size = sizeof(msg)};
    int rc = mach_msg(&msg, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(msg), 0, 0, ms, 0);
    if (rc == MACH_SEND_TIMED_OUT) mach_msg_destroy(&msg);
    return rc;
}

typedef struct { mach_port_t port; int mode, rc; } Operation;
static int wake_pump(mach_port_t port, int id) {
    mach_msg_header_t msg = {.msgh_size=sizeof(msg), .msgh_remote_port=port, .msgh_id=id,
                             .msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_MAKE_SEND_ONCE,0)};
    return mach_msg_send(&msg);
}
static void *perform(void *arg) {
    Operation *op = arg;
    mach_msg_empty_rcv_t msg;
    if (op->mode == 4) {
        usleep(10000);
        op->rc = wake_pump(op->port,999);
    } else if (op->mode == 3) {
        usleep(10000);
        op->rc = signal_port(op->port, 888, 1000);
    } else if (op->mode == 1) op->rc = signal_port(op->port, 777, 1000);
    else if (op->mode == 2)
        op->rc = mach_msg(&msg.header, MACH_RCV_MSG|MACH_RCV_LARGE|MACH_RCV_TIMEOUT, 0, 0, op->port, 1000, 0);
    else op->rc = mach_msg(&msg.header, MACH_RCV_MSG|MACH_RCV_TIMEOUT, 0, sizeof(msg), op->port, 1000, 0);
    return NULL;
}

static void *pipe_writer(void *ctx) {
    int fd = *(int *)ctx;
    usleep(16000);
    return write(fd,"abc",3) == 3 ? ctx : NULL;
}

static int check_pipe_pump(void) {
    int kq = kqueue(), pair[2];
    CHECK(kq >= 0 && !pipe(pair));
    struct timespec timeout = {1,0};
    struct kevent64_s c = {.ident=pair[0],.filter=EVFILT_READ,.flags=EV_ADD|EV_ONESHOT,.udata=12345};
    struct kevent64_s out[2];
    CHECK(!kevent64(kq,&c,1,NULL,0,0,NULL));
    CHECK(!kevent64(kq,NULL,0,out,2,KEVENT_FLAG_IMMEDIATE,NULL));
    pthread_t writer;
    CHECK(!pthread_create(&writer,NULL,pipe_writer,&pair[1]));
    uint64_t start = mach_absolute_time();
    CHECK(kevent64(kq,NULL,0,out,2,0,&timeout) == 1);
    CHECK(mach_absolute_time()-start < 900000000);
    CHECK(out[0].filter == EVFILT_READ && (out[0].flags & EV_ONESHOT) && !(out[0].flags & EV_ERROR));
    CHECK(out[0].ident == (uint64_t)pair[0] && out[0].udata == c.udata && out[0].data == 3);
    void *result;
    CHECK(!pthread_join(writer,&result) && result == &pair[1]);
    CHECK(!kevent64(kq,NULL,0,out,2,KEVENT_FLAG_IMMEDIATE,NULL));
    c.flags = EV_ADD|EV_DISABLE|EV_DISPATCH;
    CHECK(!kevent64(kq,&c,1,out,2,KEVENT_FLAG_IMMEDIATE,NULL));
    c.flags = EV_ENABLE;
    CHECK(kevent64(kq,&c,1,out,2,KEVENT_FLAG_IMMEDIATE,NULL) == 1);
    CHECK(!kevent64(kq,NULL,0,out,2,KEVENT_FLAG_IMMEDIATE,NULL));
    char bytes[3];
    CHECK(read(pair[0],bytes,3) == 3 && !memcmp(bytes,"abc",3));
    CHECK(!close(pair[1]));
    CHECK(kevent64(kq,&c,1,out,2,0,&timeout) == 1);
    CHECK((out[0].flags & EV_EOF) && !out[0].data);
    c.flags = EV_DELETE|EV_RECEIPT;
    CHECK(kevent64(kq,&c,1,out,2,0,&timeout) == 1 && (out[0].flags & EV_ERROR) && !out[0].data);
    CHECK(kevent64(kq,&c,1,out,2,0,&timeout) == 1 && (out[0].flags & EV_ERROR) && out[0].data == ENOENT);
    CHECK(!close(pair[0]) && !close(kq));
    puts("KQUEUE PIPE OK: asynchronous read, dispatch rearm, EOF, change receipts");
    return 0;
}

/* Chromium's kqueue message pump registers an inline receive buffer,
 * then waits without resubmitting its watches. Keep the timeout bounded
 * even if an adapter regression drops a cross-thread wake. */
static int check_pump(void) {
    int kq = kqueue();
    CHECK(kq >= 0);
    mach_port_t name = 0;
    CHECK(!mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &name));
    mach_msg_empty_rcv_t buffer = {0};
    struct timespec timeout = {1,0};
    struct kevent64_s c = {.ident=name, .filter=EVFILT_MACHPORT, .flags=EV_ADD,
                           .fflags=MACH_RCV_MSG, .udata=0x1234, .ext={(uintptr_t)&buffer,sizeof(buffer)}};
    struct kevent64_s out[4];
    CHECK(!kevent64(kq,&c,1,NULL,0,0,NULL));
    CHECK(!kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL));
    pthread_t sender;
    Operation op = {.port=name, .mode=4};
    CHECK(!pthread_create(&sender,NULL,perform,&op));
    uint64_t now = mach_absolute_time();
    CHECK(kevent64(kq,NULL,0,out,4,0,&timeout) == 1);
    CHECK(mach_absolute_time()-now < 900000000);
    CHECK(!pthread_join(sender,NULL) && !op.rc);
    CHECK(out[0].filter == EVFILT_MACHPORT && out[0].ident == name && out[0].udata == c.udata);
    CHECK(out[0].fflags == MACH_MSG_SUCCESS && out[0].ext[0] == (uintptr_t)&buffer);
    CHECK(buffer.header.msgh_id == 999 && buffer.header.msgh_local_port == name);
    CHECK(MACH_MSGH_BITS_LOCAL(buffer.header.msgh_bits) == MACH_MSG_TYPE_PORT_SEND_ONCE);
    CHECK(!kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL));
    for (int i=0; i<12; i++) CHECK(!wake_pump(name,i));
    for (int i=0; i<12; i++) {
        CHECK(kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL) == 1);
        CHECK(buffer.header.msgh_id == i);
    }
    CHECK(!kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL));
    struct kevent64_s timer = {.ident=1, .filter=EVFILT_TIMER, .flags=EV_ADD|EV_ONESHOT,
                               .fflags=NOTE_USECONDS|NOTE_LEEWAY, .data=500000, .ext={0,100}};
    CHECK(!kevent64(kq,&timer,1,NULL,0,0,NULL));
    timer.data = 10000;
    now = mach_absolute_time();
    CHECK(!kevent64(kq,&timer,1,NULL,0,0,NULL));
    CHECK(kevent64(kq,NULL,0,out,4,0,&timeout) == 1);
    CHECK(out[0].filter == EVFILT_TIMER && out[0].data == 1 && (out[0].flags & EV_ONESHOT));
    CHECK(mach_absolute_time()-now >= 9000000);
    CHECK(!kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL));
    timer.data = 200000;
    CHECK(!kevent64(kq,&timer,1,NULL,0,0,NULL));
    timer.flags = EV_DELETE;
    CHECK(!kevent64(kq,&timer,1,NULL,0,0,NULL));
    CHECK(kevent64(kq,&timer,1,NULL,0,0,NULL) == -1 && errno == ENOENT);
    struct kevent64_s user = {.ident=42, .filter=EVFILT_USER, .flags=EV_ADD|EV_CLEAR,
                              .fflags=NOTE_TRIGGER|NOTE_FFCOPY|123};
    CHECK(!kevent64(kq,&user,1,NULL,0,0,NULL));
    CHECK(kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL) == 1);
    CHECK(out[0].filter == EVFILT_USER && out[0].fflags == 123 && out[0].ident == 42);
    CHECK(!kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL));
    int pair[2];
    CHECK(!socketpair(AF_UNIX,SOCK_STREAM,0,pair));
    struct kevent64_s sock = {.ident=pair[0],.filter=EVFILT_READ,.flags=EV_ADD|EV_ONESHOT,.udata=555};
    CHECK(!kevent64(kq,&sock,1,NULL,0,0,NULL));
    CHECK(write(pair[1],"ok",2) == 2);
    char seen;
    CHECK(recv(pair[0],&seen,1,MSG_PEEK) == 1 && seen == 'o');
    CHECK(!wake_pump(name,700));
    CHECK(kevent64(kq,NULL,0,out,4,0,&timeout) == 2);
    CHECK(out[0].filter == EVFILT_MACHPORT && buffer.header.msgh_id == 700);
    CHECK(out[1].filter == EVFILT_READ && out[1].udata == 555 && (out[1].flags & EV_ONESHOT));
    CHECK(!kevent64(kq,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL));
    CHECK(!close(pair[0]) && !close(pair[1]));
    CHECK(!close(kq));
    CHECK(!wake_pump(name,444));
    int fresh = kqueue();
    CHECK(fresh >= 0);
    CHECK(!kevent64(fresh,NULL,0,out,4,KEVENT_FLAG_IMMEDIATE,NULL));
    CHECK(kevent64(fresh,&c,1,out,4,KEVENT_FLAG_IMMEDIATE,NULL) == 1 && buffer.header.msgh_id == 444);
    c.flags = EV_DELETE;
    c.fflags = 0;
    CHECK(!kevent64(fresh,&c,1,NULL,0,0,NULL));
    CHECK(!mach_port_destroy(mach_task_self(),name) && !close(fresh));
    puts("KQUEUE OK: cross-thread pump, direct receives, timers, user events, socket, descriptor reuse");
    return 0;
}

static int check_messages(void) {
    mach_port_t task = mach_task_self(), port = 0, set;
    mach_port_options_t options = {.flags=MPO_QLIMIT|MPO_INSERT_SEND_RIGHT, .mpl={.mpl_qlimit=1}};
    CHECK(!mach_port_construct(task, &options, 0, &port));
    mach_msg_empty_rcv_t r = {0};
    mach_msg_option_t poll = MACH_RCV_MSG | MACH_RCV_TIMEOUT | MACH_RCV_INTERRUPT;
    uint64_t start = mach_absolute_time();
    CHECK(mach_msg(&r.header, poll, 0, sizeof(r), port, 10, 0) == MACH_RCV_TIMED_OUT);
    CHECK(mach_absolute_time() - start >= 9000000);
    CHECK(signal_port(task, 1, 0) == MACH_SEND_INVALID_DEST);
    CHECK(signal_port(port, 101, 0) == KERN_SUCCESS);
    CHECK(signal_port(port, 102, 0) == MACH_SEND_TIMED_OUT);
    CHECK(signal_port(port, 103, 10) == MACH_SEND_TIMED_OUT);
    mach_port_urefs_t refs;
    CHECK(!mach_port_get_refs(task,port,MACH_PORT_RIGHT_SEND,&refs) && refs == 1);
    mach_port_seqno_t seq = 0;
    mach_msg_size_t size = 0;
    mach_msg_id_t id = 0;
    mach_msg_trailer_t trailer;
    mach_msg_type_number_t count = sizeof(trailer);
    CHECK(!mach_port_peek(task,port,0,&seq,&size,&id,(char *)&trailer,&count));
    CHECK(id == 101 && size == sizeof(r.header) && count == sizeof(trailer));
    CHECK(mach_msg(&r.header, poll | MACH_RCV_LARGE, 0, 0, port, 0, 0) == MACH_RCV_TOO_LARGE);
    CHECK(!mach_port_allocate(task, MACH_PORT_RIGHT_PORT_SET, &set));
    CHECK(!mach_port_insert_member(task, port, set));
    CHECK(mach_msg(&r.header, poll | MACH_RCV_LARGE | MACH_RCV_LARGE_IDENTITY, 0, sizeof(r.header), set, 0, 0)
           == MACH_RCV_TOO_LARGE);
    CHECK(r.header.msgh_size == sizeof(r.header) && r.header.msgh_local_port == port);
    pthread_t worker;
    Operation op = {.port=port, .mode=1};
    CHECK(!pthread_create(&worker,NULL,perform,&op));
    usleep(10000);
    CHECK(!mach_msg(&r.header,poll,0,sizeof(r),set,0,0));
    CHECK(r.header.msgh_local_port == port && r.header.msgh_id == 101);
    CHECK(r.header.msgh_remote_port == MACH_PORT_NULL && r.trailer.msgh_trailer_size == sizeof(trailer));
    CHECK(!pthread_join(worker,NULL) && !op.rc);
    CHECK(!mach_port_destroy(task, set));
    mach_msg_seqno_trailer_t st;
    mach_msg_type_number_t scount = sizeof(st);
    const mach_msg_option_t with_seq = MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_SEQNO);
    CHECK(!mach_port_peek(task,port,with_seq,&seq,&size,&id,(char *)&st,&scount));
    CHECK(st.msgh_seqno == 1 && seq == 1 && id == 777 && scount == sizeof(st));
    CHECK(mach_msg(&r.header,poll | MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT),
                   0,sizeof(r),port,0,0) == MACH_RCV_INVALID_TRAILER);
    struct { mach_msg_header_t header; mach_msg_seqno_trailer_t trailer; } received;
    CHECK(!mach_msg(&received.header,poll | with_seq,0,sizeof(received),port,0,0));
    CHECK(received.header.msgh_id == 777 && received.trailer.msgh_seqno == seq);
    CHECK(mach_port_peek(task,port,0,&seq,&size,&id,(char *)&trailer,&count) == KERN_FAILURE);
    CHECK(mach_msg(&r.header,poll,0,sizeof(r),port,0,0) == MACH_RCV_TIMED_OUT);
    puts("MESSAGES OK: queue limit, timed waits, peek, port set, blocked sender");
    pthread_t waiters[8];
    Operation ops[8];
    for (int i=0;i<8;i++) {
        ops[i] = (Operation){.port=port, .mode=2};
        CHECK(!pthread_create(&waiters[i], NULL, perform, &ops[i]));
    }
    usleep(10000);
    CHECK(!signal_port(port, 42, 0));
    for (int i=0;i<8;i++) CHECK(!pthread_join(waiters[i],NULL) && ops[i].rc == MACH_RCV_TOO_LARGE);
    CHECK(!mach_msg(&r.header, poll, 0, sizeof(r), port, 0, 0) && r.header.msgh_id == 42);
    op.mode = 0;
    CHECK(!pthread_create(&worker,NULL,perform,&op));
    usleep(10000);
    CHECK(!signal_port(port, 43, 0));
    CHECK(!pthread_join(worker,NULL) && !op.rc);
    CHECK(mach_msg(&r.header,poll,0,sizeof(r),port,0,0) == MACH_RCV_TIMED_OUT);
    CHECK(!pthread_create(&worker,NULL,perform,&op));
    usleep(10000);
    CHECK(!mach_port_destroy(task, port));
    CHECK(!pthread_join(worker,NULL) && (op.rc == MACH_RCV_PORT_DIED || op.rc == MACH_RCV_INVALID_NAME));
    puts("EVENTS OK: manual broadcast, auto reset, port death");

    int kq = kqueue();
    CHECK(kq >= 0);
    struct kevent64_s ch[3] = {{0}}, ready[3];
    struct timespec timeout = {1,0};
    for (int i = 0; i < 3; ++i) {
        CHECK(!mach_port_construct(task,&options,0,&port));
        EV_SET64(&ch[i], port, EVFILT_MACHPORT, EV_ADD, 0, 0, i, 0, 0);
    }
    CHECK(kevent64(-1,ch,3,ready,3,KEVENT_FLAG_IMMEDIATE,NULL) == -1);
    CHECK(!kevent64(kq,ch,3,ready,3,KEVENT_FLAG_IMMEDIATE,NULL));
    op.port = ch[2].ident;
    op.mode = 3;
    CHECK(!pthread_create(&worker,NULL,perform,&op));
    CHECK(kevent64(kq,ch,3,ready,3,0,&timeout) == 1);
    CHECK(ready[0].udata == 2 && ready[0].ident == op.port);
    CHECK(!pthread_join(worker,NULL) && !op.rc);
    CHECK(!signal_port(ch[0].ident, 11, 0));
    CHECK(kevent64(kq,ch,3,ready,3,KEVENT_FLAG_IMMEDIATE,NULL) == 2);
    CHECK(ready[0].udata == 0 && ready[1].udata == 2);
    CHECK(!mach_msg(&r.header,poll,0,sizeof(r),op.port,0,0) && r.header.msgh_id == 888);
    CHECK(!close(kq));
    for (int i=0;i<3;i++) CHECK(!mach_port_destroy(task,ch[i].ident));
    puts("MACHPORT WAIT OK: readiness, timeout, multiple events, data preserved");

    /* Overwrite's distinct receive buffer, body copy and unsupported cases. */
    options.mpl.mpl_qlimit = 2;
    CHECK(!mach_port_construct(task,&options,0,&port));
    typedef struct { mach_msg_header_t header; uint32_t data; } Packet;
    Packet pkt = {.header = {.msgh_remote_port=port, .msgh_size=sizeof(pkt),
                             .msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,0)}, .data = 13};
    struct { Packet packet; mach_msg_trailer_t trailer; } out;
    CHECK(!mach_msg_send(&pkt.header));
    pkt.data = 27;
    CHECK(!mach_msg_overwrite(&pkt.header,MACH_SEND_MSG | poll,sizeof(pkt),sizeof(out),port,0,0,
                              &out.packet.header,0));
    CHECK(pkt.data == 27 && out.packet.data == 13 && out.packet.header.msgh_size == sizeof(pkt));
    out.packet.header.msgh_size = sizeof(out);
    CHECK(!mach_msg_receive(&out.packet.header) && out.packet.data == 27);
    pkt.header.msgh_bits |= MACH_MSGH_BITS_COMPLEX;
    CHECK(mach_msg_send(&pkt.header) == MACH_SEND_INVALID_TYPE);
    CHECK(!mach_port_destroy(task,port));
    puts("INLINE OK: message copy, FIFO, distinct receive buffer, complex message rejected");
    return 0;
}

typedef struct { semaphore_t wait, announce; int rc; } SemWait;
static void *take_token(void *ctx) {
    SemWait *w = ctx;
    w->rc = semaphore_timedwait_signal(w->wait,w->announce,(mach_timespec_t){2,0});
    return NULL;
}
static int check_semaphores(void) {
    mach_port_t task = mach_task_self();
    semaphore_t sem, announce;
    CHECK(semaphore_create(task+1,&sem,SYNC_POLICY_FIFO,0) == KERN_INVALID_TASK);
    CHECK(!semaphore_create(task,&sem,SYNC_POLICY_FIFO,2));
    mach_timespec_t poll = {0,0}, timeout = {0,9000000};
    CHECK(!semaphore_wait(sem) && !semaphore_timedwait(sem,poll));
    CHECK(semaphore_timedwait(sem,poll) == KERN_OPERATION_TIMED_OUT);
    CHECK(semaphore_timedwait(sem,(mach_timespec_t){0,1000000000}) == KERN_INVALID_VALUE);
    uint64_t now = mach_absolute_time();
    CHECK(semaphore_timedwait(sem,timeout) == KERN_OPERATION_TIMED_OUT);
    CHECK(mach_absolute_time()-now >= 8000000);
    CHECK(!semaphore_create(task,&announce,SYNC_POLICY_FIFO,0));
    pthread_t workers[4];
    SemWait states[4];
    for (int i = 0; i < 4; ++i) {
        states[i] = (SemWait){sem,announce,-1};
        CHECK(!pthread_create(&workers[i],NULL,take_token,&states[i]));
        CHECK(!semaphore_timedwait(announce,(mach_timespec_t){1,0}));
    }
    CHECK(!semaphore_signal(sem));
    CHECK(!pthread_join(workers[0],NULL) && !states[0].rc);
    CHECK(!semaphore_signal_all(sem));
    for (int i=1;i<4;i++) CHECK(!pthread_join(workers[i],NULL) && !states[i].rc);
    CHECK(semaphore_timedwait(sem,poll) == KERN_OPERATION_TIMED_OUT);
    CHECK(!pthread_create(&workers[0],NULL,take_token,&states[0]));
    CHECK(!semaphore_timedwait(announce,(mach_timespec_t){1,0}));
    CHECK(!semaphore_destroy(task,sem));
    CHECK(!pthread_join(workers[0],NULL) && states[0].rc == KERN_TERMINATED);
    CHECK(!semaphore_destroy(task,announce));
    puts("SEMAPHORES OK: poll, timeout, signal-and-wait, FIFO, broadcast, destroy");
    return 0;
}

static void *churn(void *token) {
    mach_port_t task = mach_task_self();
    for (int i=0;i<1024;++i) {
        mach_port_t port = 0;
        if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &port) ||
            mach_port_insert_right(task, port, port, MACH_MSG_TYPE_MAKE_SEND) ||
            mach_port_deallocate(task, port) ||
            mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1)) return NULL;
    }
    return token;
}
int main(void) {
    CHECK(!check_pump());
    CHECK(!check_pipe_pump());
    CHECK(!check_semaphores());
    CHECK(!check_messages());
    mach_port_t task = mach_task_self(), port = 0;
    mach_port_options_t o = {.flags=MPO_CONTEXT_AS_GUARD | MPO_STRICT | MPO_QLIMIT | MPO_INSERT_SEND_RIGHT,
                             .mpl={.mpl_qlimit=32}};
    const uint64_t guard = 0x12345678abcdef01ULL;
    CHECK(mach_port_construct(task+1, &o, guard, &port) == KERN_INVALID_TASK);
    CHECK(!mach_port_construct(task, &o, guard, &port) && MACH_PORT_VALID(port));
    mach_port_type_t type = 0;
    CHECK(!mach_port_type(task, port, &type) && type == MACH_PORT_TYPE_SEND_RECEIVE);
    mach_port_urefs_t refs;
    CHECK(!mach_port_get_refs(task, port, MACH_PORT_RIGHT_SEND, &refs) && refs == 1);
    CHECK(!mach_port_mod_refs(task, port, MACH_PORT_RIGHT_SEND, 1));
    CHECK(mach_port_mod_refs(task, port, MACH_PORT_RIGHT_SEND, -3) == KERN_INVALID_VALUE);
    CHECK(mach_port_mod_refs(task, port, MACH_PORT_RIGHT_SEND, INT32_MAX) == KERN_UREFS_OVERFLOW);
    CHECK(!mach_port_get_refs(task, port, MACH_PORT_RIGHT_SEND, &refs) && refs == 2);
    mach_port_status_t status;
    mach_msg_type_number_t count = MACH_PORT_RECEIVE_STATUS_COUNT;
    CHECK(!mach_port_get_attributes(task, port, MACH_PORT_RECEIVE_STATUS, (int *)&status, &count));
    CHECK(status.mps_qlimit == 32 && status.mps_srights && status.mps_mscount == 1);
    CHECK(status.mps_flags & MACH_PORT_STATUS_FLAG_GUARDED);
    int qlimit = 64;
    CHECK(!mach_port_set_attributes(task, port, MACH_PORT_LIMITS_INFO, &qlimit, 1));
    qlimit = 0; count = 1;
    CHECK(!mach_port_get_attributes(task, port, MACH_PORT_LIMITS_INFO, &qlimit, &count) && qlimit == 64);
    CHECK(mach_port_destruct(task, port, -1, guard+1) == KERN_PROTECTION_FAILURE);
    CHECK(mach_port_destroy(task, port) == KERN_PROTECTION_FAILURE);
    CHECK(!mach_port_destruct(task, port, -1, guard));
    CHECK(!mach_port_type(task, port, &type) && type == MACH_PORT_TYPE_DEAD_NAME);
    CHECK(!mach_port_deallocate(task, port));
    CHECK(mach_port_type(task, port, &type) == KERN_INVALID_NAME);
    puts("PORT RIGHTS OK: guard, type, send refs, queue limit, dead name");

    mach_port_t copy, set;
    mach_msg_type_name_t disp;
    CHECK(!mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &port));
    CHECK(!mach_port_insert_right(task, port, port, MACH_MSG_TYPE_MAKE_SEND));
    CHECK(!mach_port_extract_right(task, port, MACH_MSG_TYPE_COPY_SEND, &copy, &disp));
    CHECK(copy == port && disp == MACH_MSG_TYPE_PORT_SEND);
    CHECK(!mach_port_get_refs(task, port, MACH_PORT_RIGHT_SEND, &refs) && refs == 2);
    CHECK(!mach_port_allocate(task, MACH_PORT_RIGHT_PORT_SET, &set));
    CHECK(!mach_port_insert_member(task, port, set));
    CHECK(!mach_port_extract_member(task, port, set));
    CHECK(!mach_port_destroy(task, set));
    CHECK(!mach_port_guard(task, port, guard, 1));
    CHECK(mach_port_unguard(task, port, 0) == KERN_PROTECTION_FAILURE);
    CHECK(!mach_port_unguard(task, port, guard));
    CHECK(!mach_port_destroy(task, port));
    o.flags = 0x400; /* Service ports require launchd. */
    CHECK(mach_port_construct(task,&o,0,&port) == KERN_NOT_SUPPORTED);
    CHECK(bootstrap_look_up(bootstrap_port,"unavailable",&port) == 1102 && port == 0);
    CHECK(bootstrap_check_in(bootstrap_port,"unavailable",&port) == 1102 && port == 0);
    CHECK(!strcmp(bootstrap_strerror(1102), "Unknown service"));
    puts("PORT VALIDATION OK: local transfers, membership, invalid task and absent service");
    pthread_t workers[8];
    int tokens[8];
    for (int i=0;i<8;++i) CHECK(!pthread_create(&workers[i], NULL, churn, &tokens[i]));
    for (int i=0;i<8;++i) {
        void *value = NULL;
        CHECK(!pthread_join(workers[i], &value) && value == &tokens[i]);
    }
    puts("PORTS OK: 8192 lifetimes on 8 threads");
    return 0;
}
