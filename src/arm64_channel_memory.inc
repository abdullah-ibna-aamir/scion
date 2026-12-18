// Bounded parent-owned memory grants. Neither the initial request nor
// a later child message can name a Windows handle or target process.
constexpr unsigned brokerBudget = 272u*1024*1024;
constexpr uint32_t ticketMask = 0x3fffffffu;
static void service_allocations(Link &link) {
    auto &a=link.frame->request;
    auto &r=link.grants->response;
    const unsigned serial=readCounter(a.serial);
    if (!serial || serial!=r.serial+1 || !link.alive()) return;
    const unsigned size=readCounter(a.bytes), rights=readCounter(a.rights);
    r.allocation=nullptr;
    r.ticket=0;
    unsigned slot=max_sections;
    uint64_t allocated=0;
    for (unsigned i=0;i<max_sections;++i) {
        auto &s=link.broker[i];
        if (s.file && s.ticket==readCounter(a.released[i])) {
            CloseHandle(s.file);
            s.file=nullptr;
            s.ticket=0;
        }
        if (!s.file) slot=i;
        else allocated+=s.bytes;
    }
    if (slot<max_sections && link.lastTicket<ticketMask && size && !(size&16383u) &&
        allocated+size<=brokerBudget && (rights==1 || rights==3)) {
        HANDLE local=CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,size,nullptr);
        if (local) {
            HANDLE remote=nullptr;
            DWORD access=SECTION_MAP_READ|SECTION_QUERY;
            if (rights&2) access|=SECTION_MAP_WRITE;
            if (DuplicateHandle(GetCurrentProcess(),local,link.peer,&remote,access,FALSE,0)) {
                auto &s=link.broker[slot];
                s.file=local;
                s.bytes=size;
                s.rights=rights;
                s.ticket=++link.lastTicket;
                r.slot=slot;
                r.ticket=s.ticket;
                r.allocation=remote;
            } else CloseHandle(local);
        }
    }
    writeCounter(r.serial,serial);
}

// No peer wait under either the channel mutex or memory table lock.
// Local allocation still works with no broker or when its pool is full.
HANDLE new_section(uint64_t size,unsigned rights,LeasePtr &lease) {
    if (!size || size>brokerBudget || (size&16383) || (rights!=1 && rights!=3)) return nullptr;
    static std::mutex allocationMutex;
    std::lock_guard<std::mutex> requestLock(allocationMutex);
    Ptr p;
    unsigned serial=0;
    uint64_t channel=0;
    {
        std::lock_guard<std::mutex> lock(mutex);
        for (auto &c:links) {
            if (c->server() || !c->active || !c->channel || !c->channelDest ||
                !c->grants || c->brokerTimeout || !c->alive() || c->output().closed ||
                readCounter(c->input().closed)) continue;
            if (p) return nullptr;
            p=c;
        }
        if (!p) return nullptr;
        auto &a=p->frame->request;
        serial=a.serial+1;
        if (!serial || a.serial!=readCounter(p->grants->response.serial)) return nullptr;
        channel=p->channel;
        // A moved name could still be pending in the channel. Release
        // expired leases only after the parent has consumed its queue.
        bool drained=p->output().written==readCounter(p->input().consumed);
        for (unsigned i=0;i<max_sections;++i) {
            auto &s=p->broker[i];
            a.released[i]=(drained && s.issued.expired()) ? s.ticket : 0;
        }
        a.bytes=(unsigned)size;
        a.rights=rights;
        writeCounter(a.serial,serial);
        SetEvent(p->outgoing);
    }
    auto &r=p->grants->response;
    auto deadline=GetTickCount64()+1000;
    for (unsigned i=0;readCounter(r.serial)!=serial;++i) {
        if (i<100) { YieldProcessor(); continue; }
        if (GetTickCount64()>=deadline || WaitForSingleObject(p->peer,0)!=WAIT_TIMEOUT ||
            WaitForSingleObject(p->revoked,0)!=WAIT_TIMEOUT) {
            std::lock_guard<std::mutex> lock(mutex);
            p->brokerTimeout=true;
            return nullptr;
        }
        Sleep(1);
    }
    if (!r.allocation || r.slot>=max_sections || !r.ticket || r.ticket>ticketMask) return nullptr;
    try { lease=std::make_shared<Lease>(Lease{channel,r.ticket,size}); }
    catch (...) { CloseHandle(r.allocation); return nullptr; }
    auto &s=p->broker[r.slot];
    s.ticket=r.ticket;
    s.issued=lease;
    return r.allocation;
}

// The tag combines a ticket with its requested protection. A companion
// entry can reduce access but cannot grant more rights than the broker.
static int send_child_memory(Link &link,ChannelMessage &msg,const void *bytes,unsigned size,bool bulkTail=false) {
    if (!link.active || link.server() || !link.channel) return -45;
    memcpy(msg.bytes,bytes,size);
    unsigned count=descriptors(msg.bytes,size);
    if (count<=unsigned(bulkTail)) return -45;
    count-=unsigned(bulkTail);
    uint32_t names[max_sections]{},tickets[max_sections]{};
    unsigned required[max_sections]{},moves[max_sections]{},index[max_sections]{},rights[max_sections]{},unique=0;
    for (unsigned i=0;i<count;++i) {
        Descriptor d;
        memcpy(&d,msg.bytes+28+i*sizeof(d),sizeof(d));
        if (d.kind || d.pad || d.pad2 || (d.name>>28)!=6 || (d.disposition!=17 && d.disposition!=19)) return -45;
        unsigned k=0;
        while (k<unique && names[k]!=d.name) ++k;
        if (k==unique) names[unique++]=d.name;
        index[i]=k;
        required[k]=moves[k]+1;
        if (d.disposition==17) ++moves[k];
    }
    int rc=native_platform::child_tickets(link.channel,unique,names,moves,required,tickets,rights);
    if (rc) return rc;
    for (unsigned i=0;i<count;++i) {
        unsigned k=index[i];
        Descriptor d{tickets[k]|(rights[k]<<30),0,0,17,0};
        memcpy(msg.bytes+28+i*sizeof(d),&d,sizeof(d));
    }
    return 0;
}
static int read_child_memory(Link &link,const ChannelMessage &,void *bytes,unsigned size,bool bulkTail=false) {
    if (!link.active || !link.server() || !link.channel) return -45;
    auto *data=static_cast<uint8_t *>(bytes); // parent-owned snapshot
    unsigned count=descriptors(data,size);
    if (count<=unsigned(bulkTail)) return -45;
    count-=unsigned(bulkTail);
    uint32_t tags[max_sections]{}, names[max_sections]{};
    unsigned aliases[max_sections]{}, index[max_sections]{}, rights[max_sections]{}, unique=0;
    HANDLE source[max_sections]{}, copies[max_sections]{};
    uint64_t sizes[max_sections]{};
    for (unsigned i=0;i<count;++i) {
        Descriptor d;
        memcpy(&d,data+28+i*sizeof(d),sizeof(d));
        unsigned ticket=d.name&ticketMask, requested=d.name>>30;
        if (!ticket || (requested!=1 && requested!=3) || d.kind || d.pad || d.pad2 || d.disposition!=17) return -45;
        unsigned k=0;
        while (k<unique && tags[k]!=d.name) ++k;
        if (k==unique) {
            for (auto &s:link.broker) {
                if (!s.file || s.ticket!=ticket || (requested & ~s.rights)) continue;
                source[k]=s.file;
                sizes[k]=s.bytes;
                break;
            }
            if (!source[k]) return -45;
            rights[k]=requested;
            tags[k]=d.name;
            ++unique;
        }
        ++aliases[k];
        index[i]=k;
    }
    for (unsigned i=0;i<unique;++i) {
        DWORD access=SECTION_MAP_READ|SECTION_QUERY;
        if (rights[i]&2) access|=SECTION_MAP_WRITE;
        if (!DuplicateHandle(GetCurrentProcess(),source[i],GetCurrentProcess(),copies+i,access,FALSE,0)) {
            for (unsigned j=0;j<i;++j) CloseHandle(copies[j]);
            return -12;
        }
    }
    if (!native_platform::ipc_import_memory(unique,copies,sizes,rights,aliases,names)) {
        for (unsigned i=0;i<unique;++i) CloseHandle(copies[i]);
        return -12;
    }
    for (unsigned i=0;i<count;++i)
        memcpy(data+28+i*sizeof(Descriptor),names+index[i],sizeof(uint32_t));
    return 0;
}
