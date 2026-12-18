/* Real direct Mach-O child, no services or handles outside the fixture. */
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
extern mach_port_t bootstrap_port;
extern kern_return_t bootstrap_look_up(mach_port_t,const char *,mach_port_t *);
extern kern_return_t bootstrap_check_in(mach_port_t,const char *,mach_port_t *);
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL memory IPC %d: %s\n",__LINE__,#x); return 1; } } while (0)
enum { ro=VM_PROT_READ, rw=VM_PROT_READ|VM_PROT_WRITE, page=16384, extent=2*page, timeout=4000,
       batch_count=8, batch_entries=64,
       receive_flags=MACH_RCV_MSG|MACH_RCV_TIMEOUT|MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT) };
typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t ports[4];
    uint32_t marker;
} Packet;
typedef struct { Packet payload; mach_msg_audit_trailer_t trailer; } Receipt;
typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t ports[batch_entries];
} Batch;
static mach_msg_port_descriptor_t desc(mach_port_t name, unsigned how) {
    return (mach_msg_port_descriptor_t){.name=name,.disposition=how,.type=MACH_MSG_PORT_DESCRIPTOR};
}
static int new_entry(mach_port_t *entry, unsigned rights) {
    memory_object_size_t n=extent;
    return mach_make_memory_entry_64(mach_task_self(),&n,0,MAP_MEM_NAMED_CREATE|rights,entry,0);
}
static int map_entry(mach_port_t entry, mach_vm_address_t *addr, unsigned rights) {
    return mach_vm_map(mach_task_self(),addr,extent,0,VM_FLAGS_ANYWHERE,entry,0,FALSE,rights,rights,VM_INHERIT_NONE);
}
static Packet transfer(mach_port_t dest, mach_port_t writer, mach_port_t reader) {
    return (Packet){
        .header={.msgh_bits=MACH_MSGH_BITS_COMPLEX|MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE,0),
                 .msgh_remote_port=dest,.msgh_size=sizeof(Packet),.msgh_id=927},
        .body={4},
        .ports={desc(writer,MACH_MSG_TYPE_COPY_SEND),desc(reader,MACH_MSG_TYPE_COPY_SEND),
                desc(writer,MACH_MSG_TYPE_COPY_SEND),desc(reader,MACH_MSG_TYPE_MOVE_SEND)},
        .marker=0xbedaface};
}
static int submit(Packet *out) {
    return mach_msg(&out->header,MACH_SEND_MSG|MACH_SEND_TIMEOUT,sizeof(*out),0,0,timeout,0);
}
static int request(mach_port_t dest, mach_port_t reply, unsigned id) {
    Packet out=transfer(dest,0x60000000,0x60000001);
    /* Deliberately carry a descriptor-shaped ordinary payload. It must
     * remain inert. Only the server can decide which entries it grants. */
    out.header.msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,MACH_MSG_TYPE_MAKE_SEND_ONCE);
    out.header.msgh_local_port=reply;
    out.header.msgh_id=id;
    return submit(&out);
}
static int receive_batch(mach_port_t server,mach_port_t reply,int iteration) {
    CHECK(!request(server,reply,910+iteration));
    struct { Batch batch; mach_msg_audit_trailer_t trailer; } in={0};
    mach_msg_header_t *header=&in.batch.header;
    if (iteration&1) {
        /* A short receive without MACH_RCV_LARGE discards every grant. */
        CHECK(mach_msg(header,receive_flags,0,sizeof(*header),reply,timeout,0)==MACH_RCV_TOO_LARGE);
        return 0;
    }
    CHECK(!mach_msg(header,receive_flags,0,sizeof(in),reply,timeout,0));
    CHECK(header->msgh_id==990+iteration && in.batch.body.msgh_descriptor_count==batch_entries);
    CHECK(in.trailer.msgh_audit.val[5]==(unsigned)getppid());
    mach_port_t names[batch_entries];
    for (int i=0;i<batch_entries;++i) {
        names[i]=in.batch.ports[i].name;
        CHECK(MACH_PORT_VALID(names[i]) && in.batch.ports[i].disposition==MACH_MSG_TYPE_PORT_SEND);
        for (int j=0;j<i;++j) CHECK(names[i]!=names[j]);
    }
    mach_vm_address_t addr=0;
    CHECK(!map_entry(names[batch_entries-1],&addr,rw));
    CHECK(*(volatile unsigned char *)addr==(unsigned)(iteration+1));
    CHECK(!mach_vm_deallocate(mach_task_self(),addr,extent));
    mach_msg_destroy(header);
    for (int i=0;i<batch_entries;++i) CHECK(mach_port_deallocate(mach_task_self(),names[i])==KERN_INVALID_NAME);
    return 0;
}
static int send_batch(mach_port_t dest,int iteration) {
    Batch b={.header={.msgh_bits=MACH_MSGH_BITS_COMPLEX|MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE,0),
                      .msgh_remote_port=dest,.msgh_size=sizeof(b),.msgh_id=990+iteration},
             .body={batch_entries}};
    for (int i=0;i<batch_entries;++i) {
        mach_port_t object;
        CHECK(!new_entry(&object,rw));
        b.ports[i]=desc(object,MACH_MSG_TYPE_MOVE_SEND);
    }
    mach_vm_address_t addr=0;
    CHECK(!map_entry(b.ports[batch_entries-1].name,&addr,rw));
    *(volatile unsigned char *)addr=(unsigned char)(iteration+1);
    CHECK(!mach_vm_deallocate(mach_task_self(),addr,extent));
    CHECK(!mach_msg(&b.header,MACH_SEND_MSG|MACH_SEND_TIMEOUT,sizeof(b),0,0,timeout,0));
    for (int i=0;i<batch_entries;++i)
        CHECK(mach_port_deallocate(mach_task_self(),b.ports[i].name)==KERN_INVALID_NAME);
    return 0;
}
static int check_child(const char *name) {
    mach_port_t task=mach_task_self(), server, reply, own;
    CHECK(!bootstrap_look_up(bootstrap_port,name,&server));
    CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&reply));
    CHECK(!new_entry(&own,rw));
    Packet denied=transfer(server,own,own);
    denied.header.msgh_bits=MACH_MSGH_BITS_COMPLEX|MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,0);
    CHECK(submit(&denied)==MACH_SEND_INVALID_TYPE);
    CHECK(!mach_port_deallocate(task,own));
    CHECK(!request(server,reply,901));
    Receipt in={0};
    mach_msg_header_t *h=&in.payload.header;
    CHECK(mach_msg(h,receive_flags|MACH_RCV_LARGE,0,sizeof(*h),reply,timeout,0)==MACH_RCV_TOO_LARGE);
    CHECK(h->msgh_size==sizeof(Packet));
    CHECK(!mach_msg(h,receive_flags,0,sizeof(in),reply,timeout,0));
    CHECK(h->msgh_id==927 && h->msgh_size==sizeof(Packet) && MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits));
    CHECK(in.payload.marker==0xbedaface && in.payload.body.msgh_descriptor_count==4);
    CHECK(in.trailer.msgh_audit.val[5]==(uint32_t)getppid());
    mach_port_t writer=in.payload.ports[0].name, reader=in.payload.ports[1].name;
    CHECK(MACH_PORT_VALID(writer) && MACH_PORT_VALID(reader) && writer!=reader && writer!=own && reader!=own);
    for (unsigned i=0;i<4;++i) {
        mach_msg_port_descriptor_t d=in.payload.ports[i];
        CHECK(d.name==((i&1) ? reader : writer) && d.disposition==MACH_MSG_TYPE_PORT_SEND);
        CHECK(!d.pad1 && !d.pad2 && d.type==MACH_MSG_PORT_DESCRIPTOR);
    }
    mach_vm_address_t writable=0, readonly=0, other=0;
    CHECK(!map_entry(writer,&writable,rw) && !map_entry(reader,&readonly,ro));
    CHECK(map_entry(reader,&other,rw)==KERN_INVALID_RIGHT);
    CHECK(mach_vm_map(task,&other,extent,0,VM_FLAGS_ANYWHERE,reader,0,FALSE,ro,rw,VM_INHERIT_NONE)
          ==KERN_INVALID_RIGHT);
    volatile unsigned char *w=(volatile unsigned char *)writable, *r=(volatile unsigned char *)readonly;
    CHECK(w[0]==0x84 && r[extent-1]==0x93);
    mach_msg_destroy(h);
    CHECK(map_entry(writer,&other,ro)==KERN_INVALID_NAME && map_entry(reader,&other,ro)==KERN_INVALID_NAME);
    w[page]=0x46;
    CHECK(r[page]==0x46);
    unsigned char byte=0x11;
    CHECK(mach_vm_write(task,readonly,(vm_offset_t)&byte,1)==KERN_PROTECTION_FAILURE);
    CHECK(!request(server,reply,902));
    CHECK(mach_msg(h,receive_flags,0,sizeof(*h),reply,timeout,0)==MACH_RCV_TOO_LARGE);
    CHECK(mach_msg(h,receive_flags,0,sizeof(in),reply,0,0)==MACH_RCV_TIMED_OUT);
    CHECK(r[page]==0x68);
    for (int i=0;i<batch_count;++i) CHECK(!receive_batch(server,reply,i));
    /* Even if a local receiver disappears while a batch is in flight, a
     * later request on the same service must use its own reply port. */
    mach_port_t retired;
    CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&retired));
    CHECK(!request(server,retired,919) && !mach_port_destroy(task,retired));
    CHECK(!request(server,reply,903));
    CHECK(!mach_msg(h,receive_flags,0,sizeof(in),reply,timeout,0));
    CHECK(h->msgh_id==904 && !MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits));
    CHECK(!mach_vm_deallocate(task,writable,extent) && !mach_vm_deallocate(task,readonly,extent));
    CHECK(!mach_port_deallocate(task,server) && !mach_port_destroy(task,reply));
    return 0;
}
static int get_request(mach_port_t server, pid_t child, int id, mach_port_t *dest) {
    Receipt in={0};
    mach_msg_header_t *h=&in.payload.header;
    CHECK(!mach_msg(h,receive_flags,0,sizeof(in),server,timeout,0));
    CHECK(!MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits) && h->msgh_id==id);
    CHECK(h->msgh_size==sizeof(Packet) && in.trailer.msgh_audit.val[5]==(unsigned)child);
    CHECK(in.payload.ports[0].name==0x60000000 && in.payload.ports[1].name==0x60000001);
    CHECK(MACH_MSGH_BITS_REMOTE(h->msgh_bits)==MACH_MSG_TYPE_PORT_SEND_ONCE);
    *dest=h->msgh_remote_port;
    return 0;
}
int main(int argc,char **argv) {
    if (argc==2) return check_child(argv[1]);
    mach_port_t task=mach_task_self(), server, dest, writer, reader, shorter, stale, wo;
    char name[128];
    snprintf(name,sizeof(name),"org.scion.memory.%d",getpid());
    CHECK(!bootstrap_check_in(bootstrap_port,name,&server));
    pid_t child;
    char *args[]={argv[0],name,NULL};
    CHECK(!posix_spawn(&child,argv[0],NULL,NULL,args,NULL));
    CHECK(!get_request(server,child,901,&dest));
    /* All objects were created after spawn. The child did not inherit them. */
    CHECK(!new_entry(&writer,rw) && !new_entry(&stale,rw) && !new_entry(&wo,VM_PROT_WRITE));
    CHECK(!mach_port_deallocate(task,stale));
    mach_vm_address_t addr=0, other=0;
    CHECK(!map_entry(writer,&addr,rw));
    volatile unsigned char *view=(volatile unsigned char *)addr;
    view[0]=0x84; view[extent-1]=0x93;
    memory_object_size_t n=extent;
    CHECK(!mach_make_memory_entry_64(task,&n,addr,ro,&reader,0));
    n=page;
    CHECK(!mach_make_memory_entry_64(task,&n,addr,ro,&shorter,0));
    Packet out=transfer(dest,writer,reader);
    out.ports[0]=desc(writer,MACH_MSG_TYPE_MOVE_SEND);
    out.ports[1]=desc(stale,MACH_MSG_TYPE_COPY_SEND);
    CHECK(submit(&out)==MACH_SEND_INVALID_RIGHT);
    out.ports[1]=desc(writer,MACH_MSG_TYPE_MOVE_SEND);
    CHECK(submit(&out)==MACH_SEND_INVALID_RIGHT);
    out=transfer(dest,writer,reader);
    out.ports[1]=desc(server,MACH_MSG_TYPE_COPY_SEND);
    CHECK(submit(&out)==MACH_SEND_INVALID_RIGHT);
    out.ports[1]=desc(shorter,MACH_MSG_TYPE_COPY_SEND);
    CHECK(submit(&out)==MACH_SEND_INVALID_TYPE);
    out.ports[1]=desc(wo,MACH_MSG_TYPE_COPY_SEND);
    CHECK(submit(&out)==MACH_SEND_INVALID_TYPE);
    out.ports[1].type=MACH_MSG_OOL_DESCRIPTOR;
    CHECK(submit(&out)==MACH_SEND_INVALID_TYPE);
    out.body.msgh_descriptor_count=65;
    CHECK(submit(&out)==MACH_SEND_INVALID_TYPE);
    CHECK(!mach_port_deallocate(task,shorter) && !mach_port_deallocate(task,wo));
    out=transfer(dest,writer,reader);
    CHECK(!submit(&out));
    CHECK(submit(&out)==MACH_SEND_INVALID_RIGHT);
    CHECK(map_entry(reader,&other,ro)==KERN_INVALID_NAME);
    CHECK(!map_entry(writer,&other,rw) && !mach_vm_deallocate(task,other,extent));
    CHECK(!get_request(server,child,902,&dest) && view[page]==0x46);
    view[page]=0x68;
    out=transfer(dest,writer,writer);
    CHECK(!submit(&out));
    CHECK(map_entry(writer,&other,ro)==KERN_INVALID_NAME);
    for (int i=0;i<batch_count;++i) {
        CHECK(!get_request(server,child,910+i,&dest));
        CHECK(!send_batch(dest,i));
    }
    CHECK(!get_request(server,child,919,&dest));
    CHECK(!send_batch(dest,batch_count));
    CHECK(!get_request(server,child,903,&dest));
    out.header.msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE,0);
    out.header.msgh_remote_port=dest;
    out.header.msgh_id=904;
    CHECK(!submit(&out));
    int status=-1;
    CHECK(waitpid(child,&status,0)==child && !status);
    CHECK(!mach_vm_deallocate(task,addr,extent) && !mach_port_destroy(task,server));
    puts("CHILD MEMORY OK: verified peer, reduced grants, atomic moves, live views, discard and reply reuse");
    return 0;
}
