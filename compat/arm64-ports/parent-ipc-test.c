/* End-to-end guest-only test. The child receives only a service name as
 * an argument. Access comes from the host's private per-spawn channel. */
#include <mach/mach.h>
#include <mach/notify.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern mach_port_t bootstrap_port;
extern kern_return_t bootstrap_look_up(mach_port_t, const char *, mach_port_t *);
extern kern_return_t bootstrap_check_in(mach_port_t, const char *, mach_port_t *);
extern kern_return_t bootstrap_register(mach_port_t, const char *, mach_port_t);

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL IPC %d: %s\n",__LINE__,#x); return 1; } } while (0)
enum { unknown = 1102, timeout = 4000 };
typedef struct { mach_msg_header_t h; uint32_t payload; } Packet;
typedef union {
    struct { Packet body; mach_msg_trailer_t trailer; } data;
    mach_dead_name_notification_t death;
    mach_msg_header_t h;
} Buffer;
static Packet packet(mach_port_t dest, unsigned disposition, mach_port_t reply, int id) {
    return (Packet){.h={.msgh_bits=MACH_MSGH_BITS(disposition, reply ? MACH_MSG_TYPE_MAKE_SEND_ONCE : 0),
                        .msgh_remote_port=dest,.msgh_local_port=reply,.msgh_id=id,.msgh_size=sizeof(Packet)},
                    .payload=(unsigned)id ^ 0xa17f735c};
}
static int receive(mach_port_t port, Buffer *buf) {
    return mach_msg(&buf->h,MACH_RCV_MSG|MACH_RCV_TIMEOUT,0,sizeof(*buf),port,timeout,0);
}
static int send_packet(Packet *p) {
    return mach_msg(&p->h,MACH_SEND_MSG|MACH_SEND_TIMEOUT,sizeof(*p),0,0,timeout,0);
}
static int reap(pid_t child) {
    int status = -1;
    CHECK(waitpid(child,&status,0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0);
    return 0;
}
static int launch(char *self, char *role, char *service, pid_t *child) {
    char *args[] = {self,role,service,NULL};
    char *env[] = {NULL};
    return posix_spawn(child,self,NULL,NULL,args,env);
}
static int child(char *self, char *service) {
    mach_port_t task = mach_task_self(), remote, other, reply;
    CHECK(!bootstrap_look_up(bootstrap_port,service,&remote) && remote);
    CHECK(!bootstrap_look_up(bootstrap_port,service,&other) && remote == other);
    CHECK(!mach_port_deallocate(task,other));
    CHECK(bootstrap_look_up(bootstrap_port,"scion.private.alias",&other) == unknown && !other);
    pid_t grandchild;
    CHECK(!launch(self,"grandchild",service,&grandchild) && !reap(grandchild));
    mach_port_type_t type;
    CHECK(!mach_port_type(task,remote,&type) && type == MACH_PORT_TYPE_SEND);
    CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&reply));

    Packet bad = packet(remote,MACH_MSG_TYPE_COPY_SEND,reply,99);
    bad.h.msgh_bits |= MACH_MSGH_BITS_COMPLEX;
    CHECK(send_packet(&bad) == MACH_SEND_INVALID_TYPE);
    bad.h.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,MACH_MSG_TYPE_MAKE_SEND);
    CHECK(send_packet(&bad) == MACH_SEND_INVALID_REPLY);
    static unsigned char tooBig[65540] __attribute__((aligned(8)));
    bad = packet(remote,MACH_MSG_TYPE_COPY_SEND,0,99);
    memcpy(tooBig,&bad,sizeof(bad));
    CHECK(mach_msg((void *)tooBig,MACH_SEND_MSG,sizeof(tooBig),0,0,0,0) == MACH_SEND_TOO_LARGE);

    for (int id=101; id<=103; ++id) {
        Buffer b = {.data.body=packet(remote,id==103 ? MACH_MSG_TYPE_MOVE_SEND : MACH_MSG_TYPE_COPY_SEND,reply,id)};
        CHECK(!mach_msg(&b.h,MACH_SEND_MSG|MACH_RCV_MSG|MACH_SEND_TIMEOUT|MACH_RCV_TIMEOUT,
                        sizeof(Packet),sizeof b,reply,timeout,0));
        CHECK(!b.h.msgh_remote_port && b.h.msgh_local_port == reply);
        CHECK(MACH_MSGH_BITS_LOCAL(b.h.msgh_bits) == MACH_MSG_TYPE_PORT_SEND_ONCE);
        if (id == 102) {
            CHECK(b.h.msgh_id == MACH_NOTIFY_SEND_ONCE && b.h.msgh_size == sizeof(b.h));
        } else {
            CHECK(b.h.msgh_id == id+100 && b.h.msgh_size == sizeof(Packet));
            CHECK(b.data.body.payload == ((unsigned)(id+100) ^ 0xa17f735c));
        }
    }
    CHECK(mach_port_type(task,remote,&type) == KERN_INVALID_NAME);
    CHECK(!bootstrap_look_up(bootstrap_port,service,&remote));
    CHECK(!mach_port_request_notification(task,remote,MACH_NOTIFY_DEAD_NAME,1,reply,
                                         MACH_MSG_TYPE_MAKE_SEND_ONCE,&other) && !other);
    Packet done = packet(remote,MACH_MSG_TYPE_COPY_SEND,0,104);
    CHECK(!send_packet(&done));
    Buffer notice;
    CHECK(!receive(reply,&notice) && notice.h.msgh_id == MACH_NOTIFY_DEAD_NAME);
    CHECK(notice.death.not_port == remote && !mach_port_type(task,remote,&type) &&
          type == MACH_PORT_TYPE_DEAD_NAME);
    CHECK(bootstrap_look_up(bootstrap_port,service,&other) == unknown && !other);
    CHECK(!mach_port_mod_refs(task,remote,MACH_PORT_RIGHT_DEAD_NAME,-2));
    CHECK(!mach_port_destroy(task,reply));
    return 0;
}
int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1],"grandchild")) {
        mach_port_t port;
        CHECK(bootstrap_look_up(bootstrap_port,argv[2],&port) == unknown && !port);
        return 0;
    }
    if (argc == 3 && !strcmp(argv[1],"child")) return child(argv[0],argv[2]);
    mach_port_t task = mach_task_self(), server, local;
    char service[128];
    snprintf(service,sizeof service,"org.scion.ipc.fixture.%d",getpid());
    CHECK(!bootstrap_check_in(bootstrap_port,service,&server));
    CHECK(!bootstrap_look_up(bootstrap_port,service,&local) && local == server);
    CHECK(!bootstrap_register(bootstrap_port,"scion.private.alias",local));
    CHECK(!mach_port_deallocate(task,local));
    pid_t peer;
    CHECK(!launch(argv[0],"child",service,&peer));
    Buffer b;
    CHECK(mach_msg(&b.h,MACH_RCV_MSG|MACH_RCV_TIMEOUT|MACH_RCV_LARGE,0,sizeof(b.h),
                   server,timeout,0) == MACH_RCV_TOO_LARGE && b.h.msgh_size == sizeof(Packet));
    for (int id=101; id<=104; ++id) {
        CHECK(!receive(server,&b) && b.h.msgh_id == id && b.h.msgh_local_port == server);
        CHECK(b.h.msgh_size == sizeof(Packet) && b.data.body.payload == ((unsigned)id ^ 0xa17f735c));
        CHECK(MACH_MSGH_BITS_LOCAL(b.h.msgh_bits) == MACH_MSG_TYPE_PORT_SEND);
        if (id == 104) { CHECK(!b.h.msgh_remote_port); break; }
        mach_port_t dest = b.h.msgh_remote_port;
        mach_port_type_t type;
        CHECK(MACH_MSGH_BITS_REMOTE(b.h.msgh_bits) == MACH_MSG_TYPE_PORT_SEND_ONCE);
        CHECK(!mach_port_type(task,dest,&type) && type == MACH_PORT_TYPE_SEND_ONCE);
        if (id == 102) {
            mach_msg_destroy(&b.h);
        } else {
            Packet response = packet(dest,MACH_MSG_TYPE_MOVE_SEND_ONCE,server,id+100);
            CHECK(send_packet(&response) == MACH_SEND_INVALID_REPLY);
            response = packet(dest,MACH_MSG_TYPE_MOVE_SEND_ONCE,0,id+100);
            CHECK(!send_packet(&response));
            CHECK(send_packet(&response) == MACH_SEND_INVALID_RIGHT);
        }
        CHECK(mach_port_type(task,dest,&type) == KERN_INVALID_NAME);
    }
    CHECK(!bootstrap_register(bootstrap_port,service,MACH_PORT_NULL));
    CHECK(!bootstrap_check_in(bootstrap_port,service,&local) && local != server);
    CHECK(!reap(peer));
    CHECK(!mach_port_destroy(task,local) && !mach_port_destroy(task,server));
    puts("PARENT IPC OK: scoped grant, inline payloads, one-shot reply, abandonment and revocation");
    return 0;
}
