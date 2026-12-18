// Route only the exact grant pair created by this parent. Read the
// untrusted envelope once and never use it to select a local guest port.
static int forward_route(Link &link,const ChannelMessage &msg,unsigned key,
                         unsigned size,unsigned extra,void *buffer,unsigned maximum) {
    if (!key || key>routeCount || size<24 || size>capacity || size%4 ||
        extra>bulkCapacity || size+extra>maximum) return -45;
    auto &r=routes[key];
    if (r.mate && link.channel!=r.sender) return -45;
    bool direct=r.mate ? r.sendSide : link.channel==r.sender;
    if (!direct && link.channel!=r.receiver) return -45;
    if (!r.receiver || !r.sender) return 0;
    unsigned handshake=msg.handshake;
    if (handshake && (!direct || r.answered || extra)) return -45;
    Link *dst=leg(direct?r.receiver:r.sender);
    if (dst && (direct || r.answered)) {
        auto *snapshot=static_cast<uint8_t *>(buffer);
        memcpy(snapshot,msg.bytes,size);
        bool complex=header(snapshot,size,complexBit);
        if (handshake && complex) return -45;
        if (!complex && (!header(snapshot,size) || extra)) return -45;
        if (extra) {
            if (!bulk_shape(snapshot,size,extra)) return -45;
            memcpy(snapshot+size,link.frame->bulk,extra);
        }
        unsigned n=0;
        uint32_t names[max_sections]{};
        if (complex && (!extra || descriptors(snapshot,size)>1)) {
            // Validate all section tickets against the sender's own
            // parent-issued grants. Child-provided file handles, identity
            // ports and nested routes cannot enter the outgoing batch.
            int grant=read_child_memory(link,msg,snapshot,size,extra!=0);
            if (grant) return grant;
            n=descriptors(snapshot,size)-(extra!=0);
            for (unsigned i=0;i<n;++i)
                memcpy(names+i,snapshot+28+i*sizeof(Descriptor),sizeof(uint32_t));
            if (!native_platform::relay_take(names,n)) {
                native_platform::ipc_drop_queued(names,n);
                return -12;
            }
        }
        int rc=send_channel(*dst,snapshot,size,handshake,complex,extra,r.mate?r.mate:key,link.peerPid);
        if (rc && n) native_platform::relay_release(names,n);
        if (rc==-35) return 0;
        if (rc && rc!=-2) return rc;
        if (!rc && handshake) {
            r.answered=true;
            if (r.mate) routes[r.mate].answered=true;
        }
    }
    auto &out=link.output();
    writeCounter(out.consumed,out.consumed+1);
    return -100; // consumed internally, poll again
}
