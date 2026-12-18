/* Optional ports followed by an unaligned snapshot, released after send. */
typedef struct { mach_msg_header_t h; mach_msg_body_t b; mach_msg_ool_descriptor_t d; } Blob;
typedef struct { Pending header; mach_msg_ool_descriptor_t d; } MixedBlob;
_Static_assert(sizeof(Blob)==44 && sizeof(MixedBlob)==56, "ARM64 Mach OOL packet");
enum { bulkLength=129*1024+7, bulkId=1985 };
static Blob blob_message(mach_port_t port, void *src) {
    return (Blob){
        .h={.msgh_bits=MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,0),
            .msgh_size=sizeof(Blob), .msgh_remote_port=port, .msgh_id=bulkId},
        .b={.msgh_descriptor_count=1},
        .d={.address=src, .copy=MACH_MSG_VIRTUAL_COPY, .type=MACH_MSG_OOL_DESCRIPTOR, .size=bulkLength}
    };
}
static int send_ool(mach_port_t port, int mixed) {
    unsigned char *src=malloc(bulkLength+3);
    CHECK(src);
    for(unsigned i=0;i<bulkLength;++i) src[3+i]=(i*13+77)&255;
    Blob msg=blob_message(port,src+3);
    if (mixed) {
        mach_port_t right=0;
        mach_vm_address_t view=0;
        CHECK(!new_entry(&right,&view,94));
        CHECK(!mach_vm_deallocate(mach_task_self(),view,span));
        MixedBlob m={.header={.h=msg.h,.body={2},.port=desc(right,MACH_MSG_TYPE_MOVE_SEND)},.d=msg.d};
        m.header.h.msgh_size=sizeof(m);
        m.d.copy=MACH_MSG_PHYSICAL_COPY;
        CHECK(!submit(&m.header.h));
        CHECK(mach_port_deallocate(mach_task_self(),right)==KERN_INVALID_NAME);
    } else CHECK(!submit(&msg.h));
    memset(src,0x55,bulkLength+3);
    free(src);
    return 0;
}
static int receive_ool(mach_port_t port, pid_t sender, int mixed) {
    size_t len=mixed ? sizeof(MixedBlob) : sizeof(Blob);
    mach_msg_header_t peek={0};
    CHECK(mach_msg(&peek,receiveFlags|MACH_RCV_LARGE,0,sizeof(peek),port,timeout,0)==MACH_RCV_TOO_LARGE);
    CHECK(peek.msgh_size==len);
    union { MixedBlob mixed; Blob simple; unsigned char bytes[sizeof(MixedBlob)+sizeof(mach_msg_audit_trailer_t)]; } msg={0};
    mach_msg_header_t *h=&msg.simple.h;
    CHECK(!receive(port,h,sizeof(msg)));
    CHECK(h->msgh_size==len && h->msgh_id==bulkId && MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits));
    CHECK(msg.simple.b.msgh_descriptor_count==(mixed ? 2u : 1u));
    CHECK(((mach_msg_audit_trailer_t *)(msg.bytes+len))->msgh_audit.val[5]==(unsigned)sender);
    if (mixed) {
        CHECK(!use_entry(msg.mixed.header.port,94));
        msg.mixed.header.port.name=0;
    }
    mach_msg_ool_descriptor_t *d=mixed ? &msg.mixed.d : &msg.simple.d;
    CHECK(d->type==MACH_MSG_OOL_DESCRIPTOR && d->deallocate && d->copy==MACH_MSG_VIRTUAL_COPY);
    CHECK(d->size==bulkLength && d->address && !((uintptr_t)d->address&(page-1)));
    const unsigned char *p=d->address;
    for (unsigned i=0;i<bulkLength;++i) CHECK(p[i]==((i*13+77)&255));
    mach_msg_destroy(h);
    CHECK(!d->address && !d->size);
    mach_vm_size_t copied=0;
    CHECK(mach_vm_read_overwrite(mach_task_self(),(uintptr_t)p,1,(uintptr_t)&peek,&copied)!=KERN_SUCCESS);
    return 0;
}
static int local_ool(void) {
    mach_port_t p=0;
    mach_port_options_t opts={.flags=MPO_INSERT_SEND_RIGHT|MPO_QLIMIT,.mpl={.mpl_qlimit=1}};
    CHECK(!mach_port_construct(mach_task_self(),&opts,0,&p));
    Blob bad=blob_message(p,(void *)1);
    CHECK(submit(&bad.h)==MACH_SEND_INVALID_MEMORY);
    bad.d.size=4*1024*1024+1;
    CHECK(submit(&bad.h)==MACH_SEND_TOO_LARGE);
    bad.d.size=1;
    bad.d.address=&opts;
    bad.d.deallocate=1;
    CHECK(submit(&bad.h)==MACH_SEND_INVALID_TYPE);
    bad.d.deallocate=0;
    CHECK(!send_ool(p,0));
    CHECK(mach_msg(&bad.h,sendFlags,sizeof(bad),0,0,0,0)==MACH_SEND_TIMED_OUT);
    CHECK(!receive_ool(p,getpid(),0));
    CHECK(!send_ool(p,1));
    mach_msg_header_t tiny={0};
    CHECK(receive(p,&tiny,sizeof(tiny))==MACH_RCV_TOO_LARGE);
    CHECK(mach_msg(&tiny,receiveFlags,0,sizeof(tiny),p,0,0)==MACH_RCV_TIMED_OUT);
    CHECK(!mach_port_destroy(mach_task_self(),p));
    return 0;
}
