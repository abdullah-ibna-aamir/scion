/* proc.cpp — child processes for the guest (HC_proc): posix_spawn, waitpid and kill, on both hosts.
 *
 * A Mach-O program runs in a new scion process (this executable, with the program and its arguments); anything else
 * runs natively: on Linux any executable, on Windows an .exe, where a Darwin path under /bin, /usr/bin... that does
 * not exist names a program on the PATH ("/usr/bin/git" -> git.exe) and a shell without sh.exe falls back to cmd.exe.
 * Signal numbers, wait statuses and errnos crossing here are Darwin's. */
#include "scion.h"
#include <algorithm>
#include <mutex>
#include <chrono>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#ifdef SCION_WINDOWS_ARM64_NATIVE
#include <winsock2.h>
#include <memory>
#include <sddl.h>
#include "arm64_container.h"
extern std::string scion_worker_manifest();
#endif
#include <psapi.h>
#include <tlhelp32.h>
#else
#include <stdio.h>
#include <sys/resource.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <dirent.h>
#include <dlfcn.h>
#endif

static inline A G(A x) { return g_guest_arm ? (A)arm64_translate((uint64_t)x) : x; }
template<typename T> static T *GP(A x) { return x ? (T *)G(x) : nullptr; }
static std::vector<std::string> strings(A v) {   /* a guest char *[] */
    std::vector<std::string> out;
    for (uint64_t *p = GP<uint64_t>(v); p && *p; p++) out.push_back(GP<char>((A)*p));
    return out;
}
static bool is_macho(const unsigned char *m) {
    uint32_t v; memcpy(&v, m, 4);
    return v == 0xfeedfacf || v == 0xbebafeca || v == 0xbfbafeca;   /* 64-bit Mach-O, universal (32- and 64-bit offsets) */
}

#ifdef _WIN32
/* ======================================================================= Windows */
HANDLE host_fd_handle(int fd);   /* host.cpp */
static std::mutex g_pmu;   /* the children; also makes CreateProcess calls one at a time, so each child inherits only
                            * its own descriptors */
static std::map<DWORD, HANDLE> g_children;

#ifdef SCION_WINDOWS_ARM64_NATIVE
// Only direct Mach-O children have a cooperative termination channel.
// The parent owns the signaling handle until waitpid reaps the child.
static std::map<DWORD, std::shared_ptr<void>> child_term_events;
// A DISPATCH_PROC_EXIT watch is independent of waitpid(). The duplicate is
// wait-only and is never exposed as a raw Windows handle to the guest.
static std::map<uint64_t, HANDLE> g_child_watches;
static uint64_t next_child_watch = 0;
uint64_t scion_child_watch_open(uint32_t pid) {
    std::lock_guard<std::mutex> lock(g_pmu);
    auto child = g_children.find(pid);
    HANDLE watch = nullptr;
    if (child == g_children.end() || g_child_watches.size() >= 4096 ||
        !DuplicateHandle(GetCurrentProcess(), child->second, GetCurrentProcess(),
                         &watch, SYNCHRONIZE, FALSE, 0)) return 0;
    do ++next_child_watch; while (!next_child_watch || g_child_watches.count(next_child_watch));
    g_child_watches.emplace(next_child_watch, watch);
    return next_child_watch;
}
int scion_child_watch_check(uint64_t id) {
    std::lock_guard<std::mutex> lock(g_pmu);
    auto it = g_child_watches.find(id);
    if (it == g_child_watches.end()) return -1;
    DWORD state = WaitForSingleObject(it->second, 0);
    return state == WAIT_OBJECT_0 ? 1 : state == WAIT_TIMEOUT ? 0 : -1;
}
void scion_child_watch_close(uint64_t id) {
    std::lock_guard<std::mutex> lock(g_pmu);
    auto it = g_child_watches.find(id);
    if (it == g_child_watches.end()) return;
    CloseHandle(it->second);
    g_child_watches.erase(it);
}
#endif

static std::wstring wide(const std::string &s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), &w[0], n);
    return w;
}
/* one argument as CommandLineToArgvW and the C runtime read it back */
static void quote(std::wstring &out, const std::wstring &a) {
    if (!out.empty()) out += L' ';
    if (!a.empty() && a.find_first_of(L" \t\n\v\"") == std::wstring::npos) { out += a; return; }
    out += L'"';
    for (size_t i = 0;; i++) {
        size_t bs = 0;
        while (i < a.size() && a[i] == L'\\') { i++; bs++; }
        if (i == a.size()) { out.append(bs * 2, L'\\'); break; }
        if (a[i] == L'"') out.append(bs * 2 + 1, L'\\');
        else out.append(bs, L'\\');
        out += a[i];
    }
    out += L'"';
}
static A werr(DWORD e = GetLastError()) {
    switch (e) {
    case ERROR_FILE_NOT_FOUND: case ERROR_PATH_NOT_FOUND: case ERROR_INVALID_NAME: return -D_ENOENT;
    case ERROR_ACCESS_DENIED: return -D_EACCES;
    case ERROR_BAD_EXE_FORMAT: case ERROR_EXE_MACHINE_TYPE_MISMATCH: return -8;   /* ENOEXEC */
    case ERROR_NOT_ENOUGH_MEMORY: case ERROR_OUTOFMEMORY: return -D_ENOMEM;
    }
    return -D_EINVAL;
}
static bool exists(const std::wstring &p) { DWORD a = GetFileAttributesW(p.c_str()); return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY); }
static std::wstring on_path(const std::string &name) {
    wchar_t out[MAX_PATH * 2];
    DWORD n = SearchPathW(nullptr, wide(name).c_str(), L".exe", MAX_PATH * 2, out, nullptr);
    return n && n < MAX_PATH * 2 ? std::wstring(out, n) : std::wstring();
}

#ifdef SCION_WINDOWS_ARM64_NATIVE
// Only a Mach-O child re-enters our host to import descriptors above 2.
// Regular files, pipes and character devices use duplicated Win32 handles.
// Local socketpairs use Winsock's child-specific transfer protocol.
A host_spawn_copy(int, HANDLE &, unsigned &, std::shared_ptr<void> &);
int scion_fd_cloexec(int, int);
A host_spawn_open(const char *, int, HANDLE &, unsigned &);
struct SpawnHandles {
    std::vector<HANDLE> handles;
    ~SpawnHandles() { for (HANDLE h : handles) CloseHandle(h); }
};
#include "arm64_spawn_ipc.inc"
struct SpawnFile {
    HANDLE handle = nullptr;
    std::shared_ptr<void> socket;
    unsigned flags = 0;
    A error = -D_EBADF;
    bool pass = false;
};
extern std::shared_ptr<void> net_spawn_import(WSAPROTOCOL_INFOW, unsigned, uintptr_t &);
extern bool host_spawn_install_socket(unsigned, uintptr_t, const std::shared_ptr<void> &);
extern void host_forwarded_stdio(const std::shared_ptr<void> &);

// The mapping is granted read-only to a single suspended Mach-O child.
// Unlike ordinary HANDLE duplication, the Winsock provider needs its PID.
// Multiple guest descriptors may share one endpoint and one protocol info.
struct SpawnSocketMap {
    struct Entry {
        unsigned fd, flags, source;
        WSAPROTOCOL_INFOW protocol;
    };
    enum { limit = 256 };
    uint32_t pid, count;
    Entry entries[limit];
};
struct SpawnSocketTransfer {
    std::vector<SOCKET> sockets;
    SpawnSocketMap *view = nullptr;
    ~SpawnSocketTransfer() { if (view) UnmapViewOfFile(view); }
    bool prepare(const std::map<int,SpawnFile> &files, SpawnHandles &granted,
                 std::vector<std::string> &env) {
        for (const auto &[fd,file] : files) {
            if (!file.pass || !file.socket) continue;
            if (sockets.size() == SpawnSocketMap::limit) return false;
            if (!view) {
                HANDLE mapping = CreateFileMappingW(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,
                                                     sizeof(SpawnSocketMap),nullptr);
                if (!mapping) return false;
                view = (SpawnSocketMap *)MapViewOfFile(mapping,FILE_MAP_WRITE,0,0,sizeof(SpawnSocketMap));
                HANDLE reader = nullptr;
                bool ok = view && DuplicateHandle(GetCurrentProcess(),mapping,GetCurrentProcess(),&reader,
                                                  FILE_MAP_READ,TRUE,0);
                CloseHandle(mapping);
                if (!ok) return false;
                granted.handles.push_back(reader);
                env.push_back("SCION_SPAWN_SOCKETS=v1:" + std::to_string((uintptr_t)reader));
            }
            auto &entry = view->entries[sockets.size()];
            entry.fd = (unsigned)fd;
            entry.flags = file.flags;
            SOCKET s = (SOCKET)file.handle;
            auto found = std::find(sockets.begin(),sockets.end(),s);
            entry.source = (unsigned)(found - sockets.begin());
            sockets.push_back(s);
        }
        return true;
    }
    bool fill(DWORD pid) {
        for (unsigned i=0; i<sockets.size(); ++i) {
            auto &entry = view->entries[i];
            if (i == entry.source && WSADuplicateSocketW(sockets[i],pid,&entry.protocol)) {
                TRACE("spawn WSADuplicateSocket failed: %d\n",WSAGetLastError());
                return false;
            }
        }
        view->pid = pid;
        view->count = (uint32_t)sockets.size();
        MemoryBarrier();
        return true;
    }
};
bool import_spawn_sockets(const char *text) {
    if (strncmp(text,"v1:",3) || text[3] < '1' || text[3] > '9') return false;
    char *end = nullptr;
    HANDLE h = (HANDLE)(uintptr_t)strtoull(text+3,&end,10);
    DWORD flags;
    if (*end || !h || h == INVALID_HANDLE_VALUE || !GetHandleInformation(h,&flags) ||
        !(flags & HANDLE_FLAG_INHERIT) || !SetHandleInformation(h,HANDLE_FLAG_INHERIT,0)) return false;
    auto *view = (const SpawnSocketMap *)MapViewOfFile(h,FILE_MAP_READ,0,0,sizeof(SpawnSocketMap));
    CloseHandle(h);
    if (!view) return false;
    // Copy once before validating. No guest code accesses this mapping.
    auto table = std::make_unique<SpawnSocketMap>(*view);
    UnmapViewOfFile(view);
    if (table->pid != GetCurrentProcessId() || !table->count || table->count > SpawnSocketMap::limit) return false;
    struct Endpoint { uintptr_t s; std::shared_ptr<void> owner; };
    std::vector<Endpoint> endpoints(table->count);
    for (unsigned i=0; i<table->count; ++i) {
        const auto &entry = table->entries[i];
        if (entry.source > i || entry.fd > 16383) return false;
        auto &endpoint = endpoints[entry.source];
        if (entry.source == i)
            endpoint.owner = net_spawn_import(entry.protocol, entry.flags, endpoint.s);
        if (!endpoint.owner || !host_spawn_install_socket(entry.fd, endpoint.s, endpoint.owner)) return false;
    }
    return true;
}
static A spawn_arm64(const dspawn *s, const std::wstring &app, std::wstring &cmd,
                     std::vector<std::string> &env, bool macho) {
    // The isolated probe stages this executable and bundle under a fresh
    // read/execute ACL. Only the host launcher may opt in. Never retry a
    // failed restricted launch with the parent's permissions.
    const char *package = getenv("SCION_PROBE_CONTAINER_SID");
    if (package && !macho) return -D_EACCES;
    scion_lpac::Handle job;
    if (package) {
        job.value = CreateJobObjectW(nullptr,nullptr);
        if (!job.value) return werr();
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_ACTIVE_PROCESS |
                                                  JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
        limits.BasicLimitInformation.ActiveProcessLimit = 1;
        if (!SetInformationJobObject(job.value,JobObjectExtendedLimitInformation,&limits,sizeof(limits)))
            return werr();
    }
    if (s->nactions < 0 || (s->nactions && !s->actions)) return -D_EINVAL;
    std::wstring cwd;
    SpawnHandles held;
    std::map<int, SpawnFile> files;
    auto source = [&](int fd) -> SpawnFile & {
        auto [it, fresh] = files.try_emplace(fd);
        SpawnFile &file = it->second;
        if (fresh) {
            file.error = host_spawn_copy(fd, file.handle, file.flags, file.socket);
            if (!file.error && !file.socket) held.handles.push_back(file.handle);
        }
        return file;
    };
    // Preserve Scion's default stdio only. With CLOEXEC_DEFAULT, only
    // explicit destinations and addinherit_np actions are passed on.
    if (!s->close_others) {
        for (int fd = 0; fd < 3; ++fd) {
            if (scion_fd_cloexec(fd,-1) == 1) continue;
            SpawnFile &file = source(fd);
            if (file.error && file.error != -D_EBADF) return file.error;
            file.pass = !file.error;
        }
    }
    for (int i = 0; i < s->nactions; ++i) {
        const auto &a = GP<dspawn_action>(s->actions)[i];
        if (a.fd < 0 || a.fd > 16383) return -D_EBADF;
        switch (a.op) {
        case D_SPAWN_CLOSE:
            files[a.fd] = SpawnFile{};
            break;
        case D_SPAWN_DUP2:
        case D_SPAWN_INHERIT: {
            int dest = a.op == D_SPAWN_DUP2 ? a.newfd : a.fd;
            if (dest < 0 || dest > 16383) return -D_EBADF;
            SpawnFile file = source(a.fd);
            if (file.error) return file.error;
            file.pass = true;
            files[dest] = file;
            break;
        }
        case D_SPAWN_OPEN: {
            SpawnFile file;
            const char *path = GP<char>((A)a.path);
            if (package && (!path || strcmp(path,"/dev/null"))) return -D_EACCES;
            // A relative path after addchdir must not open a parent's file.
            if (!cwd.empty() && path && path[0] != '/') {
                TRACE("spawn rejected relative open after chdir\n");
                return -45;
            }
            file.error = host_spawn_open(path, a.oflag, file.handle, file.flags);
            if (file.error) return file.error;
            held.handles.push_back(file.handle);
            file.pass = true;
            files[a.fd] = file;
            break;
        }
        case D_SPAWN_CHDIR:
            if (!a.path) return -D_EFAULT;
            cwd = darwin_to_win(GP<char>((A)a.path), D_AT_FDCWD);
            if (cwd.empty()) return -D_ENOENT;
            break;
        default: return -D_EINVAL;
        }
    }
    std::lock_guard<std::mutex> guard(g_pmu);
    SpawnHandles granted;
    if (package) {
        HANDLE query = nullptr;
        if (!DuplicateHandle(GetCurrentProcess(),job.value,GetCurrentProcess(),&query,JOB_OBJECT_QUERY,TRUE,0))
            return werr();
        granted.handles.push_back(query);
        env.erase(std::remove_if(env.begin(), env.end(), [](const auto &s) {
            return !_strnicmp(s.c_str(),"SCION_LPAC_",11) || !_strnicmp(s.c_str(),"SCION_PROBE_CONTAINER_SID=",26);
        }),env.end());
        env.push_back("SCION_LPAC_JOB=" + std::to_string((uintptr_t)query));
        env.push_back(std::string("SCION_LPAC_SID=") + package);
        auto manifest = scion_worker_manifest();
        if (!manifest.empty()) env.push_back("SCION_LPAC_POLICY=" + manifest);
    }
    STARTUPINFOEXW si{};
    si.StartupInfo.cb = sizeof(si);
    si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    HANDLE *stdio[3] = {&si.StartupInfo.hStdInput,&si.StartupInfo.hStdOutput,&si.StartupInfo.hStdError};
    std::string map;
    std::shared_ptr<void> terminate;
    if (macho) {
        terminate = std::shared_ptr<void>(CreateEventW(nullptr,FALSE,FALSE,nullptr),
                                         [](HANDLE h) { if (h) CloseHandle(h); });
        HANDLE waitOnly = nullptr;
        if (!terminate || !DuplicateHandle(GetCurrentProcess(),terminate.get(),GetCurrentProcess(),
                                            &waitOnly,SYNCHRONIZE,TRUE,0)) return werr();
        granted.handles.push_back(waitOnly);
        map = "SCION_SPAWN_FDS=v2;" + std::to_string((uintptr_t)waitOnly) + ":" +
              std::to_string(GetCurrentProcessId()) + ";";
    }
    for (const auto &[fd, file] : files) {
        if (!file.pass) continue;
        if (!macho && (fd > 2 || file.socket)) {
            TRACE("spawn rejected descriptor %d for native program\n",fd);
            return -45;
        }
        if (file.socket) continue;
        if (package && GetFileType(file.handle) != FILE_TYPE_PIPE &&
            GetFileType(file.handle) != FILE_TYPE_CHAR) return -D_EACCES;
        HANDLE h = nullptr;
        if (!DuplicateHandle(GetCurrentProcess(), file.handle, GetCurrentProcess(), &h,
                             0, TRUE, DUPLICATE_SAME_ACCESS)) return werr();
        granted.handles.push_back(h);
        if (fd < 3) *stdio[fd] = h;
        if (macho) {
            map += std::to_string(fd) + ":" + std::to_string((uintptr_t)h) + ":" +
                   std::to_string(file.flags) + ";";
            if (map.size() >= 32767) return -D_EMFILE;
        }
    }
    std::vector<spawn_ipc::Ptr> pending;
    SpawnSocketTransfer transfer;
    if (macho) {
        // Guest stderr on a socket bypasses the host CRT. During an opted-in
        // probe collect runtime errors from the child's CRT on the existing
        // diagnostic stream, without adding it to the guest descriptor map.
        auto err = files.find(2);
        if (getenv("SCION_CHILD_DIAGNOSTICS") && err != files.end() &&
            err->second.pass && err->second.socket) {
            HANDLE copy = nullptr, host = GetStdHandle(STD_ERROR_HANDLE);
            if (host && host != INVALID_HANDLE_VALUE && DuplicateHandle(GetCurrentProcess(),host,
                    GetCurrentProcess(),&copy,0,TRUE,DUPLICATE_SAME_ACCESS)) {
                si.StartupInfo.hStdError = copy;
                granted.handles.push_back(copy);
                if (std::none_of(env.begin(),env.end(),[](const auto &kv) {
                        return !_strnicmp(kv.c_str(),"SCION_CHILD_DIAGNOSTICS=",24);
                    })) env.push_back("SCION_CHILD_DIAGNOSTICS=1");
            }
        }
        env.push_back(map);
        if (!transfer.prepare(files,granted,env)) return -D_EMFILE;
        if (!spawn_ipc::prepare(pending,granted,env)) return -D_EMFILE;
    }
    std::stable_sort(env.begin(), env.end(), [](const auto &a, const auto &b) {
        return _stricmp(a.c_str(), b.c_str()) < 0;
    });
    std::wstring block;
    for (const auto &kv : env) {
        if (kv.empty() || kv.find('=') == std::string::npos) return -D_EINVAL;
        block += wide(kv); block += L'\0';
    }
    block += L'\0';
    std::vector<unsigned char> storage;
    const BOOL inherit = !granted.handles.empty();
    if (inherit && !package) {
        SIZE_T size = 0;
        InitializeProcThreadAttributeList(nullptr, 1, 0, &size);
        if (!size) return werr();
        storage.resize(size);
        si.lpAttributeList = (LPPROC_THREAD_ATTRIBUTE_LIST)storage.data();
        if (!InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &size)) return werr();
        if (!UpdateProcThreadAttribute(si.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                granted.handles.data(), granted.handles.size()*sizeof(HANDLE), nullptr, nullptr)) {
            A rc = werr();
            DeleteProcThreadAttributeList(si.lpAttributeList);
            return rc;
        }
    }
    PROCESS_INFORMATION pi{};
    DWORD flags = EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT |
                  (GetConsoleWindow() ? 0 : CREATE_NO_WINDOW) | (transfer.view ? CREATE_SUSPENDED : 0);
    BOOL ok;
    if (package) {
        PSID sid = nullptr;
        if (!ConvertStringSidToSidA(package,&sid)) return -D_EINVAL;
        std::wstring dir = app.substr(0, app.find_last_of(L"\\/"));
        ok = scion_launch_isolated(app.c_str(), cmd.data(), si, flags, block.data(),
                                   cwd.empty() ? dir.c_str() : cwd.c_str(), &pi, sid, granted.handles);
        DWORD failure = ok ? ERROR_SUCCESS : GetLastError();
        LocalFree(sid);
        if (!ok) {
            TRACE("LPAC launch failed error=%lu\n",failure);
            return werr(failure);
        }
        JOBOBJECT_BASIC_UI_RESTRICTIONS desktop{JOB_OBJECT_UILIMIT_ALL};
        if (!AssignProcessToJobObject(job.value,pi.hProcess) ||
            !SetInformationJobObject(job.value,JobObjectBasicUIRestrictions,&desktop,sizeof(desktop))) {
            DWORD assignment = GetLastError();
            TerminateProcess(pi.hProcess,70);
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
            TRACE("LPAC launch failed error=%lu\n",assignment);
            return werr(assignment);
        }
        if (g_trace) scion_lpac::diagnostic("[scion] verified LPAC child pid=%lu\n",pi.dwProcessId);
    } else {
        ok = CreateProcessW(app.empty() ? nullptr : app.c_str(), cmd.data(), nullptr, nullptr,
                            inherit, flags, block.data(), cwd.empty() ? nullptr : cwd.c_str(),
                            &si.StartupInfo, &pi);
    }
    DWORD error = ok ? ERROR_SUCCESS : GetLastError();
    if (si.lpAttributeList) DeleteProcThreadAttributeList(si.lpAttributeList);
    if (!ok) return werr(error);
    if (transfer.view || package) {
        // This is our own as-yet unstarted child. Never leave a suspended
        // process behind or run it with a partial descriptor table.
        if ((transfer.view && !transfer.fill(pi.dwProcessId)) || ResumeThread(pi.hThread) == (DWORD)-1) {
            TerminateProcess(pi.hProcess,70);
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
            return -D_EIO;
        }
        for (const auto &entry : files)
            if (entry.second.pass && entry.second.socket) host_forwarded_stdio(entry.second.socket);
        if (transfer.view) TRACE("spawn transferred %zu socketpair descriptors to Mach-O child\n",transfer.sockets.size());
    }
    CloseHandle(pi.hThread);
    g_children[pi.dwProcessId] = pi.hProcess;
    if (terminate) child_term_events.emplace(pi.dwProcessId,std::move(terminate));
    spawn_ipc::attach(pending,pi.hProcess);
    return pi.dwProcessId;
}
#endif

static A proc_spawn(dspawn *s) {
    std::string path = GP<char>(s->path) ? GP<char>(s->path) : "";
    std::vector<std::string> args = strings(s->argv), env = strings(s->envp);
    if (path.empty()) return -D_ENOENT;
#ifdef SCION_WINDOWS_ARM64_NATIVE
    // Only proc_spawn may populate this private startup channel.
    env.erase(std::remove_if(env.begin(), env.end(), [](const auto &kv) {
        return !_strnicmp(kv.c_str(),"SCION_RAW_ARGS=",15) || !_strnicmp(kv.c_str(),"SCION_SPAWN_FDS=",16) ||
               !_strnicmp(kv.c_str(),"SCION_SPAWN_IPC=",16) || !_strnicmp(kv.c_str(),"SCION_SPAWN_SOCKETS=",20);
    }), env.end());
#endif
    std::wstring app, cmd, cwd;
    bool macho = false;
    size_t slash = path.find_last_of('/');
    std::string base = path.substr(slash == std::string::npos ? 0 : slash + 1);
    if (path == "/usr/bin/caffeinate") {   /* keeps the computer awake while it runs: scion does it (install.cpp) */
        wchar_t self[MAX_PATH * 2]; GetModuleFileNameW(nullptr, self, MAX_PATH * 2);
        app = self; quote(cmd, app); quote(cmd, L"caffeinate");
        for (size_t i = 1; i < args.size(); i++) quote(cmd, wide(args[i]));
    }
    bool unix_bin = false;
    for (const char *d : {"/bin/", "/usr/bin/", "/usr/local/bin/", "/sbin/", "/usr/sbin/", "/opt/homebrew/bin/"})
        if (path.rfind(d, 0) == 0 && slash == strlen(d) - 1) unix_bin = true;
    std::wstring wp = slash == std::string::npos && s->search ? std::wstring() : darwin_to_win(path.c_str(), D_AT_FDCWD);
    if (!cmd.empty()) {
    } else if (!wp.empty() && exists(wp)) {
        HANDLE f = CreateFileW(wp.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
        if (f == INVALID_HANDLE_VALUE) return werr();
        unsigned char m[4] = {}; DWORD got = 0;
        ReadFile(f, m, 4, &got, nullptr);
        CloseHandle(f);
        macho = got == 4 && is_macho(m);
        app = wp;
    } else if (s->search || unix_bin) {
        app = on_path(base);
        if (app.empty()) {
            /* no sh.exe: "sh -c <command>" runs the command with cmd.exe (ponytail: cmd's syntax, not sh's) */
            if ((base == "sh" || base == "bash") && args.size() == 3 && args[1] == "-c")
                cmd = L"cmd.exe /d /s /c \"" + wide(args[2]) + L"\"";
            else return -D_ENOENT;
        }
    } else return -D_ENOENT;
    if (cmd.empty()) {
        if (macho) {
            /* this scion runs it; the arguments are passed as they are (SCION_RAW_ARGS), the program by its Windows
             * path and by the Darwin path it is known by */
            wchar_t self[MAX_PATH * 2];
            DWORD n = GetModuleFileNameW(nullptr, self, MAX_PATH * 2);
            if (!n || n >= MAX_PATH * 2) return -D_ENAMETOOLONG;
            quote(cmd, self); quote(cmd, app); quote(cmd, wide(path));
            for (size_t i = 1; i < args.size(); i++) quote(cmd, wide(args[i]));
            env.push_back("SCION_RAW_ARGS=1");
            app = self;
        } else for (size_t i = 0; i < args.size(); i++) quote(cmd, wide(i == 0 && args[0].empty() ? base : args[i]));
        if (cmd.empty()) quote(cmd, app);
    } else if (base != "caffeinate") app.clear();

#ifndef SCION_WINDOWS_ARM64_NATIVE
    /* the descriptors after the file actions: only 0-2 reach the child */
    std::map<int, HANDLE> fds;
    std::vector<int> opened;
    auto handle = [&](int fd) { auto it = fds.find(fd); return it != fds.end() ? it->second : host_fd_handle(fd); };
    A rc = 0;
    for (int i = 0; i < s->nactions && !rc; i++) {
        dspawn_action &a = GP<dspawn_action>(s->actions)[i];
        switch (a.op) {
        case D_SPAWN_CLOSE: fds[a.fd] = INVALID_HANDLE_VALUE; break;
        case D_SPAWN_DUP2: {
            HANDLE h = handle(a.fd);
            if (h == INVALID_HANDLE_VALUE) rc = -D_EBADF; else fds[a.newfd] = h;
            break;
        }
        case D_SPAWN_OPEN: {
            A fd = g_hc[HC_open](D_AT_FDCWD, (A)a.path, a.oflag, a.mode, 0, 0);
            if (fd < 0) rc = fd; else { opened.push_back((int)fd); fds[a.fd] = host_fd_handle((int)fd); }
            break;
        }
        case D_SPAWN_CHDIR: cwd = darwin_to_win(GP<char>((A)a.path), D_AT_FDCWD); break;
        }
    }
#endif
    /* what Windows programs (scion among them) cannot start without, when the guest's environment lacks it */
    for (const char *k : {"SystemRoot", "SystemDrive", "windir", "ComSpec", "PATHEXT", "TEMP", "TMP", "USERPROFILE", "APPDATA", "LOCALAPPDATA"}) {
        bool have = false;
        for (auto &kv : env) if (!_strnicmp(kv.c_str(), k, strlen(k)) && kv[strlen(k)] == '=') have = true;
        const std::string v = u8env(u8w(k).c_str());
        if (!v.empty() && !have) env.push_back(std::string(k) + "=" + v);
    }
#ifdef SCION_WINDOWS_ARM64_NATIVE
    A result = spawn_arm64(s, app, cmd, env, macho);
    TRACE("posix_spawn %s -> %ld\n", path.c_str(), (long)result);
    if (g_trace && macho && result > 0) {
        // Identify the process role without logging arbitrary user arguments.
        for (const auto &arg : args) {
            if (arg.rfind("--type=",0) != 0) continue;
            for (const char *kind : {"renderer","gpu-process","utility","zygote","broker","plugin","crashpad-handler"})
                if (arg.compare(7,std::string::npos,kind) == 0) {
                    scion_lpac::diagnostic("[scion] child role pid=%ld type=%s\n",(long)result,kind);
                    break;
                }
            break;
        }
    }
    return result;
#else
    std::wstring block;
    for (auto &kv : env) { block += wide(kv); block += L'\0'; }
    block += L'\0';
    DWORD pid = 0;
    if (!rc) {
        std::lock_guard<std::mutex> l(g_pmu);
        STARTUPINFOW si{}; si.cb = sizeof si; si.dwFlags = STARTF_USESTDHANDLES;
        HANDLE *std_[3] = {&si.hStdInput, &si.hStdOutput, &si.hStdError};
        for (int i = 0; i < 3; i++) {
            HANDLE h = handle(i);
            *std_[i] = nullptr;
            if (h != INVALID_HANDLE_VALUE && h) DuplicateHandle(GetCurrentProcess(), h, GetCurrentProcess(), std_[i], 0, TRUE, DUPLICATE_SAME_ACCESS);
        }
        PROCESS_INFORMATION pi{};
        DWORD flags = CREATE_UNICODE_ENVIRONMENT | (GetConsoleWindow() ? 0 : CREATE_NO_WINDOW);
        if (CreateProcessW(app.empty() ? nullptr : app.c_str(), &cmd[0], nullptr, nullptr, TRUE, flags, &block[0],
                           cwd.empty() ? nullptr : cwd.c_str(), &si, &pi)) {
            CloseHandle(pi.hThread);
            pid = pi.dwProcessId;
            g_children[pid] = pi.hProcess;
        } else rc = werr();
        for (int i = 0; i < 3; i++) if (*std_[i]) CloseHandle(*std_[i]);
    }
    for (int fd : opened) g_hc[HC_close](fd, 0, 0, 0, 0, 0);
    TRACE("posix_spawn %s -> %ld\n", path.c_str(), rc ? (long)rc : (long)pid);
    return rc ? rc : (A)pid;
#endif
}

enum : DWORD { KILLED = 0xC5C10000 };   /* exit code of a process kill() ended: KILLED | signal */
DWORD scion_signal_status(unsigned sig) { return KILLED | (sig & 0x7f); }
static A proc_wait(A pid, A status, A options) {
    std::vector<DWORD> pids; std::vector<HANDLE> hs;
    {
        std::lock_guard<std::mutex> l(g_pmu);
        for (auto &c : g_children) if (pid <= 0 || (DWORD)pid == c.first) { pids.push_back(c.first); hs.push_back(c.second); }
    }
    if (hs.empty()) return -D_ECHILD;
    if (hs.size() > MAXIMUM_WAIT_OBJECTS) { hs.resize(MAXIMUM_WAIT_OBJECTS); pids.resize(MAXIMUM_WAIT_OBJECTS); }   /* ponytail: 64 children waited for together */
    DWORD r = WaitForMultipleObjects((DWORD)hs.size(), hs.data(), FALSE, (options & D_WNOHANG) ? 0 : INFINITE);
    if (r == WAIT_TIMEOUT) return 0;
    if (r >= WAIT_OBJECT_0 + hs.size()) return werr();
    DWORD code = 0, which = pids[r - WAIT_OBJECT_0];
#ifdef SCION_WINDOWS_ARM64_NATIVE
    const bool diagnostics = g_trace || getenv("SCION_CHILD_DIAGNOSTICS");
    ULONGLONG elapsed = 0;
#endif
    {
        std::lock_guard<std::mutex> l(g_pmu);
        auto it = g_children.find(which);
        if (it == g_children.end() || it->second != hs[r-WAIT_OBJECT_0]) return -D_ECHILD;
        if (!GetExitCodeProcess(it->second,&code)) return werr();
#ifdef SCION_WINDOWS_ARM64_NATIVE
        if (diagnostics) {
            FILETIME start{}, finish{}, kernel{}, user{};
            if (GetProcessTimes(it->second,&start,&finish,&kernel,&user)) {
                auto ticks = [](FILETIME t) { return ((ULONGLONG)t.dwHighDateTime<<32) | t.dwLowDateTime; };
                if (ticks(finish) > ticks(start)) elapsed = (ticks(finish)-ticks(start))/10000;
            }
        }
        child_term_events.erase(which);
#endif
        CloseHandle(it->second);
        g_children.erase(it);
    }
    TRACE("waitpid child %lu exited %#lx\n",which,code);
#ifdef SCION_WINDOWS_ARM64_NATIVE
    if (diagnostics) {
        // A kill request may race a normal exit. Only the actual wait
        // result identifies a guest signal delivered by Scion.
        unsigned signal = (code & 0xFFFFFF00) == KILLED ? code & 0x7f : 0;
        scion_lpac::diagnostic("[scion:child] parent=%lu pid=%lu exit=%lu signal=%u elapsed_ms=%llu\n",
                               GetCurrentProcessId(),which,code,signal,elapsed);
    }
#endif
    if (int *st = GP<int>(status)) *st = (code & 0xFFFFFF00) == KILLED ? (int)(code & 0x7f) : (int)((code & 0xff) << 8);
    return which;
}

static A proc_kill(A pid, A sig) {
    HANDLE h = nullptr; bool own = false;
#ifdef SCION_WINDOWS_ARM64_NATIVE
    if (g_trace || getenv("SCION_CHILD_DIAGNOSTICS"))
        scion_lpac::diagnostic("[scion] kill sender=%lu target=%lld signal=%lld\n",GetCurrentProcessId(),
                               (long long)pid,(long long)sig);
#endif
    {
        std::lock_guard<std::mutex> l(g_pmu);
        auto it = g_children.find((DWORD)pid);
        if (it != g_children.end()) { h = it->second; own = true; }
#ifdef SCION_WINDOWS_ARM64_NATIVE
        if (own && sig == 15) {
            auto event = child_term_events.find((DWORD)pid);
            if (event != child_term_events.end()) {
                // Never wait on the guest's signal handler. Standard Unix
                // signals may coalesce before delivery.
                return SetEvent(event->second.get()) ? 0 : werr();
            }
        }
#endif
    }
    if (!h) h = OpenProcess(PROCESS_TERMINATE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
    if (!h) return GetLastError() == ERROR_ACCESS_DENIED ? -D_EPERM : -D_ESRCH;
    DWORD code = 0;
    A rc = 0;
    if (!GetExitCodeProcess(h, &code) || code != STILL_ACTIVE) rc = own ? 0 : -D_ESRCH;   /* (a zombie for kill(0)) */
    else if (sig == 0 || sig == 16 || sig == 19 || sig == 20 || sig == 28 || sig == 29) rc = 0;   /* URG CONT CHLD WINCH INFO: ignored by default */
    else if (sig == 17 || sig == 18) rc = -45;   /* ponytail: no stopping (STOP, TSTP) */
    else if (!TerminateProcess(h, scion_signal_status((unsigned)sig))) rc = werr();
    if (!own) CloseHandle(h);
    return rc;
}

/* GlobalMemoryStatusEx, GetSystemTimes (kernel time includes idle) and this process's counters; no load averages */
static A proc_stats(dstats *s) {
    MEMORYSTATUSEX m{sizeof m};
    if (GlobalMemoryStatusEx(&m)) { s->mem_total = m.ullTotalPhys; s->mem_free = s->mem_available = m.ullAvailPhys; }
    auto ns = [](FILETIME t) { return (((uint64_t)t.dwHighDateTime << 32) | t.dwLowDateTime) * 100; };
    FILETIME idle, kern, user, c, e;
    if (GetSystemTimes(&idle, &kern, &user)) { s->cpu_idle = ns(idle); s->cpu_system = ns(kern) - ns(idle); s->cpu_user = ns(user); }
    if (GetProcessTimes(GetCurrentProcess(), &c, &e, &kern, &user)) { s->self_system = ns(kern); s->self_user = ns(user); }
    PROCESS_MEMORY_COUNTERS_EX pm{}; pm.cb = sizeof pm;
    if (K32GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&pm, sizeof pm)) {
        s->self_resident = pm.WorkingSetSize; s->self_resident_peak = pm.PeakWorkingSetSize; s->self_virtual = pm.PrivateUsage;
    }
    if (HANDLE h = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0); h != INVALID_HANDLE_VALUE) {   /* this process's threads */
        THREADENTRY32 te; te.dwSize = sizeof te;
        for (BOOL ok = Thread32First(h, &te); ok; ok = Thread32Next(h, &te))
            if (te.th32OwnerProcessID == GetCurrentProcessId()) s->self_threads++;
        CloseHandle(h);
    }
    SYSTEM_POWER_STATUS ps; s->bat_percent = s->bat_minutes = -1;
    if (GetSystemPowerStatus(&ps)) {
        s->bat_ac = ps.ACLineStatus == 1;
        if (!(ps.BatteryFlag & 128) && ps.BatteryLifePercent <= 100) {   /* 128: no battery */
            s->bat_percent = ps.BatteryLifePercent; s->bat_charging = (ps.BatteryFlag & 8) != 0;
            if (ps.BatteryLifeTime != (DWORD)-1) s->bat_minutes = (int32_t)(ps.BatteryLifeTime / 60);
        }
    }
    return 0;
}
#else
/* ======================================================================= Linux */
A host_open_flags(A fl);   /* host_linux.cpp */
static const int g_sigs[32] = {0, SIGHUP, SIGINT, SIGQUIT, SIGILL, SIGTRAP, SIGABRT, 0 /* EMT */, SIGFPE, SIGKILL, SIGBUS,
    SIGSEGV, SIGSYS, SIGPIPE, SIGALRM, SIGTERM, SIGURG, SIGSTOP, SIGTSTP, SIGCONT, SIGCHLD, SIGTTIN, SIGTTOU, SIGIO,
    SIGXCPU, SIGXFSZ, SIGVTALRM, SIGPROF, SIGWINCH, 0 /* INFO */, SIGUSR1, SIGUSR2};   /* by Darwin number */
static int to_darwin(int s) { for (int i = 1; i < 32; i++) if (g_sigs[i] == s) return i; return s; }

static A proc_spawn(dspawn *s) {
    std::string path = GP<char>(s->path) ? GP<char>(s->path) : "";
    std::vector<std::string> args = strings(s->argv), env = strings(s->envp);
    if (path.empty()) return -ENOENT;
    if (s->search && path.find('/') == std::string::npos) {
        std::string found;
        const char *p = getenv("PATH");
        std::string dirs = p ? p : "/usr/bin:/bin";
        for (size_t i = 0; found.empty() && i <= dirs.size();) {
            size_t j = dirs.find(':', i); if (j == std::string::npos) j = dirs.size();
            std::string f = (j > i ? dirs.substr(i, j - i) : ".") + "/" + path;
            if (access(f.c_str(), X_OK) == 0) found = f;
            i = j + 1;
        }
        if (found.empty()) return -ENOENT;
        path = found;
    }
    if (path == "/usr/bin/caffeinate" && access(path.c_str(), X_OK)) {
        /* keeps the computer awake while it runs: systemd-inhibit does, around something that lasts as long. -t seconds, -w
         * process; without -d only the sleep of the computer is held off, not the screen's */
        std::string t, w; bool screen = false; std::vector<std::string> run;
        for (size_t i = 1; i < args.size() && run.empty(); i++) {
            if (args[i][0] != '-') { run.assign(args.begin() + i, args.end()); break; }
            screen |= args[i].find('d') != std::string::npos;
            char last = args[i].back();
            if ((last == 't' || last == 'w') && i + 1 < args.size()) (last == 't' ? t : w) = args[++i];
        }
        if (run.empty()) run = w.empty() ? std::vector<std::string>{"sleep", t.empty() ? "infinity" : t} : std::vector<std::string>{"tail", "--pid=" + w, "-f", "/dev/null"};
        if (!w.empty() && !t.empty()) run.insert(run.begin(), {"timeout", t});
        args = {"systemd-inhibit", screen ? "--what=idle:sleep" : "--what=sleep", "--who=Scion", "--why=An app keeps the computer awake"};
        args.insert(args.end(), run.begin(), run.end());
        path = "/usr/bin/systemd-inhibit";
    }
    int f = open(path.c_str(), O_RDONLY | O_CLOEXEC);
    if (f < 0) return -errno;
    unsigned char m[4] = {};
    bool macho = read(f, m, 4) == 4 && is_macho(m);
    close(f);
    std::string exe = path;
    if (macho) {   /* this scion runs it */
        char self[4096]; ssize_t n = readlink("/proc/self/exe", self, sizeof self - 1);
        if (n <= 0) return -ENOENT;
        exe.assign(self, n);
        args.insert(args.begin(), exe);
        if (args.size() > 1) args[1] = path; else args.push_back(path);
    }
    std::vector<char *> av, ev;
    for (auto &a : args) av.push_back(&a[0]);
    av.push_back(nullptr);
    for (auto &e : env) ev.push_back(&e[0]);
    ev.push_back(nullptr);

    posix_spawn_file_actions_t fa; posix_spawn_file_actions_init(&fa);
    int top = 2;
    for (int i = 0; i < s->nactions; i++) {
        dspawn_action &a = GP<dspawn_action>(s->actions)[i];
        switch (a.op) {
        case D_SPAWN_CLOSE: posix_spawn_file_actions_addclose(&fa, a.fd); break;
        case D_SPAWN_DUP2: posix_spawn_file_actions_adddup2(&fa, a.fd, a.newfd); top = std::max(top, a.newfd); break;
        case D_SPAWN_OPEN: posix_spawn_file_actions_addopen(&fa, a.fd, GP<char>((A)a.path), (int)host_open_flags(a.oflag), a.mode); top = std::max(top, a.fd); break;
        case D_SPAWN_CHDIR: posix_spawn_file_actions_addchdir_np(&fa, GP<char>((A)a.path)); break;
        case D_SPAWN_INHERIT: top = std::max(top, a.fd); break;
        }
    }
    /* POSIX_SPAWN_CLOEXEC_DEFAULT: what the actions do not name stays here (ponytail: anything up to the highest
     * descriptor they name is inherited) */
#ifdef __ANDROID__
    if (s->close_others)   /* bionic has no addclosefrom: close each descriptor open now above the highest named */
        if (DIR *d = opendir("/proc/self/fd")) {
            int self_fd = dirfd(d);
            while (dirent *e = readdir(d)) { int fd = atoi(e->d_name); if (fd > top && fd != self_fd) posix_spawn_file_actions_addclose(&fa, fd); }
            closedir(d);
        }
#else
    if (s->close_others) posix_spawn_file_actions_addclosefrom_np(&fa, top + 1);
#endif
    /* the child starts with no blocked signals and default handling of those scion ignores (SIGPIPE) */
    posix_spawnattr_t at; posix_spawnattr_init(&at);
    sigset_t none, def; sigemptyset(&none); sigemptyset(&def); sigaddset(&def, SIGPIPE);
    posix_spawnattr_setsigmask(&at, &none); posix_spawnattr_setsigdefault(&at, &def);
    posix_spawnattr_setflags(&at, POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF);
    pid_t pid = 0;
    int r = posix_spawn(&pid, exe.c_str(), &fa, &at, av.data(), ev.data());
    posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&at);
    TRACE("posix_spawn %s -> %d\n", path.c_str(), r ? -r : pid);
    return r ? -r : pid;   /* (the errnos it gives match Darwin's) */
}

static A proc_wait(A pid, A status, A options) {
    int st = 0; pid_t r;
    while ((r = waitpid((pid_t)pid, &st, (options & D_WNOHANG) ? WNOHANG : 0)) < 0 && errno == EINTR) {}
    if (r < 0) return -errno;
    if (r > 0) if (int *out = GP<int>(status))
        *out = WIFEXITED(st) ? WEXITSTATUS(st) << 8 : WIFSIGNALED(st) ? to_darwin(WTERMSIG(st)) | (WCOREDUMP(st) ? 0x80 : 0)
             : WIFSTOPPED(st) ? 0x7f | to_darwin(WSTOPSIG(st)) << 8 : st;
    return r;
}

static A proc_kill(A pid, A sig) {
    if (sig < 0 || sig >= 32 || (sig && !g_sigs[sig])) return -D_EINVAL;
    return ::kill((pid_t)pid, g_sigs[sig]) ? -errno : 0;
}
/* /proc: meminfo, stat (clock ticks), loadavg and this process's status and times */
static A proc_stats(dstats *s) {
    char line[256]; unsigned long long v;
    if (FILE *f = fopen("/proc/meminfo", "r")) {
        while (fgets(line, sizeof line, f)) {
            if (sscanf(line, "MemTotal: %llu", &v) == 1) s->mem_total = v << 10;
            else if (sscanf(line, "MemFree: %llu", &v) == 1) s->mem_free = v << 10;
            else if (sscanf(line, "MemAvailable: %llu", &v) == 1) s->mem_available = v << 10;
        }
        fclose(f);
    }
    double tick = 1e9 / sysconf(_SC_CLK_TCK);
    if (FILE *f = fopen("/proc/stat", "r")) {
        unsigned long long u = 0, n = 0, sy = 0, id = 0, io = 0, irq = 0, sirq = 0;
        if (fscanf(f, "cpu %llu %llu %llu %llu %llu %llu %llu", &u, &n, &sy, &id, &io, &irq, &sirq) >= 4) {
            s->cpu_user = (uint64_t)(u * tick); s->cpu_nice = (uint64_t)(n * tick);
            s->cpu_system = (uint64_t)((sy + irq + sirq) * tick); s->cpu_idle = (uint64_t)((id + io) * tick);
        }
        fclose(f);
    }
    if (FILE *f = fopen("/proc/loadavg", "r")) { if (fscanf(f, "%lf %lf %lf", &s->load[0], &s->load[1], &s->load[2]) != 3) s->load[0] = 0; fclose(f); }
    if (FILE *f = fopen("/proc/self/status", "r")) {
        while (fgets(line, sizeof line, f)) {
            if (sscanf(line, "VmRSS: %llu", &v) == 1) s->self_resident = v << 10;
            else if (sscanf(line, "VmHWM: %llu", &v) == 1) s->self_resident_peak = v << 10;
            else if (sscanf(line, "VmSize: %llu", &v) == 1) s->self_virtual = v << 10;
            else if (sscanf(line, "Threads: %llu", &v) == 1) s->self_threads = (uint32_t)v;
        }
        fclose(f);
    }
    struct rusage ru;
    if (!getrusage(RUSAGE_SELF, &ru)) {
        s->self_user = (uint64_t)ru.ru_utime.tv_sec * 1000000000 + ru.ru_utime.tv_usec * 1000ull;
        s->self_system = (uint64_t)ru.ru_stime.tv_sec * 1000000000 + ru.ru_stime.tv_usec * 1000ull;
    }
    /* /sys/class/power_supply: the first battery, and whether any mains supply is online */
    s->bat_percent = s->bat_minutes = -1;
    if (DIR *d = opendir("/sys/class/power_supply")) {
        auto rd = [](const std::string &f) { std::string v; if (FILE *x = fopen(f.c_str(), "r")) { char b[64] = {}; if (fgets(b, sizeof b, x)) v = b; fclose(x); } while (!v.empty() && v.back() == '\n') v.pop_back(); return v; };
        while (dirent *e = readdir(d)) {
            std::string dir = std::string("/sys/class/power_supply/") + e->d_name + "/", type = rd(dir + "type");
            if (type == "Mains" && rd(dir + "online") == "1") s->bat_ac = 1;
            if (type == "Battery" && s->bat_percent < 0 && rd(dir + "present") != "0" && !rd(dir + "capacity").empty()) {
                s->bat_percent = atoi(rd(dir + "capacity").c_str());
                s->bat_charging = rd(dir + "status") == "Charging";
            }
        }
        closedir(d);
    }
    return 0;
}
#endif

/* ---------------------------------------------------------------- PROC_LOCATION */
static int64_t now_ms() { return (int64_t)std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::system_clock::now().time_since_epoch()).count(); }
#if !defined(_WIN32) && !defined(__ANDROID__)
/* GeoClue 2 on the system bus, through libgio when it is installed (dlopen: no build dependency). A client is made
 * once and started; its Location property names the latest fix */
static int64_t geoclue(dlocation *l, int timeout_ms) {
    typedef void *(*bus_get_t)(int, void *, void **);
    typedef void *(*call_t)(void *, const char *, const char *, const char *, const char *, void *, const void *, int, int, void *, void **);
    typedef void *(*vnew_t)(const char *, ...);
    typedef void (*vget_t)(void *, const char *, ...);
    typedef void (*unref_t)(void *);
    static void *gio = dlopen("libgio-2.0.so.0", RTLD_NOW | RTLD_LOCAL);
    if (!gio) return -D_EACCES;
    static auto bus_get = (bus_get_t)dlsym(gio, "g_bus_get_sync");
    static auto call = (call_t)dlsym(gio, "g_dbus_connection_call_sync");
    static auto vnew = (vnew_t)dlsym(gio, "g_variant_new");
    static auto vget = (vget_t)dlsym(gio, "g_variant_get");
    static auto unref = (unref_t)dlsym(gio, "g_variant_unref");
    static auto vstring = (vnew_t)dlsym(gio, "g_variant_new_string");
    static auto vuint = (void *(*)(uint32_t))dlsym(gio, "g_variant_new_uint32");
    static auto vgetd = (double (*)(void *))dlsym(gio, "g_variant_get_double");
    static auto vgetu64 = (uint64_t (*)(void *))dlsym(gio, "g_variant_get_uint64");
    static auto vgets = (const char *(*)(void *, size_t *))dlsym(gio, "g_variant_get_string");
    if (!bus_get || !call || !vnew || !vget || !unref || !vstring || !vuint || !vgetd || !vgetu64 || !vgets) return -D_EACCES;
    static std::mutex mu; std::lock_guard<std::mutex> g(mu);
    static void *bus; static std::string client;
    const char *svc = "org.freedesktop.GeoClue2", *props = "org.freedesktop.DBus.Properties";
    if (!bus && !(bus = bus_get(1 /* G_BUS_TYPE_SYSTEM */, nullptr, nullptr))) return -D_EACCES;
    auto get = [&](const char *path, const char *iface, const char *name) -> void * {   /* a property's value, or null */
        void *r = call(bus, svc, path, props, "Get", vnew("(ss)", iface, name), nullptr, 0, 5000, nullptr, nullptr);
        if (!r) return nullptr;
        void *v = nullptr; vget(r, "(v)", &v); unref(r); return v;
    };
    if (client.empty()) {
        void *r = call(bus, svc, "/org/freedesktop/GeoClue2/Manager", "org.freedesktop.GeoClue2.Manager", "GetClient", nullptr, nullptr, 0, 5000, nullptr, nullptr);
        if (!r) return -D_EACCES;
        char *path = nullptr; vget(r, "(o)", &path); client = path ? path : ""; unref(r);
        const char *ci = "org.freedesktop.GeoClue2.Client";
        void *x = call(bus, svc, client.c_str(), props, "Set", vnew("(ssv)", ci, "DesktopId", vstring("scion")), nullptr, 0, 5000, nullptr, nullptr);
        if (x) unref(x);
        x = call(bus, svc, client.c_str(), props, "Set", vnew("(ssv)", ci, "RequestedAccuracyLevel", vuint(8 /* exact */)), nullptr, 0, 5000, nullptr, nullptr);
        if (x) unref(x);
        x = call(bus, svc, client.c_str(), ci, "Start", nullptr, nullptr, 0, 10000, nullptr, nullptr);
        if (!x) { client.clear(); return -D_EACCES; }   /* refused (no agent, or not allowed) */
        unref(x);
    }
    for (int waited = 0;; waited += 100) {
        std::string at;
        if (void *v = get(client.c_str(), "org.freedesktop.GeoClue2.Client", "Location")) { at = vgets(v, nullptr); unref(v); }
        if (!at.empty() && at != "/") {
            const char *li = "org.freedesktop.GeoClue2.Location";
            auto num = [&](const char *n, double dflt) { void *v = get(at.c_str(), li, n); double d = v ? vgetd(v) : dflt; if (v) unref(v); return d; };
            l->lat = num("Latitude", 0); l->lon = num("Longitude", 0); l->hacc = num("Accuracy", -1);
            l->alt = num("Altitude", 0); l->speed = num("Speed", -1); l->course = num("Heading", -1);
            double alt_unknown = -1.7976931348623157e308; if (l->alt <= alt_unknown) l->alt = 0, l->vacc = -1;
            l->time_ms = now_ms();
            if (void *v = get(at.c_str(), li, "Timestamp")) { uint64_t sec = 0, usec = 0; vget(v, "(tt)", &sec, &usec); unref(v); if (sec) l->time_ms = (int64_t)(sec * 1000 + usec / 1000); }
            return 0;
        }
        if (waited >= timeout_ms) return -60;
        usleep(100000);
    }
}
#endif
#ifdef _WIN32
/* Windows' location service: the WinRT Geolocator, through its ABI (vtable slots from Windows.Devices.Geolocation's
 * IDL; MinGW has no header for it) and combase.dll, loaded when first needed. A desktop program gets a position when
 * Settings > Privacy > Location lets desktop apps use it; otherwise the operation fails with E_ACCESSDENIED. */
template<class F> static F slot(void *o, int i) { return (F)(*(void ***)o)[i]; }
static void release(void *o) { if (o) slot<ULONG (WINAPI *)(void *)>(o, 2)(o); }
static int64_t winrt_location(dlocation *l, int timeout_ms) {
    static HMODULE cb = LoadLibraryW(L"combase.dll");
    if (!cb) return -D_EACCES;
    auto ro_init = (HRESULT (WINAPI *)(int))(void *)GetProcAddress(cb, "RoInitialize");
    auto get_factory = (HRESULT (WINAPI *)(void *, REFIID, void **))(void *)GetProcAddress(cb, "RoGetActivationFactory");
    auto mkstr = (HRESULT (WINAPI *)(const WCHAR *, UINT32, void **))(void *)GetProcAddress(cb, "WindowsCreateString");
    auto delstr = (HRESULT (WINAPI *)(void *))(void *)GetProcAddress(cb, "WindowsDeleteString");
    if (!ro_init || !get_factory || !mkstr || !delstr) return -D_EACCES;
    ro_init(1 /* RO_INIT_MULTITHREADED; S_FALSE or RPC_E_CHANGED_MODE when the thread already is */);
    static const GUID IID_IActivationFactory = {0x00000035, 0, 0, {0xc0, 0, 0, 0, 0, 0, 0, 0x46}};
    static const GUID IID_IAsyncInfo = {0x00000036, 0, 0, {0xc0, 0, 0, 0, 0, 0, 0, 0x46}};
    static const GUID IID_IGeolocator = {0xa9c3bf62, 0x4524, 0x4989, {0x8a, 0xa9, 0xde, 0x01, 0x9d, 0x2e, 0x55, 0x1f}};
    const wchar_t *cls = L"Windows.Devices.Geolocation.Geolocator";
    void *name = nullptr, *factory = nullptr, *insp = nullptr, *geo = nullptr, *op = nullptr, *info = nullptr, *pos = nullptr, *coord = nullptr;
    int64_t r = -D_EACCES; int pstatus = 0;
    if (mkstr(cls, (UINT32)wcslen(cls), &name) == S_OK && get_factory(name, IID_IActivationFactory, &factory) == S_OK
        && slot<HRESULT (WINAPI *)(void *, void **)>(factory, 6)(factory, &insp) == S_OK      /* ActivateInstance */
        && slot<HRESULT (WINAPI *)(void *, REFIID, void **)>(insp, 0)(insp, IID_IGeolocator, &geo) == S_OK
        && slot<HRESULT (WINAPI *)(void *, int *)>(geo, 12)(geo, &pstatus) == S_OK            /* LocationStatus */
        && pstatus != 3 && pstatus != 5                       /* Disabled (by the privacy settings), NotAvailable */
        && (timeout_ms > 0 || (r = -60, false))               /* only asking whether there is a location service */
        && slot<HRESULT (WINAPI *)(void *, void **)>(geo, 13)(geo, &op) == S_OK               /* GetGeopositionAsync */
        && slot<HRESULT (WINAPI *)(void *, REFIID, void **)>(op, 0)(op, IID_IAsyncInfo, &info) == S_OK) {
        int status = 0;   /* AsyncStatus: Started, Completed, Canceled, Error */
        for (int waited = 0; slot<HRESULT (WINAPI *)(void *, int *)>(info, 7)(info, &status) == S_OK && status == 0; waited += 50) {
            if (waited >= timeout_ms) { slot<HRESULT (WINAPI *)(void *)>(info, 9)(info); r = -60; break; }   /* Cancel */
            Sleep(50);
        }
        if (status == 1 && slot<HRESULT (WINAPI *)(void *, void **)>(op, 8)(op, &pos) == S_OK          /* GetResults */
            && slot<HRESULT (WINAPI *)(void *, void **)>(pos, 6)(pos, &coord) == S_OK) {           /* Coordinate */
            auto num = [&](int i) { double d = 0; slot<HRESULT (WINAPI *)(void *, double *)>(coord, i)(coord, &d); return d; };
            auto opt = [&](int i, double dflt) {   /* IReference<double>, null when unknown */
                void *ref = nullptr; double d = dflt;
                if (slot<HRESULT (WINAPI *)(void *, void **)>(coord, i)(coord, &ref) == S_OK && ref) {
                    slot<HRESULT (WINAPI *)(void *, double *)>(ref, 6)(ref, &d); release(ref);
                }
                return d;
            };
            l->lat = num(6); l->lon = num(7); l->alt = opt(8, 0); l->hacc = num(9); l->vacc = opt(10, -1);
            l->course = opt(11, -1); l->speed = opt(12, -1);
            if (l->course != l->course) l->course = -1;   /* NaN while not moving */
            int64_t t = 0; slot<HRESULT (WINAPI *)(void *, int64_t *)>(coord, 13)(coord, &t);
            if (t) l->time_ms = (t - 116444736000000000LL) / 10000;   /* DateTime: 100 ns since 1601 */
            r = 0;
        }
    }
    release(coord); release(pos); release(info); release(op); release(geo); release(insp); release(factory);
    if (name) delstr(name);
    return r;
}
#endif

static int64_t proc_location(dlocation *l, int timeout_ms) {
    *l = dlocation{0, 0, 0, -1, -1, -1, -1, now_ms()};
    if (const char *e = getenv("SCION_LOCATION")) {
        if (!strcmp(e, "off")) return -D_EACCES;
        double v[4] = {0, 0, 65, 0}; int n = sscanf(e, "%lf,%lf,%lf,%lf", &v[0], &v[1], &v[2], &v[3]);
        if (n < 2) return -D_EACCES;
        l->lat = v[0]; l->lon = v[1]; l->hacc = v[2]; l->alt = v[3]; l->vacc = n >= 4 ? 10 : -1;
        return 0;
    }
#if defined(_WIN32)
    return winrt_location(l, timeout_ms);
#elif defined(__ANDROID__)
    (void)timeout_ms;
    return -D_EACCES;   /* ponytail: Android's location service needs the app (LocationManager through JNI) */
#else
    return geoclue(l, timeout_ms);
#endif
}

HCABI A hc_proc(A op, A a, A b, A c, A, A) {
    switch (op) {
    case PROC_SPAWN: { dspawn *s = GP<dspawn>(a); return s ? proc_spawn(s) : -D_EINVAL; }
    case PROC_WAIT: return proc_wait(a, b, c);
    case PROC_KILL: return proc_kill(a, b);
    case PROC_STATS: { dstats *s = GP<dstats>(a); if (!s) return -D_EINVAL; *s = dstats{}; return proc_stats(s); }
    case PROC_LOCATION: { dlocation *l = GP<dlocation>(a); return l ? proc_location(l, (int)b) : -D_EINVAL; }
    }
    return -D_EINVAL;
}
