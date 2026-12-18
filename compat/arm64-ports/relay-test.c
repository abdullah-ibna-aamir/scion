/* A parent grants a fresh port's send and receive rights to separate
 * helper processes. Only the parent knows both children at spawn. */
#include "channel-fixture.inc"
#include "ool-test.inc"

typedef struct {
    mach_msg_header_t h;
    mach_msg_body_t b;
    mach_msg_port_descriptor_t link,entry;
    pid_t sibling;
} Route;
typedef struct { Route packet; mach_msg_audit_trailer_t audit; } Receipt;
typedef struct { mach_port_t service,to,from; pid_t pid; } Peer;

static int helper(const char *service, int sender) {
    mach_port_t task=mach_task_self(),server,reply=mig_get_reply_port();
    CHECK(!bootstrap_look_up(bootstrap_port,service,&server));
    PendingReceipt delivery={0};
    mach_msg_header_t *h=&delivery.data.h;
    *h=(mach_msg_header_t){.msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND,MACH_MSG_TYPE_MAKE_SEND_ONCE),
        .msgh_remote_port=server,.msgh_local_port=reply,.msgh_size=sizeof(*h),.msgh_id=requestID};
    CHECK(!mach_msg(h,sendFlags|receiveFlags,sizeof(*h),sizeof(delivery),reply,timeout,0));
    CHECK(h->msgh_id==mixedID && h->msgh_size==sizeof(Pending));
    CHECK(delivery.data.port.disposition==MACH_MSG_TYPE_PORT_RECEIVE);
    mach_port_t parentIn=delivery.data.port.name;
    HelloReceipt bootstrap={0};
    CHECK(!receive(parentIn,&bootstrap.h,sizeof(bootstrap)));
    mach_port_t parentOut=bootstrap.h.msgh_remote_port;
    CHECK(bootstrap.h.msgh_id==helloID && MACH_PORT_VALID(parentOut));
    CHECK(!send_inline(parentOut,MACH_MSG_TYPE_COPY_SEND,liveID));
    Receipt received={0};
    Route *r=&received.packet;
    CHECK(mach_msg(&r->h,receiveFlags|MACH_RCV_LARGE,0,sizeof(r->h),parentIn,timeout,0)==MACH_RCV_TOO_LARGE);
    CHECK(r->h.msgh_size==sizeof(*r));
    CHECK(!receive(parentIn,&r->h,sizeof(received)));
    CHECK(r->h.msgh_id==grantID && r->b.msgh_descriptor_count==2 && r->h.msgh_size==sizeof(*r));
    CHECK(received.audit.msgh_audit.val[5]==(unsigned)getppid());
    CHECK(!use_entry(r->entry,sender ? 51 : 57));
    CHECK(!r->link.pad2 && !r->link.pad1 && !r->link.type && (r->link.name>>28)==5);
    CHECK(r->link.disposition==(sender ? MACH_MSG_TYPE_PORT_SEND : MACH_MSG_TYPE_PORT_RECEIVE));
    mach_port_t in=0,out=0;
    if (sender) {
        out=r->link.name;
        CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&in));
        mach_msg_header_t hello={.msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,MACH_MSG_TYPE_MAKE_SEND),
            .msgh_remote_port=out,.msgh_local_port=in,.msgh_size=sizeof(hello),.msgh_id=helloID};
        CHECK(!submit(&hello));
        CHECK(submit(&hello)==MACH_SEND_INVALID_REPLY);
        CHECK(!expect_inline(in,r->sibling,replyID));
        CHECK(!send_ool(out,0));
        CHECK(!receive_ool(in,r->sibling,0));
        CHECK(!send_ool(out,1));
        CHECK(!receive_ool(in,r->sibling,1));
    } else {
        in=r->link.name;
        HelloReceipt hello={0};
        CHECK(!receive(in,&hello.h,sizeof(hello)));
        CHECK(hello.h.msgh_id==helloID && hello.audit.msgh_audit.val[5]==(unsigned)r->sibling);
        out=hello.h.msgh_remote_port;
        CHECK(MACH_PORT_VALID(out) && MACH_MSGH_BITS_REMOTE(hello.h.msgh_bits)==MACH_MSG_TYPE_PORT_SEND);
        CHECK(!send_inline(out,MACH_MSG_TYPE_COPY_SEND,replyID));
        CHECK(!receive_ool(in,r->sibling,0));
        CHECK(!send_ool(out,0));
        CHECK(!receive_ool(in,r->sibling,1));
        CHECK(!send_ool(out,1));
    }
    CHECK(!send_inline(parentOut,MACH_MSG_TYPE_COPY_SEND,doneID));
    CHECK(!expect_inline(parentIn,getppid(),checkedID));
    CHECK(!mach_port_destroy(task,in));
    mach_port_deallocate(task,out);
    CHECK(!mach_port_deallocate(task,parentOut));
    CHECK(!mach_port_destroy(task,parentIn));
    mig_put_reply_port(reply);
    mig_dealloc_reply_port(reply);
    return 0;
}
static int launch(Peer *p,char *path,int sender) {
    char service[96];
    snprintf(service,sizeof(service),"org.scion.relay.%d.%d",sender,getpid());
    CHECK(!bootstrap_check_in(bootstrap_port,service,&p->service));
    char *args[]={path,service,sender?"sender":"receiver",NULL};
    CHECK(!posix_spawn(&p->pid,path,NULL,NULL,args,NULL));
    HelloReceipt request={0};
    CHECK(!receive(p->service,&request.h,sizeof(request)));
    CHECK(request.h.msgh_id==requestID && request.audit.msgh_audit.val[5]==(unsigned)p->pid);
    mach_port_options_t opts={.flags=MPO_QLIMIT|MPO_INSERT_SEND_RIGHT,.mpl.mpl_qlimit=1024};
    CHECK(!mach_port_construct(mach_task_self(),&opts,0,&p->to));
    CHECK(!mach_port_allocate(mach_task_self(),MACH_PORT_RIGHT_RECEIVE,&p->from));
    mach_msg_header_t hello={.msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,MACH_MSG_TYPE_MAKE_SEND),
        .msgh_remote_port=p->to,.msgh_local_port=p->from,.msgh_size=sizeof(hello),.msgh_id=helloID};
    CHECK(!submit(&hello));
    Pending response={.h={.msgh_bits=MACH_MSGH_BITS_COMPLEX|MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE,0),
        .msgh_size=sizeof(response),.msgh_remote_port=request.h.msgh_remote_port,.msgh_id=mixedID},
        .body={1},.port=desc(p->to,MACH_MSG_TYPE_MOVE_RECEIVE)};
    CHECK(!submit(&response.h));
    CHECK(!expect_inline(p->from,p->pid,liveID));
    return 0;
}
int main(int argc,char **argv) {
    if (argc==3) return helper(argv[1],!strcmp(argv[2],"sender"));
    int receiveFirst=argc==2 && !strcmp(argv[1],"receive-first");
    CHECK((argc==1 || receiveFirst) && !local_ool());
    Peer peers[2]={0};
    CHECK(!launch(peers,argv[0],1) && !launch(peers+1,argv[0],0));
    mach_port_t port=0,task=mach_task_self();
    mach_port_options_t opts={.flags=MPO_QLIMIT|MPO_INSERT_SEND_RIGHT,.mpl.mpl_qlimit=1024};
    CHECK(!mach_port_construct(task,&opts,0,&port));
    for(unsigned step=0;step<2;++step) {
        unsigned i=step^(unsigned)receiveFirst;
        mach_vm_address_t view=0;
        mach_port_t mem;
        CHECK(!new_entry(&mem,&view,i ? 57 : 51));
        CHECK(!mach_vm_deallocate(task,view,span));
        Route r={.h={.msgh_bits=MACH_MSGH_BITS_COMPLEX|MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,0),
            .msgh_size=sizeof(r),.msgh_remote_port=peers[i].to,.msgh_id=grantID},.b={2},
            .link=desc(port,i ? MACH_MSG_TYPE_MOVE_RECEIVE : MACH_MSG_TYPE_MOVE_SEND),
            .entry=desc(mem,MACH_MSG_TYPE_MOVE_SEND),.sibling=peers[1-i].pid};
        Route bad=r;
        bad.link.pad2=0x5352;
        CHECK(submit(&bad.h)==MACH_SEND_INVALID_TYPE);
        bad=r;
        bad.entry.name=0x6fffffff;
        CHECK(submit(&bad.h)==MACH_SEND_INVALID_RIGHT);
        if (step) {
            bad=r;
            bad.h.msgh_remote_port=peers[1-i].to;
            CHECK(submit(&bad.h)==MACH_SEND_INVALID_RIGHT);
        }
        CHECK(!submit(&r.h));
        CHECK(mach_port_deallocate(task,mem)==KERN_INVALID_NAME);
    }
    mach_port_type_t type=0;
    CHECK(mach_port_type(task,port,&type)==KERN_INVALID_NAME);
    for(unsigned i=0;i<2;++i) CHECK(!expect_inline(peers[i].from,peers[i].pid,doneID));
    for(unsigned i=0;i<2;++i) CHECK(!send_inline(peers[i].to,MACH_MSG_TYPE_COPY_SEND,checkedID));
    for(unsigned i=0;i<2;++i) {
        int status=-1;
        CHECK(waitpid(peers[i].pid,&status,0)==peers[i].pid && !status);
        CHECK(!mach_port_destroy(task,peers[i].from));
        CHECK(!mach_port_destroy(task,peers[i].service));
        mach_port_deallocate(task,peers[i].to);
    }
    puts("RELAY OK: sibling handshake, broker memory, OOL snapshots and authenticated sender IDs");
    return 0;
}
