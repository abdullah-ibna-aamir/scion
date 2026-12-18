/* No external services. Both the request and reply deliberately contain
 * misleading audit-shaped bytes in their inline payload. */
#include <mach/mach.h>
#include <mach/mig.h>
#include <mach/notify.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/event.h>
#include <sys/wait.h>
#include <unistd.h>
extern mach_port_t bootstrap_port;
extern uid_t audit_token_to_auid(audit_token_t);
extern uid_t audit_token_to_euid(audit_token_t);
extern gid_t audit_token_to_egid(audit_token_t);
extern uid_t audit_token_to_ruid(audit_token_t);
extern gid_t audit_token_to_rgid(audit_token_t);
extern pid_t audit_token_to_pid(audit_token_t);
extern int audit_token_to_asid(audit_token_t);
extern int audit_token_to_pidversion(audit_token_t);
extern kern_return_t bootstrap_look_up(mach_port_t,const char *,mach_port_t *);
extern kern_return_t bootstrap_check_in(mach_port_t,const char *,mach_port_t *);
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL trailer %d: %s\n",__LINE__,#x); return 1; } } while (0)

enum {
    audit = MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT),
    context = MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_CTX),
    sender = MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_SENDER),
    poll_options = MACH_RCV_MSG | MACH_RCV_TIMEOUT,
    timeout = 3000
};
typedef struct {
    mach_msg_header_t header;
    mach_msg_audit_trailer_t decoy;
    uint32_t value;
} Packet;
typedef struct {
    Packet packet;
    mach_msg_context_trailer_t trailer;
    uint32_t guard;
} Receipt;
static Packet packet(mach_port_t dest, unsigned disp, mach_port_t reply) {
    return (Packet){.header = {.msgh_bits=MACH_MSGH_BITS(disp,reply ? MACH_MSG_TYPE_MAKE_SEND_ONCE : 0),
                   .msgh_size=sizeof(Packet),.msgh_id=808,.msgh_remote_port=dest,.msgh_local_port=reply},
                   .decoy = {.msgh_trailer_size=sizeof(mach_msg_audit_trailer_t)},.value=0xdeadbeef};
}
static int send(Packet *p) {
    return mach_msg(&p->header,MACH_SEND_MSG | MACH_SEND_TIMEOUT,sizeof(*p),0,0,timeout,0);
}
static int receive(mach_port_t dest, Receipt *in, unsigned flags, unsigned bytes) {
    memset(in,0x5a,sizeof(*in));
    return mach_msg(&in->packet.header,poll_options | flags,0,bytes,dest,timeout,0);
}
static int match(const mach_msg_context_trailer_t *t, pid_t expected, unsigned size, unsigned seq) {
    const audit_token_t kernel = KERNEL_AUDIT_TOKEN_VALUE;
    CHECK(t->msgh_trailer_type==MACH_MSG_TRAILER_FORMAT_0 && t->msgh_trailer_size==size);
    CHECK(t->msgh_seqno==seq && expected>0);
    CHECK(t->msgh_sender.val[0]==geteuid() && t->msgh_sender.val[1]==getgid());
    if (size==sizeof(mach_msg_security_trailer_t)) return 0;
    CHECK(memcmp(&t->msgh_audit,&kernel,sizeof(kernel)));
    CHECK(t->msgh_audit.val[0]==UINT32_MAX && t->msgh_audit.val[1]==geteuid());
    CHECK(t->msgh_audit.val[2]==getgid() && t->msgh_audit.val[3]==getuid());
    CHECK(t->msgh_audit.val[4]==getgid() && t->msgh_audit.val[5]==(uint32_t)expected);
    CHECK(!t->msgh_audit.val[6] && !t->msgh_audit.val[7]);
    CHECK(audit_token_to_pid(t->msgh_audit)==expected && audit_token_to_auid(t->msgh_audit)==UINT32_MAX);
    CHECK(audit_token_to_euid(t->msgh_audit)==geteuid() && audit_token_to_egid(t->msgh_audit)==getgid());
    CHECK(audit_token_to_ruid(t->msgh_audit)==getuid() && audit_token_to_rgid(t->msgh_audit)==getgid());
    CHECK(!audit_token_to_asid(t->msgh_audit) && !audit_token_to_pidversion(t->msgh_audit));
    return 0;
}
static int check_local(void) {
    mach_port_t task = mach_task_self(), port, notice, old;
    mach_port_options_t options = {.flags=MPO_INSERT_SEND_RIGHT};
    const mach_port_context_t cookie = 0x1020304005060708ull;
    CHECK(!mach_port_construct(task,&options,cookie,&port));
    Packet out = packet(port,MACH_MSG_TYPE_COPY_SEND,0);
    Receipt in;
    CHECK(mach_msg(&out.header,MACH_SEND_MSG | MACH_SEND_TRAILER,sizeof(out),0,0,0,0)
          == MACH_SEND_INVALID_TRAILER);
    CHECK(!send(&out));
    CHECK(receive(port,&in,MACH_RCV_TRAILER_TYPE(1),sizeof(in))==MACH_RCV_INVALID_TRAILER);
    CHECK(receive(port,&in,MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AV),sizeof(in))
          == MACH_RCV_INVALID_TRAILER);
    CHECK(receive(port,&in,MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_LABELS),sizeof(in))
          == MACH_RCV_INVALID_TRAILER);
    unsigned exact = sizeof(Packet)+sizeof(mach_msg_audit_trailer_t);
    CHECK(receive(port,&in,audit | MACH_RCV_LARGE,exact-1)==MACH_RCV_TOO_LARGE);
    CHECK(in.packet.header.msgh_size==sizeof(Packet) && in.guard==0x5a5a5a5a);
    mach_port_seqno_t seq=0;
    mach_msg_size_t bytes=0;
    mach_msg_id_t id=0;
    mach_msg_type_number_t capacity=sizeof(in.trailer);
    CHECK(!mach_port_peek(task,port,context,&seq,&bytes,&id,(char *)&in.trailer,&capacity));
    CHECK(capacity==sizeof(in.trailer) && bytes==sizeof(Packet) && !seq && id==808);
    CHECK(!match(&in.trailer,getpid(),capacity,0) && in.trailer.msgh_context==cookie);
    CHECK(!receive(port,&in,audit,exact));
    CHECK(!match(&in.trailer,getpid(),sizeof(mach_msg_audit_trailer_t),0));
    CHECK(((unsigned char *)&in)[exact]==0x5a && in.guard==0x5a5a5a5a);
    CHECK(in.packet.value==out.value && !memcmp(&in.packet.decoy,&out.decoy,sizeof(out.decoy)));
    CHECK(!send(&out) && !receive(port,&in,sender,sizeof(in)));
    CHECK(!match(&in.trailer,getpid(),sizeof(mach_msg_security_trailer_t),1));
    CHECK(in.trailer.msgh_audit.val[0]==0x5a5a5a5a);

    int kq=kqueue();
    CHECK(kq>=0 && !send(&out));
    struct kevent64_s change={.ident=port,.filter=EVFILT_MACHPORT,.flags=EV_ADD|EV_ONESHOT,
                            .fflags=MACH_RCV_MSG|context,.ext={(uintptr_t)&in,sizeof(in)}}, ready;
    CHECK(kevent64(kq,&change,1,&ready,1,KEVENT_FLAG_IMMEDIATE,NULL)==1);
    CHECK(!ready.fflags && ready.ext[1]==sizeof(Packet)+sizeof(in.trailer));
    CHECK(!match(&in.trailer,getpid(),sizeof(in.trailer),2) && in.trailer.msgh_context==cookie);
    CHECK(!close(kq));
    CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&notice));
    CHECK(!mach_port_request_notification(task,port,MACH_NOTIFY_NO_SENDERS,1,notice,
                                           MACH_MSG_TYPE_MAKE_SEND_ONCE,&old) && !old);
    CHECK(!mach_port_deallocate(task,port) && !receive(notice,&in,audit,sizeof(in)));
    CHECK(in.packet.header.msgh_id==MACH_NOTIFY_NO_SENDERS);
    /* A notification is generated by Scion, never an Apple kernel. */
    mach_msg_context_trailer_t t={0};
    memcpy(&t,(unsigned char *)&in+in.packet.header.msgh_size,sizeof(mach_msg_audit_trailer_t));
    CHECK(!match(&t,getpid(),sizeof(mach_msg_audit_trailer_t),0));
    CHECK(!mach_port_destroy(task,notice) && !mach_port_destroy(task,port));
    options.flags = MPO_CONTEXT_AS_GUARD | MPO_STRICT;
    CHECK(!mach_port_construct(task,&options,cookie,&port));
    out=packet(port,MACH_MSG_TYPE_MAKE_SEND,0);
    CHECK(!send(&out) && !receive(port,&in,context,sizeof(in)));
    CHECK(!in.trailer.msgh_context && !mach_port_destruct(task,port,0,cookie));
    puts("LOCAL TRAILER OK: identity, peek, retry, context, kqueue and nonkernel notifications");
    return 0;
}
static int child(const char *name) {
    mach_port_t server,reply;
    CHECK(!bootstrap_look_up(bootstrap_port,name,&server));
    CHECK(!mach_port_allocate(mach_task_self(),MACH_PORT_RIGHT_RECEIVE,&reply));
    Packet out=packet(server,MACH_MSG_TYPE_COPY_SEND,reply);
    Receipt in;
    CHECK(!send(&out) && !receive(reply,&in,audit,sizeof(in)));
    CHECK(!match(&in.trailer,getppid(),sizeof(mach_msg_audit_trailer_t),0));
    CHECK(in.packet.value==out.value && !in.packet.header.msgh_remote_port);
    CHECK(!mach_port_destroy(mach_task_self(),reply));
    /* A rendezvous-style combined send and receive consumes the last
     * server send right. The reply must still reach this thread's port. */
    reply=mig_get_reply_port();
    CHECK(MACH_PORT_VALID(reply));
    in.packet.header=(mach_msg_header_t){
        .msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND,MACH_MSG_TYPE_MAKE_SEND_ONCE),
        .msgh_size=sizeof(mach_msg_header_t),.msgh_id=902,
        .msgh_remote_port=server,.msgh_local_port=reply};
    CHECK(!mach_msg(&in.packet.header,MACH_SEND_MSG|MACH_SEND_TIMEOUT|poll_options|audit,
                    sizeof(mach_msg_header_t),sizeof(in),reply,timeout,0));
    CHECK(in.packet.header.msgh_id==808 && !in.packet.header.msgh_remote_port);
    CHECK(!match(&in.trailer,getppid(),sizeof(mach_msg_audit_trailer_t),0));
    mig_put_reply_port(reply);
    CHECK(mig_get_reply_port()==reply);
    mig_dealloc_reply_port(reply);
    return 0;
}
int main(int argc, char **argv) {
    if (argc==2) return child(argv[1]);
    CHECK(!check_local());
    char name[128];
    snprintf(name,sizeof(name),"org.scion.trailer.%d",getpid());
    mach_port_t server;
    CHECK(!bootstrap_check_in(bootstrap_port,name,&server));
    char *args[]={argv[0],name,NULL};
    pid_t peer;
    CHECK(!posix_spawn(&peer,argv[0],NULL,NULL,args,NULL));
    Receipt in;
    CHECK(!receive(server,&in,audit,sizeof(in)));
    CHECK(!match(&in.trailer,peer,sizeof(mach_msg_audit_trailer_t),0));
    CHECK(in.packet.value==0xdeadbeef && in.packet.header.msgh_remote_port);
    Packet out=packet(in.packet.header.msgh_remote_port,MACH_MSG_TYPE_MOVE_SEND_ONCE,0);
    CHECK(!send(&out));
    struct { mach_msg_header_t h; mach_msg_audit_trailer_t t; } request={0};
    CHECK(!mach_msg(&request.h,poll_options|audit,0,sizeof(request),server,timeout,0));
    CHECK(request.h.msgh_id==902 && request.h.msgh_size==sizeof(request.h));
    CHECK(request.t.msgh_audit.val[5]==(uint32_t)peer && MACH_PORT_VALID(request.h.msgh_remote_port));
    out=packet(request.h.msgh_remote_port,MACH_MSG_TYPE_MOVE_SEND_ONCE,0);
    CHECK(!send(&out));
    int status=-1;
    CHECK(waitpid(peer,&status,0)==peer && !status);
    CHECK(!mach_port_destroy(mach_task_self(),server));
    puts("TRAILER OK: verified direct child and parent PIDs with untrusted inline data");
    return 0;
}
