/* Included by host.cpp in the native ARM64 build. Scion advisory locks are
 * local to one Windows user/session. Win32 LockFileEx is mandatory and
 * cannot supply the conflicting PID required by a Darwin F_GETLK query.
 * A named, user-only section per stable file ID holds ranges, never paths
 * or file bytes. It exists only while at least one process has it open. */
#include <aclapi.h>
#include <sddl.h>
namespace advisory {
constexpr int query = 7, set = 8, wait = 9;
constexpr int shared = 1, unlock = 2, exclusive = 3;
constexpr int unsupported = 45, no_locks = 77, overflow = 84;
constexpr uint64_t infinity = uint64_t(1) << 63;
struct DarwinFlock {
    int64_t start, length;
    int32_t pid;
    int16_t type, whence;
};
static_assert(sizeof(DarwinFlock) == 24);
struct Range {
    uint64_t lo, hi;           // half-open, infinity means through EOF
    uint64_t birth, owner;     // owner 0 for POSIX, nonzero for flock
    DWORD pid;
    int type;
};
constexpr unsigned capacity = 256;
struct Page { unsigned count; Range ranges[capacity]; };
struct Table { LONG current; Page pages[2]; };

static uint64_t birth(HANDLE process) {
    FILETIME c, e, k, u;
    if (!GetProcessTimes(process,&c,&e,&k,&u)) return 0;
    return (uint64_t(c.dwHighDateTime)<<32) | c.dwLowDateTime;
}
static bool expired(const Range &r) {
    HANDLE p = OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION,FALSE,r.pid);
    if (!p) return GetLastError() == ERROR_INVALID_PARAMETER;
    uint64_t stamp = birth(p);
    bool gone = WaitForSingleObject(p,0) == WAIT_OBJECT_0 || (stamp && stamp != r.birth);
    CloseHandle(p);
    return gone;
}

static std::wstring key_for(HANDLE h) {
    FILE_ID_INFO id{};
    if (!GetFileInformationByHandleEx(h,FileIdInfo,&id,sizeof id)) return {};
    const char digits[] = "0123456789abcdef";
    std::wstring key = std::to_wstring(id.VolumeSerialNumber) + L".";
    unsigned valid = 0;
    for (unsigned char value : id.FileId.Identifier) {
        valid |= value;
        key += digits[value>>4];
        key += digits[value&15];
    }
    return valid ? key : std::wstring();
}

struct Security {
    alignas(TOKEN_USER) BYTE user[sizeof(TOKEN_USER)+SECURITY_MAX_SID_SIZE]{};
    alignas(ACL) BYTE acl[sizeof(ACL)+sizeof(ACCESS_ALLOWED_ACE)+SECURITY_MAX_SID_SIZE]{};
    SECURITY_DESCRIPTOR sd{};
    SECURITY_ATTRIBUTES attrs{sizeof attrs,&sd,FALSE};
    PSID sid = nullptr;
    std::wstring prefix;
    Security() {
        HANDLE token;
        if (!OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&token)) return;
        DWORD n;
        BOOL ok = GetTokenInformation(token,TokenUser,user,sizeof user,&n);
        CloseHandle(token);
        if (!ok) return;
        sid = reinterpret_cast<TOKEN_USER *>(user)->User.Sid;
        PACL list = reinterpret_cast<PACL>(acl);
        LPWSTR text;
        if (!InitializeAcl(list,sizeof acl,ACL_REVISION) ||
            !AddAccessAllowedAce(list,ACL_REVISION,GENERIC_ALL,sid) ||
            !InitializeSecurityDescriptor(&sd,SECURITY_DESCRIPTOR_REVISION) ||
            !SetSecurityDescriptorOwner(&sd,sid,FALSE) ||
            !SetSecurityDescriptorDacl(&sd,TRUE,list,FALSE) ||
            !ConvertSidToStringSidW(sid,&text)) return;
        prefix = std::wstring(L"Local\\Scion.Advisory.v1.") + text + L".";
        LocalFree(text);
    }
    bool trusted(HANDLE object) const {
        PSECURITY_DESCRIPTOR desc = nullptr;
        PSID owner = nullptr;
        PACL dacl = nullptr;
        if (!object || GetSecurityInfo(object,SE_KERNEL_OBJECT,OWNER_SECURITY_INFORMATION |
                                      DACL_SECURITY_INFORMATION,&owner,nullptr,&dacl,nullptr,&desc)) return false;
        void *entry = nullptr;
        bool ok = owner && EqualSid(owner,sid) && dacl && dacl->AceCount == 1 &&
                  GetAce(dacl,0,&entry) && static_cast<ACE_HEADER *>(entry)->AceType == ACCESS_ALLOWED_ACE_TYPE &&
                  EqualSid(&static_cast<ACCESS_ALLOWED_ACE *>(entry)->SidStart,sid);
        LocalFree(desc);
        return ok;
    }
};
struct FileLocks {
    HANDLE mutex = nullptr, section = nullptr;
    Table *table = nullptr;
    std::map<void *,uint64_t> owners;  // local open descriptions, no pointers in the section
    bool held = false;
    ~FileLocks() {
        if (table) UnmapViewOfFile(table);
        if (section) CloseHandle(section);
        if (mutex) CloseHandle(mutex);
    }
    bool open(const std::wstring &key) {
        static Security security;
        if (security.prefix.empty()) return false;
        auto name = security.prefix + key;
        mutex = CreateMutexW(&security.attrs,FALSE,(name + L".mutex").c_str());
        if (!security.trusted(mutex)) return false;
        section = CreateFileMappingW(INVALID_HANDLE_VALUE,&security.attrs,PAGE_READWRITE,0,sizeof(Table),name.c_str());
        if (!security.trusted(section)) return false;
        table = static_cast<Table *>(MapViewOfFile(section,FILE_MAP_WRITE,0,0,sizeof(Table)));
        return table != nullptr;
    }
};
// g_fdmu serializes this process's descriptors and entries. The per-file
// mutex protects only a short transaction, never a blocking lock request.
static std::map<std::wstring,FileLocks> files;
static uint64_t next_owner;
struct Release { HANDLE h; ~Release() { ReleaseMutex(h); } };

static int change(FileLocks &file, const Range &r, DarwinFlock *result, bool closing = false) {
    DWORD rc = WaitForSingleObject(file.mutex,5000);
    if (rc != WAIT_OBJECT_0 && rc != WAIT_ABANDONED) return -D_EIO;
    Release done{file.mutex};
    // A process dying mid-update leaves the previous complete page intact.
    LONG index = InterlockedCompareExchange(&file.table->current,0,0);
    if (index < 0 || index > 1) return -D_EIO;
    const Page &page = file.table->pages[index];
    unsigned count = page.count;
    if (count > capacity) return -D_EIO;
    std::vector<Range> updated;
    updated.reserve(count+2);
    Range blocker{};
    for (unsigned i=0; i<count; ++i) {
        Range b = page.ranges[i];
        if (b.lo >= b.hi || b.hi > infinity || (b.type != shared && b.type != exclusive) ||
            !b.pid || !b.birth) return -D_EIO;
        bool mine = b.pid == r.pid && b.birth == r.birth;
        if (!mine && expired(b)) continue;
        if (closing) {
            if (!mine || (b.owner && b.owner != r.owner)) updated.push_back(b);
        } else if (b.hi <= r.lo || b.lo >= r.hi) {
            updated.push_back(b);
        } else if (!mine || b.owner != r.owner) {
            if (r.type != unlock && (r.type == exclusive || b.type == exclusive) &&
                (!blocker.pid || b.lo < blocker.lo)) blocker = b;
            updated.push_back(b);
        } else {
            if (b.lo < r.lo) { Range left = b; left.hi = r.lo; updated.push_back(left); }
            if (b.hi > r.hi) { b.lo = r.hi; updated.push_back(b); }
        }
    }
    if (result) {
        if (!blocker.pid) result->type = unlock;
        else {
            result->whence = 0;
            result->start = blocker.lo;
            result->length = blocker.hi == infinity ? 0 : blocker.hi-blocker.lo;
            result->type = blocker.type;
            result->pid = blocker.pid;
        }
        return 0;
    }
    if (blocker.pid) return -D_EAGAIN;
    if (!closing && r.type != unlock) updated.push_back(r);
    std::sort(updated.begin(),updated.end(),[](const Range &a, const Range &b) {
        if (a.pid != b.pid) return a.pid < b.pid;
        if (a.owner != b.owner) return a.owner < b.owner;
        return a.lo < b.lo;
    });
    Page &next = file.table->pages[1-index];
    unsigned n = 0;
    bool held = false;
    for (auto &b : updated) {
        held |= b.pid == r.pid && b.birth == r.birth;
        if (n) {
            Range &last = next.ranges[n-1];
            if (last.pid == b.pid && last.owner == b.owner && last.birth == b.birth &&
                last.type == b.type && last.hi == b.lo) {
                last.hi = b.hi;
                continue;
            }
        }
        if (n == capacity) return -no_locks;
        next.ranges[n++] = b;
    }
    next.count = n;
    InterlockedExchange(&file.table->current,1-index);
    file.held = held;
    return 0;
}

static int normalize(Fd &f, const DarwinFlock &record, Range &range) {
    if (record.type != shared && record.type != exclusive && record.type != unlock) return -D_EINVAL;
    LARGE_INTEGER base{};
    switch (record.whence) {
    case 0: break;
    case 1:
        if (!SetFilePointerEx(f.h,LARGE_INTEGER{},&base,FILE_CURRENT)) return -D_EIO;
        break;
    case 2:
        if (!GetFileSizeEx(f.h,&base)) return -D_EIO;
        break;
    default: return -D_EINVAL;
    }
    int64_t offset;
    if (__builtin_add_overflow(base.QuadPart,record.start,&offset)) return -overflow;
    if (offset < 0) return -D_EINVAL;
    range.lo = offset;
    range.hi = infinity;
    if (record.length < 0) {
        if (record.length < -offset) return -D_EINVAL;
        range.lo = offset + record.length;
        range.hi = offset;
    } else if (record.length > 0) {
        range.hi = range.lo + uint64_t(record.length);
        if (range.hi > infinity) return -overflow;
    }
    range.type = record.type;
    return 0;
}
} // namespace advisory

// hc_close holds g_fdmu. POSIX locks disappear when any descriptor on the
// file closes. A flock survives until the last dup of its description closes.
static void scion_locks_close(Fd &f) {
    using namespace advisory;
    if (files.empty() || f.kind != FD_FILE || f.dev) return;
    auto it = files.find(key_for(f.h));
    if (it == files.end()) return;
    auto &file = it->second;
    auto owner = file.owners.find(f.file_lock.get());
    uint64_t id = 0;
    if (owner != file.owners.end() && f.file_lock.use_count() == 1) {
        id = owner->second;
        file.owners.erase(owner);
    }
    Range r{0,infinity,birth(GetCurrentProcess()),id,GetCurrentProcessId(),unlock};
    change(file,r,nullptr,true);
    if (!file.held) files.erase(it);
}

int scion_file_lock(int fd, int command, void *darwin_flock) {
    using namespace advisory;
    DarwinFlock record{};
    bool flock = (command & ~15) == 0x100;
    bool blocking = flock ? !(command & 4) : command == wait;
    if (flock) {
        switch (command & 11) {
        case 1: record.type = shared; break;
        case 2: record.type = exclusive; break;
        case 8: record.type = unlock; break;
        default: return -D_EINVAL;
        }
    } else {
        if (command < query || command > wait) return -D_EINVAL;
        if (!darwin_flock || !ReadProcessMemory(GetCurrentProcess(),darwin_flock,&record,sizeof record,nullptr))
            return -D_EFAULT;
        if (command == query && record.type == unlock) return -D_EINVAL;
    }
    Range r{0,infinity,birth(GetCurrentProcess()),0,GetCurrentProcessId(),0};
    if (!r.birth) return -D_EIO;
    std::weak_ptr<void> description;
    std::wstring key;
    DWORD delay = 1;
    for (;;) {
        std::unique_lock<std::mutex> guard(g_fdmu);
        if (fd < 0 || size_t(fd) >= g_fds.size() || g_fds[fd].kind == FD_FREE) return -D_EBADF;
        auto &f = g_fds[fd];
        if (f.kind != FD_FILE || !f.file_lock || GetFileType(f.h) != FILE_TYPE_DISK) return -unsupported;
        if (key.empty()) {
            if (!flock && command != query &&
                ((record.type == shared && f.write_only) || (record.type == exclusive && f.read_only))) return -D_EBADF;
            int error = normalize(f,record,r);
            if (error) return error;
            key = key_for(f.h);
            if (key.empty()) return -unsupported;
            description = f.file_lock;
        } else if (description.lock() != f.file_lock) return -D_EBADF;
        auto [it,created] = files.try_emplace(key);
        auto &file = it->second;
        if (created && !file.open(key)) { files.erase(it); return -D_EACCES; }
        if (flock) {
            auto owner = file.owners.find(f.file_lock.get());
            r.owner = owner == file.owners.end() ? ++next_owner : owner->second;
        }
        int rc = change(file,r,command == query ? &record : nullptr);
        /* flock upgrades need not be atomic. Two holders converting SH to
         * EX must both be able to let go of SH before sleeping. POSIX byte
         * locks keep their original ranges while an upgrade is pending. */
        if (rc == -D_EAGAIN && flock && blocking && r.type == exclusive &&
            file.owners.count(f.file_lock.get())) {
            Range release = r;
            release.type = unlock;
            int error = change(file,release,nullptr);
            if (error) return error;
            file.owners.erase(f.file_lock.get());
        }
        if (!rc && flock) {
            if (r.type == unlock) file.owners.erase(f.file_lock.get());
            else file.owners[f.file_lock.get()] = r.owner;
        }
        if (!file.held) files.erase(it);
        if (rc != -D_EAGAIN || !blocking) {
            if (!rc && command == query) {
                uint64_t addr = (uint64_t)darwin_flock, lo, hi;
                int prot;
                if (!host_mem_query(addr,&lo,&hi,&prot) || !(prot & 2) || hi-addr < sizeof record) return -D_EFAULT;
                memcpy(darwin_flock,&record,sizeof record);
            }
            return rc;
        }
        guard.unlock();
        Sleep(delay);
        if (delay < 32) delay *= 2;
    }
}
