// A parent can split one fresh local port across two of its own helpers.
// The two grants may arrive in either order.
// The host stores both link identities privately and accepts no destination
// PID or Mach name chosen by either peer.
struct Route {
    uint32_t name = 0;
    uint64_t sender = 0, receiver = 0;
    bool answered = false;
    unsigned mate = 0;
    bool sendSide = false;
};
static Route routes[routeLimit+1];
static unsigned routeCount;
static unsigned route_index(uint64_t token) {
    return token>routeBase && token<=routeBase+routeLimit ? unsigned(token-routeBase) : 0;
}
static int prepare_route(Link &link,Descriptor &d,unsigned &key) {
    if (key || !link.server() || !link.active || !link.channel || d.kind || d.pad ||
        (d.name>>28)!=5 || d.pad2!=0x5352) return -45;
    for (unsigned i=1;i<=routeCount;++i) {
        const auto &r=routes[i];
        if (r.name!=d.name || (r.sender && r.receiver)) continue;
        if (r.sender ? d.disposition!=16 : d.disposition!=17) return -22;
        // Two independent Mojo channels may terminate in one helper.
        // Use distinct local tickets for the two halves of that pair.
        if (r.sender==link.channel || r.receiver==link.channel) {
            if (routeCount==routeLimit) return -45;
            key=routeCount+1;
            return 0;
        }
        key=i;
        return 0;
    }
    if ((d.disposition!=17 && d.disposition!=16) || routeCount==routeLimit) return -45;
    key=routeCount+1;
    return 0;
}
static void activate_route(Link &link,unsigned key,uint32_t name,unsigned side) {
    auto &route=routes[key];
    if (key>routeCount) {
        routeCount=key;
        route.name=name;
        route.sendSide=side==17;
        for (unsigned j=1;j<key;++j) {
            auto &other=routes[j];
            if (other.name!=name || (other.sender && other.receiver) ||
                (other.sender!=link.channel && other.receiver!=link.channel)) continue;
            route.mate=j;
            other.mate=key;
            route.sender=route.receiver=other.sender=other.receiver=link.channel;
            break;
        }
    }
    (side==17 ? route.sender : route.receiver)=link.channel;
    if (route.sender && route.receiver) SetEvent(changed());
    TRACE("helper route %u leg=%s pid=%lu\n",key,side==16?"receive":"send",link.peerPid);
}
static int64_t route_op(Link &link,unsigned key,unsigned op,uint32_t arg) {
    auto &e=link.endpoints[key];
    if (!e.side || link.server()) return -22;
    if (op==1 && arg && (!e.dest || e.dest==arg)) {
        e.dest=arg;
        SetEvent(changed());
        return 0;
    }
    if (op==2 || op==3) {
        auto &status=link.frame->closedRoutes[key];
        writeCounter(status,readCounter(status)|(op==2?1:2));
        SetEvent(link.outgoing);
        return 0;
    }
    if (op==4) return link.alive() ? (~readCounter(link.grants->closedRoutes[key]))&3 : 0;
    return -22;
}
static Link *leg(uint64_t channel) {
    if (!channel) return nullptr;
    for (auto &p:links)
        if (p->server() && p->channel==channel && p->active && p->alive()) return p.get();
    return nullptr;
}
static void publish_route_status() {
    for (unsigned i=1;i<=routeCount;++i) {
        auto &r=routes[i];
        Link *a=leg(r.sender),*b=leg(r.receiver);
        if (r.mate) {
            if (a) writeCounter(a->grants->closedRoutes[i],readCounter(a->frame->closedRoutes[r.mate])&3);
            continue;
        }
        if (a && r.receiver) writeCounter(a->grants->closedRoutes[i],b?(readCounter(b->frame->closedRoutes[i])&3):3);
        if (b && r.sender) writeCounter(b->grants->closedRoutes[i],a?(readCounter(a->frame->closedRoutes[i])&3):3);
    }
}
