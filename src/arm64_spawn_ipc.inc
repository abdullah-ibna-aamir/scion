/* Private request/reply transport for the native Scion parent and its
 * direct Mach-O child. Never grant handles through a global named object.
 * A process stores its own destination names, send-once tokens and lifetimes.
 * Only bounded, untrusted inline data crosses the mapping. */
#include <memory>
namespace spawn_ipc {
constexpr unsigned max_services = 4, max_links = 16, capacity = 65536;
static_assert(1 + 3*max_links <= MAXIMUM_WAIT_OBJECTS);
enum : LONG { Empty, Request, InService, Reply, Abandoned };
struct Frame {
    volatile LONG state;
    volatile uint32_t size, wantsReply;
    uint8_t bytes[capacity];
};
static LONG state(Frame *frame) { return InterlockedCompareExchange(&frame->state,Empty,Empty); }
struct Service {
    std::string name;
    uint32_t port;
    uint64_t generation;
};
struct Link {
    HANDLE section = nullptr, incoming = nullptr, outgoing = nullptr;
    HANDLE revoked = nullptr, peer = nullptr;
    Frame *frame = nullptr;
    Service service{};
    uint64_t remote = 0, reply = 0;
    uint32_t users = 0, localReply = 0;
    bool server() const { return service.port != 0; }
    bool alive() const {
        return WaitForSingleObject(peer, 0) == WAIT_TIMEOUT &&
               WaitForSingleObject(revoked, 0) == WAIT_TIMEOUT;
    }
    bool drainable() const {
        // A message already committed to the receiver's queue may outlive
        // its sender. Explicit revocation always takes precedence.
        if (WaitForSingleObject(revoked,0) != WAIT_TIMEOUT) return false;
        LONG phase = state(frame);
        return server() ? (phase == Request && !frame->wantsReply && !reply)
                        : (phase == Reply && localReply);
    }
    ~Link() {
        if (frame) UnmapViewOfFile(frame);
        for (HANDLE h : {section,incoming,outgoing,revoked,peer}) if (h) CloseHandle(h);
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
    std::string map = "SCION_SPAWN_IPC=v1;";
    for (const auto &s : published) {
        auto c = std::make_shared<Link>();
        c->service = s;
        c->section = CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,sizeof(Frame),nullptr);
        c->incoming = CreateEventW(nullptr,FALSE,FALSE,nullptr);
        c->outgoing = CreateEventW(nullptr,FALSE,FALSE,nullptr);
        c->revoked = CreateEventW(nullptr,TRUE,FALSE,nullptr);
        if (!c->section || !c->incoming || !c->outgoing || !c->revoked) return false;
        c->frame = (Frame *)MapViewOfFile(c->section,FILE_MAP_READ|FILE_MAP_WRITE,0,0,sizeof(Frame));
        if (!c->frame) return false;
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
            !grant(c->revoked,SYNCHRONIZE) || !grant(GetCurrentProcess(),SYNCHRONIZE)) return false;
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
        if (it == published.end() || !DuplicateHandle(GetCurrentProcess(),child,GetCurrentProcess(),
                                                      &c->peer,SYNCHRONIZE,FALSE,0)) {
            SetEvent(c->revoked);
            continue;
        }
        links.push_back(c);
    }
    SetEvent(changed());
}
static bool header(const void *bytes, unsigned size) {
    if (!bytes || size < 24 || size > capacity) return false;
    uint32_t fields[5];
    memcpy(fields,bytes,sizeof(fields));
    return !fields[0] && fields[1]==size && !fields[2] && !fields[3] && !fields[4];
}
}

// Consumed by host.cpp before any guest code starts or sees the environment.
bool import_spawn_ipc(const char *map) {
    using namespace spawn_ipc;
    if (!map || strncmp(map,"v1;",3) || !changed()) return false;
    map += 3;
    std::set<HANDLE> seen;
    while (*map) {
        const char *end = strchr(map,':');
        if (!end || end-map >= 128 || links.size() >= max_services) return false;
        auto c = std::make_shared<Link>();
        c->service.name.assign(map,end-map);
        if (!validName(c->service.name)) return false;
        map = end;
        for (HANDLE *field : {&c->section,&c->incoming,&c->outgoing,&c->revoked,&c->peer}) {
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
        c->frame = (Frame *)MapViewOfFile(c->section,FILE_MAP_READ|FILE_MAP_WRITE,0,0,sizeof(Frame));
        if (!c->frame) return false;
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
    if (!header(bytes,size)) return -45;
    std::lock_guard<std::mutex> lock(mutex);
    purge();
    for (auto &c : links) {
        if (token != c->remote && token != c->reply) continue;
        if (!c->alive()) return -2;
        Frame *frame = c->frame;
        if (c->server()) {
            if (localReply) return -45;
            if (state(frame) != InService) return -2;
            c->reply = 0;
        } else {
            if (state(frame) != Empty || c->localReply) return -35;
            c->localReply = localReply;
        }
        memcpy(frame->bytes,bytes,size);
        frame->size = size;
        frame->wantsReply = localReply != 0;
        InterlockedExchange(&frame->state,c->server() ? Reply : Request);
        return SetEvent(c->outgoing) ? 0 : -5;
    }
    return -2;
}

extern "C" int scion_ipc_receive(uint32_t *dest, void *bytes, uint32_t maxSize, uint64_t *replyToken, uint32_t timeout) {
    using namespace spawn_ipc;
    if (!dest || !bytes || !replyToken || !maxSize) return -22;
    *dest = 0; *replyToken = 0;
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
