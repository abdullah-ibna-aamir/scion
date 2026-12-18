// The child may give its parent a single send right for callbacks.
// Only a slot index crosses the boundary. The child retains its own
// destination, and the parent issues a private token for the verified
// source link. Neither side can nominate a destination on a third link.
static unsigned lastCallback;
static bool callback_shape(const void *data,unsigned size,Descriptor &d) {
    if (descriptors((const uint8_t *)data,size)!=1) return false;
    memcpy(&d,(const uint8_t *)data+28,sizeof(d));
    return d.pad2==0x5352 && !d.pad && !d.kind && d.disposition==17;
}
static int prepare_callback(Link &link,ChannelMessage &msg,const void *data,unsigned size,Descriptor d) {
    if (link.server() || (d.name>>28)!=5 || link.callbackCount>=callbackLimit) return -45;
    unsigned slot=++link.callbackCount;
    auto &e=link.endpoints[routeLimit+slot];
    e.side=16;
    e.dest=d.name;
    e.callback=0x41000000u+slot;
    memcpy(msg.bytes,data,size);
    d.name=slot;
    memcpy(msg.bytes+28,&d,sizeof(d));
    return int(e.callback);
}
static int receive_callback(Link &link,void *data,Descriptor d) {
    if (!link.server() || !d.name || d.name>callbackLimit || lastCallback>=1024) return -45;
    auto &e=link.endpoints[routeLimit+d.name];
    if (e.callback) return -45;
    e.side=17;
    e.callback=0x42000000u+(++lastCallback);
    d.name=e.callback;
    memcpy((uint8_t *)data+28,&d,sizeof(d));
    TRACE("helper callback granted pid=%lu slot=%u\n",link.peerPid,lastCallback);
    return 0;
}
static unsigned callback_key(Link &link,uint64_t token) {
    if (token<=0x41000000u || token>0x42000400u) return 0;
    for (unsigned j=routeLimit+1;j<=routeLimit+callbackLimit;++j)
        if (link.endpoints[j].callback==token) return j;
    return 0;
}
static int callback_op(Link &link,unsigned key,unsigned op) {
    uint32_t &status=link.server() ? link.grants->closedRoutes[key] : link.frame->closedRoutes[key];
    if (op==4) {
        if (!link.alive()) return 0;
        uint32_t &remote=link.server() ? link.frame->closedRoutes[key] : link.grants->closedRoutes[key];
        return (~readCounter(remote))&3;
    }
    if (op==2 || op==3) {
        writeCounter(status,readCounter(status)|(op==2?1:2));
        SetEvent(link.outgoing);
        return 0;
    }
    return -22;
}
