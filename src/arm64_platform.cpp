/* Narrow, fixed-arity Darwin entry points for the native Windows ARM64
 * host. No variadic or Objective-C calls across the host/guest ABI. */
#include "scion.h"
#include "arm64_platform.h"
#include "arm64_broker.h"
#include <mutex>
#include <atomic>
#include <algorithm>
#include <tlhelp32.h>
#include <wtsapi32.h>
#include "uibridge.h"
extern bool scion_worker_restricted();
extern uint64_t scion_kqueue_generation(int fd);
extern int64_t scion_pipe_readable(int fd);
extern int scion_route_reachable(const uint8_t *address);
extern uint64_t scion_child_watch_open(uint32_t pid);
extern int scion_child_watch_check(uint64_t id);
extern void scion_child_watch_close(uint64_t id);
extern "C" int scion_ipc_publish(const char *,uint32_t);
extern "C" void scion_ipc_unpublish(uint32_t);
extern "C" int scion_ipc_lookup(const char *,uint64_t *);
extern "C" int scion_ipc_send(uint64_t,const void *,uint32_t,uint32_t);
extern "C" int scion_ipc_receive(uint32_t *,void *,uint32_t,uint64_t *,uint32_t);
extern "C" int scion_ipc_receive_from(uint32_t *,void *,uint32_t,uint64_t *,uint32_t,uint32_t *);
extern "C" void scion_ipc_close(uint64_t);
extern "C" int scion_ipc_live(uint64_t);
extern "C" int64_t scion_ipc_channel(uint64_t,unsigned,uint32_t);
extern "C" int scion_fileport(int,unsigned,int);
extern void scion_install_addresses();
extern "C" int scion_file_msync(void *, size_t, int);
extern int scion_file_lock(int, int, void *);
extern int scion_fd_cloexec(int, int);
extern int64_t scion_tls(int, uint64_t, void *, size_t, size_t *);
extern int scion_caption_settings(int32_t *, unsigned);
extern int64_t scion_fsevents(int, uint64_t, const char *, void *, unsigned);
extern int scion_list_keyboards(MwKeyLayout *, unsigned);
extern int scion_policy_prepare(const void *,unsigned);
extern int scion_policy_enforce(const void *,unsigned);
extern int scion_deny_window_server(bool);
extern int scion_spelling(int, const wchar_t *, const wchar_t *, unsigned, wchar_t *, unsigned);
namespace native_platform {
// macOS CPU Security Mitigations are not optional scheduling hints.
// No way to request Apple's NOSMT/TECS policies on a Windows child.
static int spawn_cpu_security(const void *attr, uint32_t flags) {
    if (!attr || (flags & ~7u)) return 22;
    return flags ? 45 : 0;
}
// Darwin ends a thread's temporary priority depression on resumption.
// Limit the change to this thread and never raise a lower-priority caller.
static int scion_depressed_yield(uint32_t /*timeout_ms*/) {
    HANDLE t = GetCurrentThread();
    int old = GetThreadPriority(t);
    if (old == THREAD_PRIORITY_ERROR_RETURN) return 5;
    bool lower = old > THREAD_PRIORITY_BELOW_NORMAL;
    if (lower && !SetThreadPriority(t, THREAD_PRIORITY_BELOW_NORMAL)) return 5;
    SwitchToThread();
    if (lower && !SetThreadPriority(t, old)) return 5;
    return 0;
}
uint64_t power_open();
int power_wait(uint64_t id);
void power_close(uint64_t id);
// compiler-rt implements the same generic atomics ABI for non-lock-free sizes.
extern "C" void runtime_load(size_t,const void *,void *,int) asm("__atomic_load");
extern "C" void runtime_store(size_t,void *,const void *,int) asm("__atomic_store");
// Windows does not supply a Darwin SecTask or evaluate Apple entitlements.
// Report absence of that capability. Never fabricate identity or privileges.
static void *unavailable_task(void *) {
    TRACE("SecTaskCreateFromSelf: no Darwin signing identity on this host\n");
    return nullptr;
}
static uint64_t continuous_ns() {
    return (uint64_t)hc_clock(1, 0, 0, 0, 0, 0);
}
// The current Windows session supplies an aggregate last-input tick.
// Specific device histories and private synthetic sources are unavailable.
static double input_idle_seconds(int32_t state, uint32_t event) {
    LASTINPUTINFO info{sizeof(LASTINPUTINFO), 0};
    if ((state != 0 && state != 1) || event != 0xffffffffu || !GetLastInputInfo(&info)) return 0;
    // Both timestamps wrap modulo 2^32.
    DWORD elapsed = GetTickCount() - info.dwTime;
    return double(elapsed) / 1000.0;
}
// Return only the current session's lock and console flags. No names,
// account information or input events cross this interface.
static int current_session() {
    LPWSTR data = nullptr;
    DWORD bytes = 0;
    if (!WTSQuerySessionInformationW(WTS_CURRENT_SERVER_HANDLE, WTS_CURRENT_SESSION,
                                    WTSSessionInfoEx, &data, &bytes)) return -1;
    auto *info = reinterpret_cast<WTSINFOEXW *>(data);
    int flags = -1;
    if (bytes >= sizeof(*info) && info->Level == 1) {
        const auto &state = info->Data.WTSInfoExLevel1;
        if (state.SessionFlags == WTS_SESSIONSTATE_LOCK || state.SessionFlags == WTS_SESSIONSTATE_UNLOCK) {
            flags = state.SessionFlags == WTS_SESSIONSTATE_LOCK ? 1 : 0;
            if (state.SessionId == WTSGetActiveConsoleSessionId()) flags |= 2;
        }
    }
    WTSFreeMemory(data);
    return flags;
}
// Persistent clock service ports match the host/self convention in
// libSystem. The calendar clock counts from the Unix epoch.
static int clock_service(uint32_t host, int id, uint32_t *port) {
    if (!port || host != 0x303 || (id != 0 && id != 1)) return 4;
    *port = 0x505u + id;
    return 0;
}
static int clock_time(unsigned clock, uint32_t *ts) {
    if (!ts || (clock != 0x505 && clock != 0x506)) return 4;
    uint64_t ns = clock == 0x506 ? (uint64_t)hc_clock(0,0,0,0,0,0) : continuous_ns();
    ts[0] = (uint32_t)(ns / 1000000000);
    ts[1] = (uint32_t)(ns % 1000000000);
    return 0;
}
static int parent_pid() {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
    if (snap == INVALID_HANDLE_VALUE) return 0;
    PROCESSENTRY32W e{};
    e.dwSize = sizeof(e);
    int pid = 0;
    if (Process32FirstW(snap,&e)) do {
        if (e.th32ProcessID == GetCurrentProcessId()) {
            pid = (int)e.th32ParentProcessID;
            break;
        }
    } while (Process32NextW(snap,&e));
    CloseHandle(snap);
    return pid;
}
// LaunchServices assigns no other guest application to this process.
// No attribution is available for unrelated Windows processes.
static int responsible_pid(int pid) {
    if (pid == (int)GetCurrentProcessId()) return pid;
    return -1;
}
static int hostname(char *buf, size_t len) {
    if (!buf || !len) return -1;
    DWORD n = (DWORD)std::min<size_t>(len, MAXDWORD);
    return GetComputerNameExA(ComputerNameDnsHostname,buf,&n) ? 0 : -1;
}
static int signposts_enabled(void *) { return 0; }
// Return Darwin errors when the guest requests kernel scheduling guarantees
// Windows and the guest's user-space mutex implementation cannot supply.
static int mutex_protocol(void *attr, int value) {
    if (!attr || value < 0 || value > 2) return 22;
    TRACE("pthread_mutexattr_setprotocol(%d)\n",value);
    return value == 0 ? 0 : 45;
}
static int mutex_policy(void *attr, int value) {
    if (!attr || (value != 1 && value != 3)) return 22;
    return value == 3 ? 0 : 45;
}
static int set_scope(void *attr, int value) {
    if (!attr || (value != 1 && value != 2)) return 22;
    return value == 1 ? 0 : 45;
}
// Store the callbacks for the lifetime of this guest. fork() is unavailable
// on Windows. Neither posix_spawn nor CreateProcess runs fork callbacks.
struct ForkHandler { void *prepare, *parent, *child; };
static int atfork(void *prepare, void *parent, void *child) {
    static SRWLOCK lock = SRWLOCK_INIT;
    static std::vector<ForkHandler> handlers;
    AcquireSRWLockExclusive(&lock);
    int error = 0;
    try { handlers.push_back({prepare, parent, child}); } catch (...) { error = 12; }
    ReleaseSRWLockExclusive(&lock);
    return error;
}
static double elapsed(int64_t a,int64_t b) { return (double)a - (double)b; }
// VM_REGION_BASIC_INFO_64 from the Darwin SDK, packed to four-byte units.
#pragma pack(push,4)
struct BasicRegion {
    int protection, max_protection, inheritance, shared, reserved;
    uint64_t offset;
    int behavior;
    uint16_t wired, pad;
};
#pragma pack(pop)
static_assert(sizeof(BasicRegion) == 36);
static uint32_t self_task() {
    auto it = g_libsys->syms.find("_mach_task_self_");
    return it == g_libsys->syms.end() ? 0 : *(const uint32_t *)it->second;
}
// A guest identity port authenticates a peer's PID only. Older libSystem
// routines assume every task argument refers to the current process.
// Refuse a peer name before they can act on the caller's own VM instead.
template<int Slot,typename... Args> struct LocalTask {
    using Entry = int (*)(uint32_t,Args...);
    static inline Entry target = nullptr;
    static int invoke(uint32_t task,Args... args) {
        if (!task || task != self_task()) return 16;
        return target(task,args...);
    }
    static void guard(const char *symbol) {
        auto &symbols = g_libsys->syms;
        auto slot = symbols.find(symbol);
        if (slot == symbols.end() || slot->second == (uint64_t)&invoke) return;
        target = (Entry)slot->second;
        slot->second = (uint64_t)&invoke;
    }
};
using Remap = int (*)(uint32_t,uint64_t *,uint64_t,uint64_t,int,uint32_t,uint64_t,int,int *,int *,int);
static Remap original_remap;
static int local_remap(uint32_t dest,uint64_t *at,uint64_t size,uint64_t mask,int flags,
                       uint32_t source,uint64_t address,int copy,int *cur,int *maximum,int inherit) {
    if (!dest || dest != self_task() || source != dest) return 16;
    return original_remap(dest,at,size,mask,flags,source,address,copy,cur,maximum,inherit);
}
// There is no external Darwin task namespace. Return only the caller's
// existing name, never a Windows handle for an arbitrary PID or parent.
static int task_name(uint32_t owner, int pid, uint32_t *name) {
    if (!name) return 4;
    *name = 0;
    if (!owner || owner != self_task() || pid <= 0) return 4;
    if ((DWORD)pid != GetCurrentProcessId()) return 5;
    *name = owner;
    return 0;
}
// Translate scheduling hints for the current task only. Foreground work
// runs at normal Windows priority. Lower classes never elevate the process.
static std::mutex task_policy_mutex;
static int32_t task_category = 7;
static uint32_t task_qos[2]{};
static int set_task_policy(uint32_t task,int flavor,const uint32_t *values,unsigned count) {
    if (!task || task != self_task() || !values) return 4;
    std::lock_guard<std::mutex> lock(task_policy_mutex);
    if (flavor == 1) {
        if (count != 1) return 4;
        DWORD level;
        switch (*values) {
            case 0: case 1: case 6: case 7: level = NORMAL_PRIORITY_CLASS; break;
            case 2: case 8: level = BELOW_NORMAL_PRIORITY_CLASS; break;
            case 5: level = IDLE_PRIORITY_CLASS; break;
            default: return 46;
        }
        if (!SetPriorityClass(GetCurrentProcess(),level)) return 5;
        task_category = (int32_t)*values;
        return 0;
    }
    if (flavor != 8) return 46;
    if (count != 2) return 4;
    for (unsigned i=0; i<2; ++i) {
        unsigned tier = values[i] & 0xffff;
        if (values[i] && ((values[i] >> 16) != 0xff - i || tier < 1 || tier > 6)) return 4;
    }
    PROCESS_POWER_THROTTLING_STATE state{};
    state.Version = PROCESS_POWER_THROTTLING_CURRENT_VERSION;
    if (values[0] || values[1]) {
        state.ControlMask = PROCESS_POWER_THROTTLING_EXECUTION_SPEED;
        if ((values[0]&0xffff) >= 5 && (values[1]&0xffff) >= 5)
            state.StateMask = state.ControlMask;
    }
    if (!SetProcessInformation(GetCurrentProcess(),ProcessPowerThrottling,&state,sizeof(state))) return 5;
    task_qos[0] = values[0]; task_qos[1] = values[1];
    return 0;
}
static int get_task_policy(uint32_t task,int flavor,uint32_t *values,unsigned *count,int *defaults) {
    if (!task || task != self_task() || !values || !count || !defaults) return 4;
    std::lock_guard<std::mutex> lock(task_policy_mutex);
    if (flavor == 1 && *count >= 1) {
        values[0] = *defaults ? 7u : (uint32_t)task_category;
        *count = 1;
    } else if (flavor == 8 && *count >= 2) {
        values[0] = *defaults ? 0 : task_qos[0];
        values[1] = *defaults ? 0 : task_qos[1];
        *count = 2;
    } else return flavor == 1 || flavor == 8 ? 4 : 46;
    return 0;
}
static int region64(uint32_t task, uint64_t *address, uint64_t *length, int flavor,
                    BasicRegion *info, unsigned *count, uint32_t *object) {
    if (!task || task != self_task() || !address || !length || !count || !info) return 4;
    if ((flavor != 9 && flavor != 10) || *count < 9) return 4;
    uint64_t cursor = *address;
    MEMORY_BASIC_INFORMATION mi{};
    while (VirtualQuery((void *)cursor, &mi, sizeof mi)) {
        uint64_t next = (uint64_t)mi.BaseAddress + mi.RegionSize;
        if (next <= cursor) break;
        uint64_t lo, hi;
        int prot;
        if (mi.State == MEM_COMMIT && host_mem_query(cursor,&lo,&hi,&prot)) {
            *address = lo;
            *length = hi - lo;
            *info = {prot, prot, 1, mi.Type == MEM_MAPPED, 0,
                     lo - (uint64_t)mi.AllocationBase, 0, 0, 0};
            *count = 9;
            if (object) *object = 0;
            return 0;
        }
        cursor = next;
    }
    return 1; // KERN_INVALID_ADDRESS
}
struct DarwinName { char os[256], node[256], release[256], version[256], machine[256]; };
static int guest_uname(DarwinName *info) {
    if (!info) return -1;
    // Same Darwin personality as Scion's sysctl and NSProcessInfo.
    *info = {"Darwin", "localhost", "23.6.0", "Scion compatibility host on Windows ARM64", "arm64"};
    hostname(info->node, sizeof info->node);
    return 0;
}
using SysByName = int (*)(const char*,void*,size_t*,void*,size_t);
static SysByName guest_sysbyname;
int guest_error(int n) {
    auto it = g_libsys->syms.find("___error");
    if (it != g_libsys->syms.end()) *reinterpret_cast<int *(*)()>(it->second)() = n;
    return -1;
}
struct ResourceLimit { uint64_t current, maximum; };
static int (*original_get_limit)(int,ResourceLimit *);
static int (*original_set_limit)(int,const ResourceLimit *);
static constexpr uint64_t darwin_infinite = 0x7fffffffffffffffULL;
static int get_limit(int resource, ResourceLimit *out) {
    if (!out) return guest_error(14);
    if ((resource & ~0x1000) == 5) {
        // Darwin RLIMIT_AS describes an imposed limit on virtual address
        // space. Windows job commit budgets do not limit address reservation.
        *out = {darwin_infinite,darwin_infinite};
        return 0;
    }
    return original_get_limit(resource,out);
}
static int set_limit(int resource, const ResourceLimit *limit) {
    if (!limit) return guest_error(14);
    if ((resource & ~0x1000) == 5) {
        if (limit->current > limit->maximum) return guest_error(22);
        if (limit->current == darwin_infinite && limit->maximum == darwin_infinite) return 0;
        return guest_error(45);
    }
    return original_set_limit(resource,limit);
}
static int sysbyname(const char *key, void *out, size_t *length, void *value, size_t bytes) {
    if (!key) return guest_error(14);
    if (!strcmp(key,"hw.memsize")) {
        // A restricted renderer lacks PROC_STATS by design. Report only the
        // read-only physical capacity, like the existing CPU count query;
        // keep process, battery, network, and location host calls denied.
        if (value || bytes) return guest_error(1);
        if (!length) return guest_error(14);
        MEMORYSTATUSEX memory{sizeof memory};
        if (!GlobalMemoryStatusEx(&memory) || !memory.ullTotalPhys) return guest_error(5);
        uint64_t capacity = memory.ullTotalPhys;
        if (out && *length < sizeof capacity) return guest_error(12);
        if (out) memcpy(out,&capacity,sizeof capacity);
        *length = sizeof capacity;
        TRACE("hw.memsize: %llu bytes from Windows\n",(unsigned long long)capacity);
        return 0;
    }
    if (!strcmp(key,"hw.availcpu") || !strcmp(key,"hw.activecpu")) {
        if (value || bytes) return guest_error(1);
        if (!length) return guest_error(14);
        // Match the logical CPU count exposed by the guest's sysconf.
        DWORD count = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
        if (!count || count > INT32_MAX) return guest_error(5);
        if (out && *length < sizeof(count)) return guest_error(12);
        if (out) memcpy(out,&count,sizeof(count));
        *length = sizeof(count);
        return 0;
    }
    if (!strcmp(key,"kern.hv_vmm_present")) {
        if (value || bytes) return guest_error(1);
        if (!length) return guest_error(14);
        // WHvCapabilityCodeHypervisorPresent = 0. Optional Windows feature.
        using GetCapability = HRESULT (WINAPI *)(int,void*,UINT32,UINT32*);
        static const HMODULE library = LoadLibraryExW(L"WinHvPlatform.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
        static const auto get = library ? (GetCapability)GetProcAddress(library,"WHvGetCapability") : nullptr;
        BOOL present = FALSE;
        UINT32 n = 0;
        if (!get || FAILED(get(0,&present,sizeof present,&n)) || n != sizeof present) return guest_error(45);
        TRACE("kern.hv_vmm_present: %d from Windows\n",present);
        if (out && *length < n) return guest_error(12);
        if (out) memcpy(out,&present,n);
        *length = n;
        return 0;
    }
    const char *s = !strcmp(key, "kern.osproductversion") ? "14.6.0" :
                    !strcmp(key, "kern.osversion") ? "23G80" :
                    !strcmp(key, "kern.ostype") ? "Darwin" :
                    !strcmp(key, "hw.product") ? "Scion-ARM64" :
                    !strcmp(key, "hw.machine") || !strcmp(key, "hw.machine_arch") ? "arm64" : nullptr;
    if (!s) {
        int status = guest_sysbyname(key,out,length,value,bytes);
        if (status) TRACE("sysctlbyname: unsupported %s\n",key);
        return status;
    }
    if (value || bytes) return guest_error(1);
    if (!length) return guest_error(14);
    size_t n = strlen(s) + 1;
    if (out && *length < n) return guest_error(12);
    if (out) memcpy(out,s,n);
    *length = n;
    return 0;
}
// The Windows process has no Darwin MAC policy module. Never forward a
// Darwin syscall number to Windows or report policy operations successful.
static int unsupported_mac_syscall(const char *, int, void *) {
    TRACE("Darwin MAC syscall unavailable (ENOSYS)\n");
    return guest_error(78);
}
static int unavailable_csr_config(uint32_t *) {
    // No Apple System Integrity Protection configuration on this host.
    return guest_error(78);
}
static int unavailable_csops(int, unsigned, void *, size_t) { return guest_error(78); }
// The guest can use getaddrinfo through Winsock. There is no BIND 9
// resolver state for applications to inspect. Leave configuration with
// the Windows DNS client instead of inventing a fallback DNS server.
static int resolver_init(void *) { return guest_error(45); }
static void resolver_destroy(void *) {}
static int resolver_servers(void *, void *, int) { return guest_error(45); }
static int trust_unavailable(void *,void *,void **result) {
    if (result) *result = nullptr;
    return -25291;
}
struct DarwinFenv { uint64_t fpsr, fpcr; };
static const DarwinFenv default_env{};
static int set_environment(const DarwinFenv *env) {
    if (!env) return -1;
    asm volatile("msr fpcr, %0\n\tmsr fpsr, %1" :: "r"(env->fpcr), "r"(env->fpsr) : "memory");
    return 0;
}
static int get_environment(DarwinFenv *env) {
    if (!env) return -1;
    asm volatile("mrs %0, fpsr\n\tmrs %1, fpcr" : "=r"(env->fpsr), "=r"(env->fpcr) :: "memory");
    return 0;
}
// A memory entry is local to this Scion process. Its Mach name never exposes
// the Windows HANDLE. Windows views outlive the last sender as on Darwin.
struct MemoryEntry { HANDLE file; uint64_t size; unsigned refs; int rights; unsigned queued = 0; spawn_ipc::LeasePtr lease{}; };
struct SharedView { void *base; uint64_t size; HANDLE file; uint64_t offset; int rights; spawn_ipc::LeasePtr lease{}; };
static std::map<uint32_t, MemoryEntry> entries;
static std::map<uint64_t, SharedView> views;
static std::mutex memory_mutex;
static uint32_t next_name = 0x60000000;
static int mod_refs(uint32_t task, uint32_t name, unsigned right, int delta) {
    if (task != self_task()) return 16;
    if (right != 0) return 17;
    std::lock_guard<std::mutex> lock(memory_mutex);
    auto it = entries.find(name);
    if (it == entries.end() || !it->second.refs) return 15;
    auto n = (int64_t)it->second.refs + delta;
    if (n < 0) return 18;
    if (n > 65535) return 19;
    if (n == 0 && !it->second.queued) {
        CloseHandle(it->second.file);
        entries.erase(it);
    } else it->second.refs = (unsigned)n;
    return 0;
}
static int release_memory(uint32_t task, uint32_t name) { return mod_refs(task,name,0,-1); }
#include "arm64_memory_transfer.inc"
static int memory_entry(uint32_t task, uint64_t *size, uint64_t offset, int permission,
                        uint32_t *name, uint32_t parent) {
    if (!name || !size || task != self_task() || !*size || *size > (1ull << 34)) return 4;
    TRACE("make_memory_entry: size=%llu permission=%x parent=%x offset=%llx\n",*size,permission,parent,offset);
    if (parent || (permission & ~0x20003) || !(permission & 3)) return 46;
    uint64_t n = (*size + 16383) & ~16383ull;
    if (!(permission & 0x20000)) {
        // A read-only companion to a writable shared view must see live
        // updates. Duplicate its section with reduced access, never copy it.
        std::lock_guard<std::mutex> lock(memory_mutex);
        auto it = views.find(offset);
        if (it == views.end() || it->second.offset || *size > it->second.size) return 1;
        auto &v = it->second;
        if (permission & ~v.rights) return 2;
        if (next_name == 0x70000000) return 6;
        HANDLE dup = nullptr, self = GetCurrentProcess();
        DWORD access = SECTION_QUERY | SECTION_MAP_READ;
        if (permission & 2) access |= SECTION_MAP_WRITE;
        if (!DuplicateHandle(self,v.file,self,&dup,access,FALSE,0)) return 6;
        *size = n;
        *name = next_name++;
        entries.emplace(*name, MemoryEntry{dup,n,1,permission,0,v.lease});
        return 0;
    }
    if (offset) return 4;
    spawn_ipc::LeasePtr lease;
    HANDLE h = spawn_ipc::new_section(n,permission & 3,lease);
    if (!h) h = CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,
                                  (DWORD)(n >> 32),(DWORD)n,nullptr);
    if (!h) return 6;
    std::lock_guard<std::mutex> lock(memory_mutex);
    if (next_name == 0x70000000) { CloseHandle(h); return 6; }
    *size = n;
    *name = next_name++;
    entries.emplace(*name, MemoryEntry{h,n,1,permission & 3,0,lease});
    return 0;
}
// Darwin packs the ninth and tenth 32-bit arguments into one stack slot.
// Windows expects a full 64-bit stack slot per parameter. Read both together.
static int map_memory(uint32_t task, uint64_t *addr, uint64_t n, uint64_t mask,
                      uint32_t flags, uint32_t name, uint64_t off, int copy,
                      uint64_t protections, int inherit) {
    int prot = (int)protections;
    int max_prot = (int)(protections >> 32);
    if (prot & ~max_prot) return 2;
    if (mask & off) return 4;
    TRACE("vm_map: size=%llu flags=%x name=%x offset=%llu protections=%llx\n", n,flags,name,off,protections);
    if (task != self_task() || !addr || !n || n > (1ull << 34) || (off & 16383)) return 4;
    if (!(flags & 1) || mask > 65535 || (prot & ~3) || copy) return 46;
    n = (n + 16383) & ~16383ull;
    if (!name) {
        void *base = anonymous_mapping(n,prot);
        if (!base) return 3;
        *addr = (uint64_t)base;
        return 0;
    }
    std::lock_guard<std::mutex> lock(memory_mutex);
    auto it = entries.find(name);
    if (it == entries.end() || !it->second.refs) return 15;
    auto &m = it->second;
    // XNU vm_map_enter_mem_object returns KERN_INVALID_RIGHT when
    // requested permissions exceed those granted by the named entry.
    if ((prot | max_prot) & ~m.rights) return 17;
    if (!prot) return 2;
    if (off > m.size || n > m.size - off) return 4;
    uint64_t start = off & ~65535ull, extra = off - start;
    DWORD mode = (prot & 2) ? FILE_MAP_WRITE : FILE_MAP_READ;
    void *base = MapViewOfFile(m.file,mode,(DWORD)(start >> 32),(DWORD)start,n + extra);
    if (!base) return 3;
    HANDLE dup = nullptr, self = GetCurrentProcess();
    if (!DuplicateHandle(self,m.file,self,&dup,0,FALSE,DUPLICATE_SAME_ACCESS)) {
        UnmapViewOfFile(base);
        return 6;
    }
    *addr = (uint64_t)base + extra;
    views.emplace(*addr,SharedView{base,n,dup,off,prot,m.lease});
    return 0;
}
int unmap_view(uint64_t address, uint64_t length) {
    std::lock_guard<std::mutex> lock(memory_mutex);
    auto it = views.lower_bound(address);
    if (it != views.begin()) {
        auto prev = std::prev(it);
        if (address - prev->first < prev->second.size) return -45;
    }
    if (it == views.end() || it->first - address >= length) return 0;
    if (it->first != address || ((length + 16383) & ~16383ull) != it->second.size) return -45;
    if (!UnmapViewOfFile(it->second.base)) return -D_EINVAL;
    CloseHandle(it->second.file);
    views.erase(it);
    return 1;
}
static size_t (*zone_size)(const void *);
struct GuestZone {
    void *reserved[6];
    void (*release)(GuestZone *,void *);
    void *(*resize)(GuestZone *,void *,size_t);
};
static GuestZone *(*zone_owner)(const void *);
static void (*original_free)(void *);
static void *(*original_realloc)(void *,size_t);
static thread_local bool checking_zone = false;
static GuestZone *owner_of(void *ptr) {
    if (!ptr || checking_zone) return nullptr;
    checking_zone = true;
    auto z = zone_owner(ptr);
    checking_zone = false;
    return z;
}
static void release_ptr(void *ptr) {
    if (auto *z = owner_of(ptr); z && z->release) {
        z->release(z,ptr);
    } else original_free(ptr);
}
static void *resize_ptr(void *ptr, size_t n) {
    if (auto *z = owner_of(ptr); z && z->resize) return z->resize(z,ptr,n);
    return original_realloc(ptr,n);
}
static size_t allocation_size(const void *p) {
    if (!p) return 0;
    static thread_local bool querying = false;
    if (zone_size && !querying) {
        querying = true;
        auto n = zone_size(p);
        querying = false;
        if (n) return n;
    }
    // See libsystem.c mhdr. External pointers may start on the first byte
    // of a page, so probe via the OS and validate the size class.
    struct { uint64_t bytes, cls; } header;
    auto address = (uintptr_t)p;
    if (address < 16 || (address & 15) ||
        !ReadProcessMemory(GetCurrentProcess(),(void *)(address-16),&header,sizeof header,nullptr)) return 0;
    auto cls = header.cls & ~0x200ull;
    if (cls > 13 || (cls < 13 && header.bytes > (16ull << cls) - 16)) return 0;
    if (cls == 13 && header.bytes <= 65536 - 16) return 0;
    return header.bytes;
}
// An ARM64 frame record holds the previous x29 and the saved x30.
static uintptr_t decode_frame(const uintptr_t *frame, uintptr_t *return_address) {
    uintptr_t record[2]{};
    if (!frame || !ReadProcessMemory(GetCurrentProcess(),frame,record,sizeof record,nullptr)) return 0;
    if (return_address) *return_address = record[1];
    return record[0];
}
// Normal timesharing only. Keep real-time policies unsupported. Use the
// ordinary Windows priority bands to approximate Darwin's 31 +/- 16 range.
struct SchedParam { int priority; int quantum; };
static int get_sched(gthread *t, int *policy, SchedParam *param) {
    if (!t || !t->handle) return 3;
    int v = GetThreadPriority((HANDLE)t->handle);
    if (v == THREAD_PRIORITY_ERROR_RETURN) return 3;
    if (policy) *policy = 1;
    if (param) *param = {31 + std::clamp(v,-2,2)*8,0};
    return 0;
}
static int set_sched(gthread *t, int policy, const SchedParam *p) {
    if (!t || !t->handle) return 3;
    if (policy != 1) return 45;
    if (!p || p->priority < 15 || p->priority > 47) return 22;
    int band = (p->priority-31 + (p->priority >= 31 ? 4 : -4))/8;
    return SetThreadPriority((HANDLE)t->handle,band) ? 0 : 1;
}
// Temporary guest priority donations. Pin the target while an override
// is live and recompute nested donations on out-of-order release.
struct Donation { HANDLE thread; DWORD tid; int base,band; uintptr_t token; };
static Donation donations[256]{};
static std::mutex donationLock;
static uintptr_t donationToken;
static uintptr_t override_start(gthread *t,unsigned qos,int relative) {
    if (!t || !t->handle || relative>0 || relative< -15) return 0;
    int band;
    switch (qos) {
        case 0x21: case 0x19: band=THREAD_PRIORITY_ABOVE_NORMAL; break;
        case 0x15: band=THREAD_PRIORITY_NORMAL; break;
        case 0x11: case 0x09: band=THREAD_PRIORITY_BELOW_NORMAL; break;
        default: return 0;
    }
    std::lock_guard<std::mutex> lock(donationLock);
    Donation *slot=nullptr;
    for (auto &d:donations) if (!d.thread) { slot=&d; break; }
    HANDLE h=nullptr, self=GetCurrentProcess();
    if (!slot || !DuplicateHandle(self,(HANDLE)t->handle,self,&h,0,FALSE,DUPLICATE_SAME_ACCESS)) return 0;
    DWORD tid=GetThreadId(h);
    int current=GetThreadPriority(h), base=current;
    if (!tid || GetProcessIdOfThread(h)!=GetCurrentProcessId() || current==THREAD_PRIORITY_ERROR_RETURN) {
        CloseHandle(h); return 0;
    }
    for (auto &d:donations) if (d.tid==tid) base=d.base;
    if (band>current && !SetThreadPriority(h,band)) { CloseHandle(h); return 0; }
    *slot=Donation{h,tid,base,band,++donationToken};
    return slot->token;
}
static int override_end(uintptr_t token) {
    std::lock_guard<std::mutex> lock(donationLock);
    for (auto &d:donations) if (token && d.token==token) {
        int band=d.base;
        for (auto &other:donations)
            if (other.tid==d.tid && other.token!=token) band=std::max(band,other.band);
        bool ok=SetThreadPriority(d.thread,band)!=0;
        CloseHandle(d.thread);
        d={};
        return ok ? 0 : 3;
    }
    return 22;
}
static int priority_min(int policy) { return policy >= 1 && policy <= 4 ? 15 : guest_error(22); }
static int priority_max(int policy) { return policy >= 1 && policy <= 4 ? 47 : guest_error(22); }
static int attr_policy(void *attr,int policy) {
    if (!attr) return 22;
    return policy == 1 ? 0 : 45;
}
// Scion models a single guest login (uid 501). Keep it independent of
// the Windows account and the host's directory services.
static char *login_name() {
    static char account[] = "scion";
    return account;
}
using SysCtl = int (*)(const int*,unsigned,void*,size_t*,void*,size_t);
static SysCtl guest_sysctl;
static int sysctl(const int *mib,unsigned count,void *out,size_t *n,void *value,size_t bytes) {
    if (!mib || !count) return guest_error(22);
    if (count == 2 && mib[0] == 6 && mib[1] == 24) // CTL_HW, HW_MEMSIZE
        return sysbyname("hw.memsize",out,n,value,bytes);
    if (count == 2 && mib[0] == 6 && mib[1] == 25) // CTL_HW, HW_AVAILCPU
        return sysbyname("hw.availcpu",out,n,value,bytes);
    if (count == 2 && mib[0] == 1 && mib[1] == 65)
        return sysbyname("kern.osversion",out,n,value,bytes);
    if (count == 2 && mib[0] == 6 && mib[1] == 27)
        return sysbyname("hw.product",out,n,value,bytes);
    int result = guest_sysctl(mib,count,out,n,value,bytes);
    if (result && count >= 2) TRACE("sysctl: unsupported {%d,%d}\n",mib[0],mib[1]);
    return result;
}
// Legacy Carbon Process Manager. Resolve the current guest only. A native
// Windows parent has no corresponding Carbon serial number.
#pragma pack(push,2)
struct SerialNumber { uint32_t high, low; };
struct ProcessRecord {
    uint32_t length;
    uint8_t *name;
    SerialNumber self;
    uint32_t type, signature, mode;
    void *location;
    uint32_t size, free_memory;
    SerialNumber launcher;
    uint32_t launch_date, active_time;
    void *file_spec;
};
#pragma pack(pop)
static_assert(sizeof(ProcessRecord)==72 && offsetof(ProcessRecord,launcher)==48);
// Only offer the daemon transition when LaunchServices and desktop access
// are already unavailable for this process. A daemon cannot get a guest
// Process Manager serial number or reverse the transition.
static std::atomic<bool> daemon_mode{false};
static int set_application_daemon(uint8_t value) {
    if (value != 1 || scion_deny_window_server(true)) return -54; // permErr
    daemon_mode.store(true);
    return 0;
}
// These are void disable requests. There is no native launchservicesd
// connection or compatibility-fix service to disconnect. Do not retain
// or invoke a permission block: even an affirmative answer cannot override
// the worker's unconditional launch denial. Bind only in restricted workers.
static void suppress_launch_services(uint64_t, const void *) {
    if (scion_worker_restricted()) daemon_mode.store(true);
}
static void disable_compatibility_fixes() {
    TRACE("worker: CoreServices compatibility fixes unavailable\n");
}
static int process_information(const SerialNumber *psn, ProcessRecord *out) {
    if (!psn || !out || out->length < sizeof *out) return -50;
    if (daemon_mode.load()) return -600;
    DWORD pid = GetCurrentProcessId();
    if (!(psn->high == 0 && psn->low == 2) && !(psn->high == 1 && psn->low == pid)) return -600;
    auto *name = out->name;
    if (out->file_spec) return -4;
    *out = {};
    out->length = sizeof *out;
    out->name = name;
    out->self = {1,pid};
    out->type = 0x4150504c; // APPL
    out->signature = 0x3f3f3f3f;
    if (name) {
        auto &path = g_images.front()->path;
        auto s = path.substr(path.find_last_of("/\\")+1);
        *name = (uint8_t)std::min<size_t>(s.size(),31);
        memcpy(name+1,s.data(),*name);
    }
    return 0;
}
static bool display_name(unsigned display,wchar_t (&name)[64]) {
    MwScreen info{};
    if (!display || g_hc[HC_ui](UI_SCREEN,display-1,(A)&info,0,0,0) < display) return false;
    return MultiByteToWideChar(CP_UTF8,0,info.name,-1,name,64) != 0;
}
static double rotation(unsigned display) {
    wchar_t name[64]{};
    DEVMODEW mode{};
    mode.dmSize = sizeof mode;
    if (!display_name(display,name) || !EnumDisplaySettingsW(name,ENUM_CURRENT_SETTINGS,&mode)) return 0;
    return mode.dmDisplayOrientation * 90.;
}
static int builtin_display(unsigned display) {
    wchar_t name[64]{};
    UINT32 paths=0, modes=0;
    if (!display_name(display,name) ||
        GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS,&paths,&modes) != ERROR_SUCCESS) return 0;
    std::vector<DISPLAYCONFIG_PATH_INFO> p(paths);
    std::vector<DISPLAYCONFIG_MODE_INFO> m(modes);
    if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS,&paths,p.data(),&modes,m.data(),nullptr) != ERROR_SUCCESS) return 0;
    for (UINT32 i=0; i<paths; ++i) {
        DISPLAYCONFIG_SOURCE_DEVICE_NAME source{};
        source.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME,sizeof source,p[i].sourceInfo.adapterId,p[i].sourceInfo.id};
        if (DisplayConfigGetDeviceInfo(&source.header) || _wcsicmp(name,source.viewGdiDeviceName)) continue;
        auto technology = p[i].targetInfo.outputTechnology;
        if (technology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_INTERNAL ||
            technology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_DISPLAYPORT_EMBEDDED ||
            technology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_LVDS ||
            technology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_UDI_EMBEDDED) return 1;
    }
    return 0;
}
static size_t configuration_path(int key,char *out,size_t cap) {
    std::string value;
    if (key == 1) value = "/usr/bin:/bin:/usr/sbin:/sbin";
    else if (key == 65537) value = "/tmp/";
    else if (key == 65536 || key == 65538) {
        const char *base = getenv("LOCALAPPDATA");
        if (!base || !*base) { guest_error(2); return 0; }
        value = win_to_darwin(base) + (key == 65536 ? "/scion/user/" : "/scion/cache/");
        auto path = darwin_to_win(value.substr(0,value.size()-1).c_str(),-1);
        if (!private_directory(path.c_str()) && GetLastError() != ERROR_ALREADY_EXISTS) {
            guest_error(D_EACCES);
            return 0;
        }
    } else { guest_error(22); return 0; }
    if (out && cap) {
        size_t copied = std::min(cap-1,value.size());
        memcpy(out,value.data(),copied);
        out[copied] = 0;
    }
    return value.size()+1;
}
// Windows cannot register a Mach-O bundle as a native handler. Leave the
// association database untouched, and never claim to have set a default.
static int32_t register_bundle_url(const void *url, uint8_t) {
    return url ? -4 /* unimpErr */ : -50 /* paramErr */;
}
static int32_t set_scheme_handler(const void *scheme, const void *bundle) {
    return scheme && bundle ? -54 /* permErr */ : -50 /* paramErr */;
}
// The host has no Universal Access focus controller or Apple AX grant.
// Do not prompt, request control of another process, or move host focus.
static bool universal_access_zoom_enabled() { return false; }
static bool ax_process_trusted(const void *) { return false; }
void install() {
    scion_install_addresses();
    auto &s = g_libsys->syms;
    LocalTask<0,int,int *,uint32_t *>::guard("_task_info");
    LocalTask<1,uint32_t **,uint32_t *>::guard("_task_threads");
    LocalTask<2,uint64_t *,uint64_t,int>::guard("_mach_vm_allocate");
    LocalTask<3,uint64_t,uint64_t>::guard("_mach_vm_deallocate");
    LocalTask<4,uint64_t,uint64_t,int,int>::guard("_mach_vm_protect");
    LocalTask<5,uint64_t,uint64_t,uint64_t,uint64_t *>::guard("_mach_vm_read_overwrite");
    LocalTask<6,uint64_t,uint64_t,uint32_t>::guard("_mach_vm_write");
    if (!original_remap && s.count("_mach_vm_remap")) {
        original_remap = (Remap)s.at("_mach_vm_remap");
        s["_mach_vm_remap"] = (uint64_t)&local_remap;
    }
    for (auto op : {"allocate","deallocate","protect","read_overwrite","write","remap"}) {
        auto legacy = std::string("_vm_") + op;
        auto current = std::string("_mach_vm_") + op;
        if (s.count(legacy) && s.count(current)) s[legacy] = s.at(current);
    }
    if (s.count("_getrlimit") && s.count("_setrlimit") && !original_get_limit) {
        original_get_limit = (decltype(original_get_limit))s.at("_getrlimit");
        original_set_limit = (decltype(original_set_limit))s.at("_setrlimit");
        s["_getrlimit"] = (uint64_t)&get_limit;
        s["_setrlimit"] = (uint64_t)&set_limit;
    }
    s["_confstr"] = (uint64_t)&configuration_path;
    s.emplace("_LSRegisterURL",(uint64_t)&register_bundle_url);
    s.emplace("_LSSetDefaultHandlerForURLScheme",(uint64_t)&set_scheme_handler);
    s.emplace("_UAZoomEnabled",(uint64_t)&universal_access_zoom_enabled);
    s.emplace("_AXIsProcessTrustedWithOptions",(uint64_t)&ax_process_trusted);
    s.emplace("_CGDisplayRotation",(uint64_t)&rotation);
    s.emplace("_CGDisplayIsBuiltin",(uint64_t)&builtin_display);
    s.emplace("_GetProcessInformation",(uint64_t)&process_information);
    s.emplace("_scion_kqueue_generation",(uint64_t)&scion_kqueue_generation);
    s.emplace("_scion_pipe_readable",(uint64_t)&scion_pipe_readable);
    s.emplace("_res_9_ninit",(uint64_t)&resolver_init);
    s.emplace("_res_9_ndestroy",(uint64_t)&resolver_destroy);
    s.emplace("_res_9_getservers",(uint64_t)&resolver_servers);
    s["_SecTrustCreateWithCertificates"] = (uint64_t)&trust_unavailable;
    s.emplace("_scion_route_reachable",(uint64_t)&scion_route_reachable);
    s.emplace("_scion_child_watch_open",(uint64_t)&scion_child_watch_open);
    s.emplace("_scion_child_watch_check",(uint64_t)&scion_child_watch_check);
    s.emplace("_scion_child_watch_close",(uint64_t)&scion_child_watch_close);
    s.emplace("_scion_ipc_publish",(uint64_t)&scion_ipc_publish);
    s.emplace("_scion_ipc_unpublish",(uint64_t)&scion_ipc_unpublish);
    s.emplace("_scion_ipc_lookup",(uint64_t)&scion_ipc_lookup);
    s.emplace("_scion_ipc_send",(uint64_t)&scion_ipc_send);
    s.emplace("_scion_ipc_receive",(uint64_t)&scion_ipc_receive);
    s.emplace("_scion_ipc_receive_from",(uint64_t)&scion_ipc_receive_from);
    s.emplace("_scion_ipc_channel",(uint64_t)&scion_ipc_channel);
    s.emplace("_scion_fileport",(uint64_t)&scion_fileport);
    s.emplace("_pthread_override_qos_class_start_np",(uint64_t)&override_start);
    s.emplace("_pthread_override_qos_class_end_np",(uint64_t)&override_end);
    s.emplace("_scion_depressed_yield",(uint64_t)&scion_depressed_yield);
    s.emplace("_scion_fsevents",(uint64_t)&scion_fsevents);
    s.emplace("_scion_list_keyboards",(uint64_t)&scion_list_keyboards);
    s.emplace("_scion_policy_prepare",(uint64_t)&scion_policy_prepare);
    s.emplace("_posix_spawnattr_set_csm_np",(uint64_t)&spawn_cpu_security);
    s.emplace("_scion_policy_enforce",(uint64_t)&scion_policy_enforce);
    s.emplace("_CGSSetDenyWindowServerConnections",(uint64_t)&scion_deny_window_server);
    s.emplace("_SetApplicationIsDaemon",(uint64_t)&set_application_daemon);
    if (scion_worker_restricted()) {
        s.emplace("__LSSetApplicationLaunchServicesServerConnectionStatus",(uint64_t)&suppress_launch_services);
        s.emplace("__CSCheckFixDisable",(uint64_t)&disable_compatibility_fixes);
    }
    s.emplace("_scion_ipc_close",(uint64_t)&scion_ipc_close);
    s.emplace("_scion_ipc_live",(uint64_t)&scion_ipc_live);
    s.emplace("_scion_power_open",(uint64_t)&power_open);
    s.emplace("_scion_power_wait",(uint64_t)&power_wait);
    s.emplace("_scion_power_close",(uint64_t)&power_close);
    s.emplace("_scion_tls",(uint64_t)&scion_tls);
    s.emplace("_scion_caption_settings",(uint64_t)&scion_caption_settings);
    s.emplace("_scion_spelling",(uint64_t)&scion_spelling);
    if (s.count("_sysctl")) {
        guest_sysctl = (SysCtl)s.at("_sysctl");
        s["_sysctl"] = (uint64_t)&sysctl;
    }
    s.emplace("_getlogin",(uint64_t)&login_name);
    s.emplace("___atomic_load",(uint64_t)&runtime_load);
    s.emplace("___atomic_store",(uint64_t)&runtime_store);
    s.emplace("_pthread_getschedparam",(uint64_t)&get_sched);
    s.emplace("_pthread_setschedparam",(uint64_t)&set_sched);
    s.emplace("_sched_get_priority_max",(uint64_t)&priority_max);
    s.emplace("_sched_get_priority_min",(uint64_t)&priority_min);
    s.emplace("_pthread_attr_setschedpolicy",(uint64_t)&attr_policy);
    s.emplace("_pthread_stack_frame_decode_np", (uint64_t)&decode_frame);
    if (s.count("_scion_zone_size")) zone_size = (decltype(zone_size))s.at("_scion_zone_size");
    if (s.count("_scion_zone_owner")) {
        zone_owner = (decltype(zone_owner))s.at("_scion_zone_owner");
        original_free = (decltype(original_free))s.at("_free");
        original_realloc = (decltype(original_realloc))s.at("_realloc");
        s["_free"] = (uint64_t)&release_ptr;
        s["_realloc"] = (uint64_t)&resize_ptr;
    }
    s["_malloc_size"] = (uint64_t)&allocation_size;
    s["_readlink"] = (uint64_t)&link_target;
    s.emplace("_mach_make_memory_entry_64", (uint64_t)&memory_entry);
    s.emplace("_scion_memory_mod_refs", (uint64_t)&mod_refs);
    s.emplace("_scion_memory_deallocate", (uint64_t)&release_memory);
    s.emplace("_scion_memory_transfer", (uint64_t)&memory_transfer);
    s.emplace("_vm_map", (uint64_t)&map_memory);
    s.emplace("_mach_vm_map", (uint64_t)&map_memory);
    s.emplace("__FE_DFL_ENV", (uint64_t)&default_env);
    s.emplace("_fesetenv", (uint64_t)&set_environment);
    s.emplace("_fegetenv", (uint64_t)&get_environment);
    s.emplace("_csr_get_active_config", (uint64_t)&unavailable_csr_config);
    s.emplace("_csops", (uint64_t)&unavailable_csops);
    s.emplace("___mac_syscall", (uint64_t)&unsupported_mac_syscall);
    if (s.count("_sysctlbyname")) {
        guest_sysbyname = (SysByName)s.at("_sysctlbyname");
        s["_sysctlbyname"] = (uint64_t)&sysbyname;
    }
    s.emplace("_uname", (uint64_t)&guest_uname);
    if (s.count("_fopen")) s.emplace("_fopen$DARWIN_EXTSN", s.at("_fopen"));
    s.emplace("_task_self_trap", (uint64_t)&self_task);
    s.emplace("_task_name_for_pid", (uint64_t)&task_name);
    s.emplace("_task_policy_set", (uint64_t)&set_task_policy);
    s.emplace("_task_policy_get", (uint64_t)&get_task_policy);
    s.emplace("_vm_region_64", (uint64_t)&region64);
    s["_mach_vm_region"] = (uint64_t)&region64;
    s.emplace("_pthread_mutexattr_setprotocol", (uint64_t)&mutex_protocol);
    s.emplace("_pthread_mutexattr_setpolicy_np", (uint64_t)&mutex_policy);
    s.emplace("_pthread_attr_setscope", (uint64_t)&set_scope);
    s.emplace("_pthread_atfork", (uint64_t)&atfork);
    s.emplace("_difftime", (uint64_t)&elapsed);
    s.emplace("_SecTaskCreateFromSelf", (uint64_t)&unavailable_task);
    s.emplace("_CGEventSourceSecondsSinceLastEventType", (uint64_t)&input_idle_seconds);
    s.emplace("_scion_current_session", (uint64_t)&current_session);
    s["_msync"] = (uint64_t)&scion_file_msync;
    s["_msync$NOCANCEL"] = (uint64_t)&scion_file_msync;
    s.emplace("_scion_file_lock",(uint64_t)&scion_file_lock);
    s.emplace("_scion_fd_cloexec",(uint64_t)&scion_fd_cloexec);
    s.emplace("_mach_continuous_time", (uint64_t)&continuous_ns);
    s.emplace("_clock_get_time", (uint64_t)&clock_time);
    s.emplace("_host_get_clock_service", (uint64_t)&clock_service);
    s.emplace("_getppid", (uint64_t)&parent_pid);
    s.emplace("_responsibility_get_pid_responsible_for_pid",(uint64_t)&responsible_pid);
    s.emplace("_gethostname", (uint64_t)&hostname);
    s.emplace("_os_signpost_enabled", (uint64_t)&signposts_enabled);
    if (s.count("_getgid")) s.emplace("_getegid", s.at("_getgid"));
    if (s.count("__exit")) s.emplace("__Exit", s.at("__exit"));
}
}
