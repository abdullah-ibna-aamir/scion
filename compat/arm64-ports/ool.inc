/* The queue owns a snapshot. Only final delivery allocates a mapping
 * in the recipient's guest VM. No pointer supplied by a peer is used. */
enum { OOL_LIMIT = 4*1024*1024 };
_Static_assert(sizeof(mach_msg_ool_descriptor_t)==16, "64-bit Darwin OOL descriptor");
static mach_msg_ool_descriptor_t *ool_tail(const mach_msg_header_t *h,size_t bytes) {
    if (bytes<sizeof(mach_msg_base_t)+sizeof(mach_msg_ool_descriptor_t) ||
        !MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits)) return NULL;
    const mach_msg_base_t *b=(const void *)h;
    unsigned n=b->body.msgh_descriptor_count;
    if (!n || n>64 || bytes<sizeof(*b)+(n-1)*sizeof(mach_msg_port_descriptor_t)+
                         sizeof(mach_msg_ool_descriptor_t)) return NULL;
    mach_msg_port_descriptor_t *ports=(void *)(b+1);
    for (unsigned i=0;i+1<n;++i)
        if (ports[i].type!=MACH_MSG_PORT_DESCRIPTOR) return NULL;
    mach_msg_ool_descriptor_t *d=(void *)(ports+n-1);
    return d->type==MACH_MSG_OOL_DESCRIPTOR ? d : NULL;
}
static int ool_size(const mach_msg_header_t *h,size_t bytes,unsigned *extra) {
    mach_msg_ool_descriptor_t *d=ool_tail(h,bytes);
    *extra=0;
    if (!d) return 0;
    if (d->deallocate || d->pad1 || !d->size ||
        (d->copy!=MACH_MSG_PHYSICAL_COPY && d->copy!=MACH_MSG_VIRTUAL_COPY))
        return MACH_SEND_INVALID_TYPE;
    if (d->size>OOL_LIMIT) return MACH_SEND_TOO_LARGE;
    *extra=d->size;
    return 0;
}
static int snapshot_ool(mach_msg_header_t *copy,unsigned size,unsigned extra) {
    unsigned n;
    int err=ool_size(copy,size,&n);
    if (err || n!=extra) return err ? err : MACH_SEND_INVALID_TYPE;
    if (!extra) return 0;
    mach_msg_ool_descriptor_t *d=ool_tail(copy,size);
    mach_vm_address_t from=(uintptr_t)d->address;
    mach_vm_size_t copied=0;
    if (!from || from>UINT64_MAX-extra ||
        mach_vm_read_overwrite(mach_task_self(),from,extra,(uintptr_t)copy+size,&copied) ||
        copied!=extra) return MACH_SEND_INVALID_MEMORY;
    d->address=NULL;
    d->copy=MACH_MSG_VIRTUAL_COPY;
    return 0;
}
