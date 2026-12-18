/* Private request/reply transport for the native Scion parent and its
 * direct Mach-O child. Never grant handles through a global named object.
 * A process stores its own destination names, send-once tokens and lifetimes.
 * Only bounded, untrusted inline data crosses the bidirectional mapping.
 * All replies use a separate parent-authored page, read-only in the child. */
#include <memory>
namespace native_platform {
int ipc_export_memory(HANDLE, unsigned, const uint32_t *, const unsigned *, const unsigned *, const unsigned *,
                      HANDLE *, uint64_t *, unsigned *, volatile LONG *);
void ipc_drop_queued(const uint32_t *,unsigned);
bool ipc_import_memory(unsigned, const HANDLE *, const uint64_t *, const unsigned *,
                       const unsigned *, uint32_t *);
}
namespace spawn_ipc {
constexpr unsigned max_services = 4, max_links = 16, capacity = 65536;
static_assert(1 + 3*max_links <= MAXIMUM_WAIT_OBJECTS);
enum : LONG { Empty, Request, InService, Reply, Abandoned };
constexpr uint32_t complexBit = 0x80000000u;
constexpr unsigned max_sections = 64;
constexpr unsigned slots = 8;
struct ChannelMessage {
    uint32_t size, handshake, memory;
    uint8_t bytes[capacity];
};
// Each side writes its own lane only. A child cannot select the parent's
// destination, nominate a handle, or supply a parent-authored message.
struct Lane {
    uint32_t written, consumed, closed;
    ChannelMessage messages[slots];
};
static uint32_t readCounter(const uint32_t &n) { return __atomic_load_n(&n,__ATOMIC_ACQUIRE); }
static void writeCounter(uint32_t &n,uint32_t value) { __atomic_store_n(&n,value,__ATOMIC_RELEASE); }
struct SectionGrant {
    volatile LONG issued;
    HANDLE sections[max_sections];
    uint64_t sizes[max_sections];
    unsigned rights[max_sections];
};
struct GrantPage {
    uint64_t serial;
    volatile LONG issued;
    uint32_t size;
    HANDLE sections[max_sections];
    uint64_t sizes[max_sections];
    unsigned rights[max_sections];
    uint8_t bytes[capacity];
    uint32_t initial;
    Lane lane;
    SectionGrant batches[slots];
};
struct Frame {
    volatile LONG state;
    volatile uint32_t size, wantsReply;
    uint8_t bytes[capacity];
    Lane lane;
};
static LONG state(Frame *frame) { return InterlockedCompareExchange(&frame->state,Empty,Empty); }
struct Service {
    std::string name;
    uint32_t port;
    uint64_t generation;
};
struct Link {
    HANDLE section = nullptr, incoming = nullptr, outgoing = nullptr;
    HANDLE revoked = nullptr, peer = nullptr, manifest = nullptr;
    Frame *frame = nullptr;
    GrantPage *grants = nullptr;
    uint64_t serial = 0;
    bool failed = false;
    Service service{};
    uint64_t remote = 0, reply = 0;
    uint32_t users = 0, localReply = 0;
    uint64_t channel = 0;
    uint32_t channelDest = 0;
    bool active = false;
    // Queue migration is a transaction. Until it commits, even the
    // prospective recipient must not see queued bytes or local names.
    std::unique_ptr<Lane> staged;
    unsigned queuedCount = 0;
    uint32_t queuedNames[max_sections]{};
    Lane &output() { return server() ? grants->lane : frame->lane; }
    Lane &input() { return server() ? frame->lane : grants->lane; }
    bool messagesRemain() const {
        if (!active || !channelDest) return false;
        const auto &in=server() ? frame->lane : grants->lane;
        const auto &out=server() ? grants->lane : frame->lane;
        unsigned n=readCounter(in.written)-out.consumed;
        return !(out.closed&1) && n && n<=slots;
    }
    void discardQueued() {
        if (queuedCount) native_platform::ipc_drop_queued(queuedNames,queuedCount);
        queuedCount = 0;
        if (!active || server() || !grants || !frame) return;
        // The recipient alone closes its own unconsumed grants, using
        // only parent-authored metadata in its read-only mapping.
        auto &own=output();
        unsigned end=readCounter(input().written);
        while (end-own.consumed && end-own.consumed<=slots) {
            unsigned slot=own.consumed%slots;
            if (input().messages[slot].memory) {
                const auto &batch=grants->batches[slot];
                unsigned n=(unsigned)__atomic_load_n(&batch.issued,__ATOMIC_ACQUIRE);
                if (n<=max_sections) for (unsigned i=0;i<n;++i) CloseHandle(batch.sections[i]);
            }
            writeCounter(own.consumed,own.consumed+1);
        }
    }
    // Kept out of the peer-writable Frame, including for a final queued
    // message read after the sender exits.
    DWORD peerPid = 0;
    bool server() const { return service.port != 0; }
    bool alive() const {
        return !failed && WaitForSingleObject(peer, 0) == WAIT_TIMEOUT &&
               WaitForSingleObject(revoked, 0) == WAIT_TIMEOUT;
    }
    bool drainable() const {
        // A message already committed to the receiver's queue may outlive
        // its sender. Explicit revocation always takes precedence.
        if (failed || WaitForSingleObject(revoked,0) != WAIT_TIMEOUT) return false;
        if (messagesRemain()) return true;
        LONG phase = state(frame);
        return server() ? (phase == Request && !frame->wantsReply && !reply)
                        : (phase == Reply && localReply);
    }
    ~Link() {
        discardQueued();
        if (grants) {
            // Unconsumed grants, including a partial batch on revocation,
            // are closed only in the owner process. The sender must never
            // close a handle by a possibly reused number in another process.
            if (!server() && grants->serial > serial) {
                LONG n = __atomic_load_n(&grants->issued,__ATOMIC_ACQUIRE);
                for (LONG i=0; i<n && i<(LONG)max_sections; ++i) {
                    HANDLE h = grants->sections[i];
                    DWORD flags;
                    if (!GetHandleInformation(h,&flags) || (flags & HANDLE_FLAG_INHERIT) ||
                        h == manifest || h == section) continue;
                    void *view = MapViewOfFile(h,FILE_MAP_READ,0,0,1);
                    if (view) { UnmapViewOfFile(view); CloseHandle(h); }
                }
            }
            UnmapViewOfFile(grants);
        }
        if (frame) UnmapViewOfFile(frame);
        for (HANDLE h : {section,incoming,outgoing,revoked,peer,manifest}) if (h) CloseHandle(h);
    }
};
using Ptr = std::shared_ptr<Link>;
static std::vector<Ptr> links;
static std::vector<Service> published;
static std::mutex mutex;
static uint64_t sequence = 0;
static uint64_t next() { return ++sequence; } // process-local identity only
static HANDLE changed() {
    static HANDLE h = CreateEventW(nullptr,FALSE,FALSE,nullptr);
    return h;
}
static void purge() {
    links.erase(std::remove_if(links.begin(),links.end(),[](const Ptr &c) {
        return !c->alive() && !c->drainable();
    }),links.end());
}
static bool validName(const std::string &name) {
    if (name.empty() || name.size() >= 128) return false;
    for (unsigned char ch : name)
        if (!((ch>='0' && ch<='9') || (ch>='a' && ch<='z') || (ch>='A' && ch<='Z') ||
              ch == '.' || ch == '-' || ch == '_')) return false;
    return true;
}
static std::string readName(const char *s) {
    if (!s) return {};
    size_t len = strnlen(s,128);
    return len < 128 ? std::string(s,len) : std::string();
}

// Called under g_pmu. Never call a guest hook or wait for peer activity
// inside either lock. The generation is rechecked after CreateProcessW.
static bool prepare(std::vector<Ptr> &pending, SpawnHandles &granted, std::vector<std::string> &env) {
    std::lock_guard<std::mutex> lock(mutex);
    if (published.empty()) return true;
    purge();
    if (!changed() || links.size()+published.size()>max_links) return false;
    // An LPAC child cannot open the parent even for synchronization.
    // During native startup only, give it a query-limited process handle
    // for kernel PID verification. The child downgrades it before loading
    // a guest image. Ordinary launches retain wait-only inheritance.
    const bool isolated = getenv("SCION_PROBE_CONTAINER_SID") != nullptr;
    const DWORD peerAccess = SYNCHRONIZE | (isolated ? PROCESS_QUERY_LIMITED_INFORMATION : 0);
    std::string map = isolated ? "SCION_SPAWN_IPC=v3;" : "SCION_SPAWN_IPC=v2;";
    for (const auto &s : published) {
        auto c = std::make_shared<Link>();
        c->service = s;
        c->section = CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,sizeof(Frame),nullptr);
        c->manifest = CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,sizeof(GrantPage),nullptr);
        c->incoming = CreateEventW(nullptr,FALSE,FALSE,nullptr);
        c->outgoing = CreateEventW(nullptr,FALSE,FALSE,nullptr);
        c->revoked = CreateEventW(nullptr,TRUE,FALSE,nullptr);
        if (!c->section || !c->incoming || !c->outgoing || !c->revoked || !c->manifest) return false;
        c->frame = (Frame *)MapViewOfFile(c->section,FILE_MAP_READ|FILE_MAP_WRITE,0,0,sizeof(Frame));
        c->grants = (GrantPage *)MapViewOfFile(c->manifest,FILE_MAP_READ|FILE_MAP_WRITE,0,0,sizeof(GrantPage));
        if (!c->frame || !c->grants) return false;
        map += s.name;
        auto grant = [&](HANDLE source, DWORD access) {
            HANDLE h = nullptr;
            if (!DuplicateHandle(GetCurrentProcess(),source,GetCurrentProcess(),&h,access,TRUE,0)) return false;
            granted.handles.push_back(h);
            map += ":" + std::to_string((uintptr_t)h);
            return true;
        };
        // The child can signal only a new request. It cannot reset a
        // revocation or manipulate the parent process through these handles.
        if (!grant(c->section,FILE_MAP_READ|FILE_MAP_WRITE) ||
            !grant(c->outgoing,SYNCHRONIZE) || !grant(c->incoming,EVENT_MODIFY_STATE) ||
            !grant(c->revoked,SYNCHRONIZE) || !grant(GetCurrentProcess(),peerAccess) ||
            !grant(c->manifest,FILE_MAP_READ)) return false;
        map += ";";
        pending.push_back(c);
    }
    env.push_back(std::move(map));
    return true;
}
static void attach(std::vector<Ptr> &pending, HANDLE child) {
    if (pending.empty()) return;
    std::lock_guard<std::mutex> lock(mutex);
    for (auto &c : pending) {
        auto it = std::find_if(published.begin(),published.end(),[&](const Service &s) {
            return s.generation == c->service.generation;
        });
        c->peerPid = GetProcessId(child);
        // This target handle is parent-private and non-inheritable. It is
        // derived from CreateProcessW, never a PID supplied by the child.
        if (!c->peerPid || it == published.end() || !DuplicateHandle(GetCurrentProcess(),child,GetCurrentProcess(),
                                                      &c->peer,SYNCHRONIZE|PROCESS_DUP_HANDLE,FALSE,0)) {
            SetEvent(c->revoked);
            continue;
        }
        links.push_back(c);
    }
    SetEvent(changed());
}

// The inherited parent handle has SYNCHRONIZE only. Resolve our own OS
// parent then compare process objects to guard against stale IDs and startup
// maps referring to an unrelated process. No extra rights are inherited.
static DWORD verifiedParent(HANDLE peer) {
    // LLVM-MinGW's kernel32 import library lacks CompareObjectHandles.
    using Compare = BOOL (WINAPI *)(HANDLE, HANDLE);
    auto compare = reinterpret_cast<Compare>(
        GetProcAddress(GetModuleHandleW(L"kernelbase.dll"),"CompareObjectHandles"));
    if (!compare) return 0;
    HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
    if (snapshot == INVALID_HANDLE_VALUE) return 0;
    PROCESSENTRY32W entry{};
    entry.dwSize = sizeof(entry);
    DWORD pid = 0;
    if (Process32FirstW(snapshot,&entry)) do {
        if (entry.th32ProcessID == GetCurrentProcessId()) {
            pid = entry.th32ParentProcessID;
            break;
        }
    } while (Process32NextW(snapshot,&entry));
    CloseHandle(snapshot);
    if (!pid || pid == GetCurrentProcessId()) return 0;
    HANDLE parent = OpenProcess(SYNCHRONIZE,FALSE,pid);
    if (!parent) return 0;
    BOOL match = compare(parent,peer);
    CloseHandle(parent);
    return match ? pid : 0;
}

// No process enumeration or OpenProcess in an AppContainer. Query only
// the current process's kernel-reported parent ID, then compare it to the
// inherited process object, never a caller-supplied PID. A live handle
// inherited at creation identifies an object that predates the child.
static DWORD verifiedIsolatedParent(HANDLE &peer) {
    struct BasicInfo {
        LONG exitStatus;
        void *peb;
        ULONG_PTR affinity;
        LONG priority;
        ULONG_PTR pid, parentPid;
    } info{};
    static_assert(sizeof(BasicInfo)==48);
    using Query = LONG (WINAPI *)(HANDLE,ULONG,void *,ULONG,ULONG *);
    auto query = reinterpret_cast<Query>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"),
                                                       "NtQueryInformationProcess"));
    HANDLE self = GetCurrentProcess();
    ULONG n = 0;
    DWORD pid = GetProcessId(peer);
    if (!pid || pid == GetCurrentProcessId() || !query ||
        query(self,0,&info,sizeof(info),&n) != 0 || n != sizeof(info) ||
        info.pid != GetCurrentProcessId() || info.parentPid != pid ||
        WaitForSingleObject(peer,0) != WAIT_TIMEOUT) return 0;
    HANDLE waitOnly = nullptr;
    if (!DuplicateHandle(self,peer,self,&waitOnly,SYNCHRONIZE,FALSE,0)) return 0;
    if (!CloseHandle(peer)) {
        CloseHandle(waitOnly);
        return 0;
    }
    peer = waitOnly;
    return pid;
}
static bool header(const void *bytes, unsigned size, uint32_t bits = 0) {
    if (!bytes || size < 24 || size > capacity) return false;
    uint32_t fields[5];
    memcpy(fields,bytes,sizeof(fields));
    return fields[0]==bits && fields[1]==size && !fields[2] && !fields[3] && !fields[4];
}

// Equivalent to a 24-byte Darwin message header, a 4-byte descriptor
// count and packed 12-byte mach_msg_port_descriptor_t entries.
struct Descriptor {
    uint32_t name, pad;
    uint16_t pad2;
    uint8_t disposition, kind;
};
static_assert(sizeof(Descriptor)==12);
static unsigned descriptors(const uint8_t *bytes, unsigned size) {
    if (size < 28 || size % 4 || !header(bytes,size,complexBit)) return 0;
    uint32_t n;
    memcpy(&n,bytes+24,sizeof(n));
    return n <= max_sections && n <= (size-28)/sizeof(Descriptor) ? n : 0;
}
static int grant_memory(Link &link, const void *bytes, unsigned size) {
    if (!link.server() || !link.reply || !link.grants || !link.peerPid) return -45;
    // Snapshot this process's own outgoing request, never the writable
    // inbound frame. Guest names are resolved before any rights are issued.
    std::unique_ptr<uint8_t[]> owned(new (std::nothrow) uint8_t[size]);
    if (!owned) return -12;
    memcpy(owned.get(),bytes,size);
    unsigned n = descriptors(owned.get(),size);
    if (!n) return -45;
    uint32_t names[max_sections]{};
    unsigned required[max_sections]{}, moves[max_sections]{}, queued[max_sections]{}, unique = 0;
    auto &grant = *link.grants;
    bool channel = link.channel && !link.active, found = false;
    unsigned pending = channel ? link.staged->written : 0;
    if (pending > slots) return -45;
    unsigned total = 0;
    for (unsigned j=0;j<=pending;++j) {
      auto msg = j ? link.staged->messages[j-1].bytes : owned.get();
      auto len = j ? link.staged->messages[j-1].size : size;
      if (j && header(msg,len)) continue;
      unsigned count = descriptors(msg,len);
      if (!count || (total+=count)>max_sections) return -45;
      for (unsigned i=0; i<count; ++i) {
        auto ptr = msg+28+sizeof(Descriptor)*i;
        Descriptor d;
        memcpy(&d,ptr,sizeof(d));
        if (!d.kind && d.disposition == 16 && !j && channel && !found && d.name && d.name <= 1024 &&
            !d.pad && !d.pad2) {
            found = true;
            continue; // name carries a queue limit only, never a guest port
        }
        if (d.kind || (d.disposition != 17 && d.disposition != 19)) return -45;
        if ((d.name >> 28) != 6) return -22;
        unsigned slot = 0;
        while (slot < unique && names[slot] != d.name) ++slot;
        if (slot == unique) names[unique++] = d.name;
        if (j) ++queued[slot];
        else {
            required[slot] = moves[slot]+1;
            if (d.disposition == 17) ++moves[slot];
        }
        // Only slot indices and inline data cross the process boundary.
        d = Descriptor{slot,0,0,17,0};
        memcpy(ptr,&d,sizeof(d));
      }
    }
    if (found != channel) return -45;
    __atomic_store_n(&grant.issued,0,__ATOMIC_RELEASE);
    grant.serial = ++link.serial;
    grant.size = 0;
    int error = unique ? native_platform::ipc_export_memory(link.peer,unique,names,required,moves,queued,
            grant.sections,grant.sizes,grant.rights,&grant.issued) : 0;
    if (error) {
        // A partially issued batch never consumes a sender reference and
        // can never be delivered. Revoke the channel for receiver cleanup.
        if (grant.issued) SetEvent(link.revoked);
        return error;
    }
    memcpy(grant.bytes,owned.get(),size);
    grant.size = size;
    grant.initial = pending;
    if (channel) {
        for (unsigned i=0;i<pending;++i) {
            auto &source=link.staged->messages[i];
            memcpy(&grant.lane.messages[i],&source,offsetof(ChannelMessage,bytes)+source.size);
        }
        writeCounter(grant.lane.written,pending);
        link.staged.reset();
        link.active = true;
    }
    link.reply = 0;
    InterlockedExchange(&link.frame->state,Reply);
    SetEvent(link.outgoing); // the IPC worker also polls committed messages
    return 0;
}
static int take_reply(Link &link, uint32_t *dest, void *bytes, unsigned maxSize, uint32_t *senderPid,
                      uint64_t *token) {
    if (link.server() || !link.localReply || !link.grants) return -45;
    const auto &grant = *link.grants;
    unsigned unique = (unsigned)__atomic_load_n(&grant.issued,__ATOMIC_ACQUIRE);
    uint64_t serial = grant.serial;
    unsigned size = grant.size;
    if (unique > max_sections || serial <= link.serial || size > capacity) return -45;
    if (size > maxSize) return -40;
    if (!unique && header(grant.bytes,size)) {
        memcpy(bytes,grant.bytes,size);
    } else {
        unsigned n = descriptors(grant.bytes,size), aliases[max_sections]{}, indices[max_sections]{};
        unsigned pending=grant.initial, count=0;
        bool channel=false;
        if (!senderPid || !n || pending > slots) return -45;
        for (unsigned j=0;j<=pending;++j) {
          auto msg = j ? grant.lane.messages[j-1].bytes : grant.bytes;
          auto len = j ? grant.lane.messages[j-1].size : size;
          if (j && header(msg,len)) continue;
          unsigned nd=descriptors(msg,len);
          if (!nd) return -45;
          for (unsigned i=0; i<nd; ++i) {
            Descriptor d;
            memcpy(&d,msg+28+sizeof(d)*i,sizeof(d));
            if (!d.kind && !j && d.disposition==16 && !channel && !link.channel && d.name<=1024) {
                channel=true;
                indices[i]=max_sections;
                continue;
            }
            if (d.kind || d.disposition != 17 || d.name >= unique) return -45;
            if (j) {
                if (count>=max_sections) return -45;
                link.queuedNames[count++]=d.name;
            } else indices[i] = d.name;
            ++aliases[d.name];
          }
        }
        if (pending && !channel) return -45;
        uint32_t names[max_sections]{};
        if (unique && !native_platform::ipc_import_memory(unique,grant.sections,grant.sizes,grant.rights,aliases,names))
            return -12;
        memcpy(bytes,grant.bytes,size);
        for (unsigned i=0; i<n; ++i) if (indices[i]!=max_sections)
            memcpy((uint8_t *)bytes+28+sizeof(Descriptor)*i,&names[indices[i]],sizeof(uint32_t));
        if (channel) {
            for (unsigned i=0; i<count; ++i) link.queuedNames[i]=names[link.queuedNames[i]];
            link.queuedCount=count;
            *token=link.channel=next();
            link.active=true;
        }
    }
    link.serial = serial;
    *dest = link.localReply;
    if (senderPid) *senderPid = link.peerPid;
    link.localReply = 0;
    InterlockedExchange(&link.frame->state,Empty);
    return (int)size;
}

// Child descriptors can describe only the authenticated peer itself.
static bool identity_only(const uint8_t *bytes,unsigned size) {
    if (descriptors(bytes,size)!=1) return false;
    Descriptor d;
    memcpy(&d,bytes+28,sizeof(d));
    return d.name==0x203 && !d.pad && !d.pad2 && d.disposition==17 && !d.kind;
}
static int grant_live(Link &link,ChannelMessage &msg,unsigned slot) {
    unsigned n=descriptors(msg.bytes,msg.size);
    if (!n) return -45;
    uint32_t names[max_sections]{};
    unsigned required[max_sections]{}, moves[max_sections]{}, queued[max_sections]{}, unique=0;
    for (unsigned i=0;i<n;++i) {
        auto *ptr=msg.bytes+28+sizeof(Descriptor)*i;
        Descriptor d;
        memcpy(&d,ptr,sizeof(d));
        if (d.kind || (d.disposition!=17 && d.disposition!=19)) return -45;
        if ((d.name>>28)!=6) return -22;
        unsigned index=0;
        while (index<unique && names[index]!=d.name) ++index;
        if (index==unique) names[unique++]=d.name;
        required[index]=moves[index]+1;
        if (d.disposition==17) ++moves[index];
        d=Descriptor{index,0,0,17,0};
        memcpy(ptr,&d,sizeof(d));
    }
    auto &grant=link.grants->batches[slot];
    __atomic_store_n(&grant.issued,0,__ATOMIC_RELEASE);
    int rc=native_platform::ipc_export_memory(link.peer,unique,names,required,moves,queued,
        grant.sections,grant.sizes,grant.rights,&grant.issued);
    if (rc && grant.issued) {
        auto &lane=link.output();
        lane.messages[slot].size=0;
        writeCounter(lane.written,lane.written+1);
        SetEvent(link.revoked);
    }
    return rc;
}
static int send_channel(Link &link,const void *bytes,unsigned size,uint32_t handshake,bool complex) {
    if (!link.alive() || (readCounter(link.input().closed)&1)) return -2;
    auto &own=link.active ? link.output() : *link.staged;
    if (own.closed & 2) return -2;
    if (complex && !link.server() && !identity_only((const uint8_t *)bytes,size)) return -45;
    if (handshake && (!link.server() || link.active || handshake!=link.channelDest || own.written)) return -45;
    uint32_t used = own.written - (link.active ? readCounter(link.input().consumed) : 0);
    if (used>=slots) return -35;
    auto &msg=own.messages[own.written%slots];
    msg.memory=complex && link.active && link.server();
    if (msg.memory) {
        std::unique_ptr<ChannelMessage> copy(new (std::nothrow) ChannelMessage);
        if (!copy) return -12;
        copy->size=size;
        memcpy(copy->bytes,bytes,size);
        int rc=grant_live(link,*copy,own.written%slots);
        if (rc) return rc;
        memcpy(msg.bytes,copy->bytes,size);
    } else memcpy(msg.bytes,bytes,size);
    msg.size=size;
    msg.handshake=!!handshake;
    writeCounter(own.written,own.written+1);
    if (link.active) SetEvent(link.outgoing);
    return 0;
}
static int read_channel(Link &link,uint32_t *dest,void *bytes,unsigned maxSize,uint64_t *token,uint32_t *pid) {
    if (!link.active || !link.channelDest || !pid) return 0;
    auto &own=link.output();
    if (own.closed&1) return 0;
    unsigned pending=readCounter(link.input().written)-own.consumed;
    if (!pending) return 0;
    if (pending>slots) return -45;
    auto &msg=link.input().messages[own.consumed%slots];
    // Child-controlled bytes are copied once and checked in parent memory.
    unsigned size=msg.size;
    if (size<24 || size>capacity || size%4) return -45;
    if (size>maxSize) return -40;
    memcpy(bytes,msg.bytes,size);
    if (!header(bytes,size)) {
        if (link.server()) {
            if (!identity_only((const uint8_t *)bytes,size)) return -45;
            *pid=link.peerPid;
            *dest=link.channelDest;
            writeCounter(own.consumed,own.consumed+1);
            return (int)size;
        }
        unsigned n=descriptors((const uint8_t *)bytes,size);
        if (msg.memory) {
            auto &grant=link.grants->batches[own.consumed%slots];
            unsigned unique=(unsigned)__atomic_load_n(&grant.issued,__ATOMIC_ACQUIRE);
            if (!unique || !n || unique>n || n>max_sections) return -45;
            unsigned aliases[max_sections]{}, indices[max_sections]{};
            for (unsigned i=0;i<n;++i) {
                Descriptor d;
                memcpy(&d,(uint8_t *)bytes+28+sizeof(d)*i,sizeof(d));
                if (d.kind || d.disposition!=17 || d.name>=unique) return -45;
                indices[i]=d.name;
                ++aliases[d.name];
            }
            uint32_t names[max_sections]{};
            if (!native_platform::ipc_import_memory(unique,grant.sections,grant.sizes,grant.rights,aliases,names))
                return -12;
            for (unsigned i=0;i<n;++i)
                memcpy((uint8_t *)bytes+28+i*sizeof(Descriptor),names+indices[i],sizeof(uint32_t));
        } else {
            if (!n || n>link.queuedCount) return -45;
            for (unsigned i=0;i<n;++i)
                memcpy((uint8_t *)bytes+28+i*sizeof(Descriptor),link.queuedNames+i,sizeof(uint32_t));
            link.queuedCount-=n;
            memmove(link.queuedNames,link.queuedNames+n,link.queuedCount*sizeof(uint32_t));
        }
    }
    if (!link.server() && msg.handshake) *token=link.channel;
    *pid=link.peerPid;
    *dest=link.channelDest;
    writeCounter(own.consumed,own.consumed+1);
    return (int)size;
}
}

extern "C" int64_t scion_ipc_channel(uint64_t token,unsigned op,uint32_t arg) {
    using namespace spawn_ipc;
    std::lock_guard<std::mutex> lock(mutex);
    if (!token) return -22;
    for (auto &c:links) {
        if (op==5 && token==c->reply && c->server() && c->grants && !c->channel && c->alive()) {
            c->staged.reset(new (std::nothrow) Lane{});
            if (!c->staged) return -12;
            c->channelDest=arg;
            c->channel=next();
            return c->channel;
        }
        if (token!=c->channel) continue;
        if (op==6 && !c->active) {
            c->channel=0;
            c->channelDest=0;
            c->staged.reset();
            return 0;
        }
        if (!c->active) return op==4 ? 0 : -22;
        if (op==1 && !c->server() && arg && (!c->channelDest || c->channelDest==arg)) {
            c->channelDest=arg;
            SetEvent(changed());
            return 0;
        }
        auto &own=c->output();
        if (op==2 || op==3) {
            unsigned close=op==2 ? 1 : 2;
            if (op==2) {
                // An unread handshake owns the reverse send right.
                // Once dequeued, the guest manages that right separately.
                if (!c->server() && !own.consumed && readCounter(c->input().written) &&
                    c->input().messages[0].handshake) close|=2;
                c->discardQueued();
            }
            writeCounter(own.closed,own.closed|close);
            SetEvent(c->outgoing);
            return 0;
        }
        if (op==7) return c->server() && c->alive() ? (int64_t)c->peerPid : 0;
        if (op==4) {
            if (!c->alive()) return c->drainable() && c->messagesRemain() ? 2 : 0;
            unsigned closed = readCounter(c->input().closed);
            if (own.consumed!=readCounter(c->input().written)) closed &= ~2u;
            return (~closed)&3;
        }
    }
    return op==4 || op==7 ? 0 : -22;
}

// Consumed by host.cpp before any guest code starts or sees the environment.
bool import_spawn_ipc(const char *map) {
    using namespace spawn_ipc;
    if (!map || !changed()) return false;
    bool isolated = !strncmp(map,"v3;",3);
    bool version2 = isolated || !strncmp(map,"v2;",3);
    if (!version2 && strncmp(map,"v1;",3)) return false;
    map += 3;
    if (!*map) return false;
    std::set<HANDLE> seen;
    while (*map) {
        const char *end = strchr(map,':');
        if (!end || end-map >= 128 || links.size() >= max_services) return false;
        auto c = std::make_shared<Link>();
        c->service.name.assign(map,end-map);
        if (!validName(c->service.name)) return false;
        map = end;
        for (HANDLE *field : {&c->section,&c->incoming,&c->outgoing,&c->revoked,&c->peer,&c->manifest}) {
            if (!version2 && field == &c->manifest) break;
            if (*map++ != ':' || *map < '1' || *map > '9') return false;
            uintptr_t value = 0;
            while (*map >= '0' && *map <= '9') {
                unsigned digit = (unsigned)(*map++ - '0');
                if (value > (UINTPTR_MAX-digit)/10) return false;
                value = value*10 + digit;
            }
            HANDLE h = (HANDLE)value;
            DWORD flags;
            if (!seen.insert(h).second || !GetHandleInformation(h,&flags) || !(flags&HANDLE_FLAG_INHERIT) ||
                !SetHandleInformation(h,HANDLE_FLAG_INHERIT,0)) return false;
            *field = h;
        }
        if (*map++ != ';') return false;
        c->peerPid = isolated ? verifiedIsolatedParent(c->peer) : verifiedParent(c->peer);
        if (!c->peerPid || !c->service.name.ends_with("." + std::to_string(c->peerPid))) return false;
        c->frame = (Frame *)MapViewOfFile(c->section,FILE_MAP_READ|FILE_MAP_WRITE,0,0,sizeof(Frame));
        if (!c->frame) return false;
        if (version2) {
            void *writable = MapViewOfFile(c->manifest,FILE_MAP_WRITE,0,0,1);
            if (writable) { UnmapViewOfFile(writable); return false; }
            c->grants = (GrantPage *)MapViewOfFile(c->manifest,FILE_MAP_READ,0,0,sizeof(GrantPage));
            if (!c->grants) return false;
        }
        links.push_back(c);
    }
    return true;
}
extern "C" int scion_ipc_publish(const char *service, uint32_t port) {
    using namespace spawn_ipc;
    std::string name = readName(service);
    std::string suffix = "." + std::to_string(GetCurrentProcessId());
    if (!port || !validName(name) || name.size() <= suffix.size() || !name.ends_with(suffix)) return -22;
    std::lock_guard<std::mutex> lock(mutex);
    for (const auto &s : published) if (s.port == port || s.name == name) return -17;
    if (published.size() >= max_services || !changed()) return -24;
    published.push_back({name,port,next()});
    return 0;
}
extern "C" void scion_ipc_unpublish(uint32_t port) {
    using namespace spawn_ipc;
    if (!port) return;
    std::lock_guard<std::mutex> lock(mutex);
    published.erase(std::remove_if(published.begin(),published.end(),[&](const Service &s) {
        return s.port == port;
    }),published.end());
    for (auto &c : links) if (c->service.port == port) SetEvent(c->revoked);
    purge();
    SetEvent(changed());
}
extern "C" int scion_ipc_lookup(const char *service, uint64_t *remote) {
    using namespace spawn_ipc;
    if (!remote) return -22;
    *remote = 0;
    std::string name = readName(service);
    if (!validName(name)) return -2;
    std::lock_guard<std::mutex> lock(mutex);
    purge();
    for (auto &c : links) if (!c->server() && c->service.name == name && c->alive()) {
        if (c->users == UINT32_MAX) return -24;
        if (!c->users++) c->remote = next();
        *remote = c->remote;
        return 0;
    }
    return -2;
}
extern "C" int scion_ipc_live(uint64_t token) {
    using namespace spawn_ipc;
    if (!token) return 0;
    std::lock_guard<std::mutex> lock(mutex);
    purge();
    for (auto &c : links) if (c->remote == token || c->reply == token) return c->alive();
    return 0;
}
extern "C" void scion_ipc_close(uint64_t token) {
    using namespace spawn_ipc;
    if (!token) return;
    std::lock_guard<std::mutex> lock(mutex);
    purge();
    for (auto &c : links) {
        if (token == c->remote) {
            if (!--c->users) c->remote = 0;
            return;
        }
        if (token == c->reply) {
            c->reply = 0;
            InterlockedExchange(&c->frame->state,Abandoned);
            SetEvent(c->outgoing);
            return;
        }
    }
}
extern "C" int scion_ipc_send(uint64_t token, const void *bytes, uint32_t size, uint32_t localReply) {
    using namespace spawn_ipc;
    if (!token || !bytes) return -22;
    if (size > capacity) return -40;
    bool memory = header(bytes,size,complexBit);
    if (!memory && !header(bytes,size)) return -45;
    std::lock_guard<std::mutex> lock(mutex);
    purge();
    for (auto &c : links) {
        if (token==c->channel) return send_channel(*c,bytes,size,localReply,memory);
        if (token != c->remote && token != c->reply) continue;
        if (!c->alive()) return -2;
        Frame *frame = c->frame;
        if (c->server()) {
            if (localReply) return -45;
            if (state(frame) != InService) return -2;
            if (memory) return grant_memory(*c,bytes,size);
            // Even ordinary replies must not let client-writable bytes
            // acquire the OS-derived sender PID of the parent.
            auto &grant = *c->grants;
            __atomic_store_n(&grant.issued,0,__ATOMIC_RELEASE);
            grant.serial = ++c->serial;
            memcpy(grant.bytes,bytes,size);
            grant.size = size;
            c->reply = 0;
        } else {
            if (memory) return -45;
            if (state(frame) != Empty || c->localReply) return -35;
            c->localReply = localReply;
            memcpy(frame->bytes,bytes,size);
            frame->size = size;
            frame->wantsReply = localReply != 0;
        }
        InterlockedExchange(&frame->state,c->server() ? Reply : Request);
        return SetEvent(c->outgoing) ? 0 : -5;
    }
    return -2;
}

extern "C" int scion_ipc_receive_from(uint32_t *dest, void *bytes, uint32_t maxSize, uint64_t *replyToken,
                                      uint32_t timeout, uint32_t *senderPid) {
    using namespace spawn_ipc;
    if (!dest || !bytes || !replyToken || !maxSize) return -22;
    *dest = 0; *replyToken = 0;
    if (senderPid) *senderPid = 0;
    ULONGLONG deadline = GetTickCount64() + timeout;
    for (;;) {
        std::vector<Ptr> retain;
        HANDLE events[MAXIMUM_WAIT_OBJECTS] = {changed()};
        DWORD count = 1;
        {
            std::lock_guard<std::mutex> lock(mutex);
            purge();
            for (auto &c : links) {
                Frame *frame = c->frame;
                LONG phase = state(frame);
                if (!c->server() && phase == Reply && c->grants) {
                    int n = take_reply(*c,dest,bytes,maxSize,senderPid,replyToken);
                    if (n < 0 && n != -40) c->failed = true;
                    return n;
                }
                if (c->active) {
                    int n=read_channel(*c,dest,bytes,maxSize,replyToken,senderPid);
                    if (n<0 && n!=-40) { c->failed=true; if (c->server()) SetEvent(c->revoked); }
                    if (n) return n;
                }
                if (!c->server() && phase == Abandoned) {
                    c->localReply = 0;
                    InterlockedExchange(&frame->state,Empty);
                    continue;
                }
                if (phase != (c->server() ? Request : Reply)) continue;
                // Never accept peer-provided pointers, port numbers, rights,
                // audit data, or a changing length after checking bounds.
                uint32_t size = frame->size;
                if (size > capacity || size < 24 || (c->server() ? c->reply != 0 : !c->localReply)) {
                    if (c->server()) SetEvent(c->revoked);
                    else { c->localReply = 0; InterlockedExchange(&frame->state,Empty); }
                    return -45;
                }
                if (size > maxSize) return -40;
                memcpy(bytes,frame->bytes,size);
                if (!header(bytes,size)) {
                    if (c->server()) SetEvent(c->revoked);
                    else { c->localReply = 0; InterlockedExchange(&frame->state,Empty); }
                    return -45;
                }
                *dest = c->server() ? c->service.port : c->localReply;
                // Legacy writable v1 replies cannot supply trusted identity.
                if (senderPid && c->server()) *senderPid = c->peerPid;
                if (c->server() && frame->wantsReply) {
                    *replyToken = c->reply = next();
                    InterlockedExchange(&frame->state,InService);
                } else {
                    c->localReply = 0;
                    InterlockedExchange(&frame->state,Empty);
                }
                return (int)size;
            }
            if (!timeout) return 0;
            retain = links; // own the handles until the wait has completed
            for (auto &c : retain) {
                events[count++] = c->incoming;
                events[count++] = c->peer;
                events[count++] = c->revoked;
            }
        }
        ULONGLONG now = GetTickCount64();
        if (now >= deadline) return 0;
        DWORD wait = WaitForMultipleObjects(count,events,FALSE,(DWORD)(deadline-now));
        if (wait == WAIT_TIMEOUT) return 0;
        if (wait == WAIT_FAILED) return -5;
    }
}
extern "C" int scion_ipc_receive(uint32_t *dest, void *bytes, uint32_t maxSize, uint64_t *replyToken, uint32_t timeout) {
    return scion_ipc_receive_from(dest,bytes,maxSize,replyToken,timeout,nullptr);
}
