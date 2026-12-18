/* Bounded, live FSEvents subscriptions for the Windows ARM64 host.
 * The guest owns the callback, run loop and context. Never call guest code
 * from a Windows completion routine or return Windows handles to the guest. */
#ifndef NTDDI_VERSION
#define NTDDI_VERSION 0x0A000004 // Windows 10 RS3, ReadDirectoryChangesExW
#endif
#include "scion.h"
#include <algorithm>
#include <memory>
#include <mutex>
#include <string_view>

namespace {
using std::wstring;
using View = std::wstring_view;
constexpr unsigned MaxPaths = 32, MaxStreams = 16;
struct Event {
    uint32_t index, flags;
    char relative[4096];
};
static_assert(sizeof(Event) == 4104);

bool equal(View a, View b) {
    return a.size() == b.size() &&
           CompareStringOrdinal(a.data(), (int)a.size(), b.data(), (int)b.size(), TRUE) == CSTR_EQUAL;
}

wstring absolute(const wstring &path) {
    if (path.empty() || path.starts_with(L"\\\\")) return {};
    wstring full(32768, L'\0');
    DWORD n = GetFullPathNameW(path.c_str(), (DWORD)full.size(), full.data(), nullptr);
    if (n < 4 || n >= full.size() || full[1] != L':' || full[2] != L'\\') return {};
    full.resize(n);
    while (full.back() == L'\\') full.pop_back();
    return full;
}

bool child(View path, View root) {
    return root.size() > 3 && path.size() > root.size() && path[root.size()] == L'\\' &&
           equal(path.substr(0, root.size()), root);
}

// Only explicitly selected, existing local paths below the application's
// working directory or home. Never subscribe to a whole drive, whole home,
// UNC share, junction, or symbolic link. No fallback to a broader ancestor.
bool approved(const wstring &path) {
    if (path.empty() || path.find_first_of(L":*?", 2) != wstring::npos) return false;
    const wchar_t *env = _wgetenv(L"HOME");
    if (!env || !*env) env = _wgetenv(L"USERPROFILE");
    auto home = env ? absolute(env) : wstring();
    auto cwd = absolute(L".");
    if (equal(path, home) || (!child(path, cwd) && !child(path, home))) return false;
    if (GetDriveTypeW(path.substr(0, 3).c_str()) != DRIVE_FIXED) return false;
    for (size_t start = 3; start < path.size();) {
        auto end = path.find(L'\\', start);
        auto prefix = path.substr(0, end);
        if (prefix.back() == L' ' || prefix.back() == L'.') return false;
        auto attrs = GetFileAttributesW(prefix.c_str());
        if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
        if (end == wstring::npos) break;
        start = end + 1;
    }
    return true;
}

struct Watch {
    HANDLE dir = INVALID_HANDLE_VALUE;
    OVERLAPPED io{};
    alignas(8) unsigned char data[32768];
    DWORD offset = 0, size = 0;
    bool pending = false, watchRoot = false;
    wstring root, file;

    void closeDirectory() {
        if (pending) {
            CancelIoEx(dir, &io);
            DWORD ignored;
            GetOverlappedResult(dir, &io, &ignored, TRUE);
            pending = false;
        }
        if (dir != INVALID_HANDLE_VALUE) CloseHandle(dir);
        dir = INVALID_HANDLE_VALUE;
    }
    ~Watch() {
        closeDirectory();
        if (io.hEvent) CloseHandle(io.hEvent);
    }

    bool stillAtRoot() const {
        FILE_STANDARD_INFO info{};
        if (!GetFileInformationByHandleEx(dir, FileStandardInfo, &info, sizeof(info)) || info.DeletePending)
            return false;
        wstring resolved(root.size() + 5, L'\0');
        DWORD n = GetFinalPathNameByHandleW(dir, resolved.data(), (DWORD)resolved.size(), FILE_NAME_NORMALIZED);
        if (!n || n >= resolved.size()) return false;
        resolved.resize(n);
        return resolved.starts_with(L"\\\\?\\") && equal(View(resolved).substr(4), root);
    }

    int retire(Event &out) {
        // Do not follow a moved tree outside its original scope. A stream
        // may still have other roots, whose original indices must not move.
        closeDirectory();
        ResetEvent(io.hEvent);
        out.relative[0] = 0;
        out.flags = 0x0001 | (watchRoot ? 0x0020 : 0x0004);
        return 1;
    }

    bool arm() {
        constexpr DWORD mask = FILE_NOTIFY_CHANGE_FILE_NAME | FILE_NOTIFY_CHANGE_DIR_NAME |
                               FILE_NOTIFY_CHANGE_ATTRIBUTES | FILE_NOTIFY_CHANGE_SIZE |
                               FILE_NOTIFY_CHANGE_LAST_WRITE;
        ResetEvent(io.hEvent);
        io.Internal = io.InternalHigh = 0;
        pending = ReadDirectoryChangesExW(dir, data, sizeof(data), file.empty(), mask, nullptr,
                                          &io, nullptr, ReadDirectoryNotifyExtendedInformation) ||
                  GetLastError() == ERROR_IO_PENDING;
        return pending;
    }

    bool open(const char *name, unsigned flags) {
        if (!name || !*name || strnlen(name, 4096) >= 4096) return false;
        watchRoot = (flags & 4) != 0;
        auto path = absolute(darwin_to_win(name, -1));
        if (!approved(path)) return false;
        if (!(GetFileAttributesW(path.c_str()) & FILE_ATTRIBUTE_DIRECTORY)) {
            auto sep = path.rfind(L'\\');
            file = path.substr(sep + 1);
            path.resize(sep);
            if (!approved(path)) return false;
        }
        dir = CreateFileW(path.c_str(), FILE_LIST_DIRECTORY,
                          FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                          OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT |
                          FILE_FLAG_OVERLAPPED, nullptr);
        if (dir == INVALID_HANDLE_VALUE) return false;
        BY_HANDLE_FILE_INFORMATION attrs{};
        if (!GetFileInformationByHandle(dir, &attrs) ||
            !(attrs.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ||
            (attrs.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
        // Reject a changed path or an alias resolved during the open.
        root = std::move(path);
        if (!stillAtRoot()) return false;
        io.hEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
        return io.hEvent && arm();
    }

    // Each completed read can contain several records. Re-arm after the last
    // record and report an explicit rescan if the kernel queue overflowed.
    int next(Event &out) {
        constexpr unsigned rescan = 0x0001 | 0x0004;
        out.relative[0] = 0;
        if (pending) {
            if (!stillAtRoot()) return retire(out);
            pending = false;
            offset = size = 0;
            if (!GetOverlappedResult(dir, &io, &size, FALSE)) {
                if (GetLastError() != ERROR_NOTIFY_ENUM_DIR) return retire(out);
                size = 0;
            }
            if (!size) {
                out.flags = rescan;
                return arm() ? 1 : -1;
            }
        }
        while (offset < size) {
            using Record = FILE_NOTIFY_EXTENDED_INFORMATION;
            constexpr unsigned header = offsetof(Record, FileName);
            if (size - offset < header) return -1;
            // Windows guarantees DWORD alignment. The C++ structure can
            // require eight bytes, so read its fixed fields with memcpy.
            Record record{};
            memcpy(&record, data + offset, header);
            auto bytes = record.NextEntryOffset ? record.NextEntryOffset : size - offset;
            if (bytes < header || bytes > size - offset || !record.FileNameLength ||
                record.FileNameLength > bytes - header || record.FileNameLength % sizeof(wchar_t) ||
                record.NextEntryOffset % sizeof(DWORD)) return -1;
            View entry(reinterpret_cast<const wchar_t *>(data + offset + header), record.FileNameLength / sizeof(wchar_t));
            offset += bytes;
            if (!file.empty() && !equal(entry, file)) continue;
            if (watchRoot && !file.empty() && (record.Action == FILE_ACTION_REMOVED ||
                record.Action == FILE_ACTION_RENAMED_OLD_NAME)) return retire(out);
            switch (record.Action) {
            case FILE_ACTION_ADDED: out.flags = 0x0100; break;
            case FILE_ACTION_REMOVED: out.flags = 0x0200; break;
            case FILE_ACTION_RENAMED_OLD_NAME:
            case FILE_ACTION_RENAMED_NEW_NAME: out.flags = 0x0800; break;
            case FILE_ACTION_MODIFIED: out.flags = 0x1000; break;
            default: out.flags = rescan; break;
            }
            out.flags |= (record.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ? 0x40000 :
                         (record.FileAttributes & FILE_ATTRIBUTE_DIRECTORY) ? 0x20000 : 0x10000;
            if (file.empty()) {
                int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, entry.data(), (int)entry.size(),
                                            out.relative, sizeof(out.relative) - 1, nullptr, nullptr);
                if (!n) out.flags = rescan;
                out.relative[n] = 0;
                std::replace(out.relative, out.relative + n, '\\', '/');
            }
            return offset < size || arm() ? 1 : -1;
        }
        return arm() ? 0 : -1;
    }
};

struct Stream {
    std::mutex lock;
    std::vector<std::unique_ptr<Watch>> watches;
    HANDLE cancel = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    bool reading = false;
    unsigned cursor = 0;
    ULONGLONG lastCheck = 0;
    ~Stream() { if (cancel) CloseHandle(cancel); }
    int read(Event &out, unsigned timeout) {
        reading = true;
        const unsigned n = (unsigned)watches.size();
        HANDLE handles[MaxPaths + 1] = {cancel};
        // Rotate the order so that a busy tree cannot starve other paths.
        bool live = false;
        auto now = GetTickCount64();
        for (unsigned i = 0; i < n; i++) {
            auto index = (cursor + i) % n;
            auto &watch = *watches[index];
            handles[i + 1] = watch.io.hEvent;
            if (watch.dir == INVALID_HANDLE_VALUE) continue;
            live = true;
            // Windows doesn't report a rename of the watched directory
            // itself. Query the already-open handle, never its parent.
            if (now - lastCheck >= 250 && !watch.stillAtRoot()) {
                out.index = index;
                return watch.retire(out);
            }
        }
        if (!live) return -1;
        if (now - lastCheck >= 250) lastCheck = now;
        DWORD result = WaitForMultipleObjects(n + 1, handles, FALSE, std::min(timeout, 250u));
        if (result == WAIT_TIMEOUT) return 0;
        if (!result || result > n) return -1;
        out.index = (cursor + result - 1) % n;
        cursor = (out.index + 1) % n;
        return watches[out.index]->next(out);
    }
};

std::mutex tableLock;
std::map<uint64_t, std::shared_ptr<Stream>> streams;
uint64_t counter = 0;
} // namespace

// 1 creates/appends a path, 2 reads one event, 3 cancels and closes.
int64_t scion_fsevents(int op, uint64_t token, const char *path, void *event, unsigned arg) {
    try {
        std::shared_ptr<Stream> stream;
        {
            std::lock_guard guard(tableLock);
            if (!token && op == 1) {
                if (streams.size() >= MaxStreams) return -1;
                stream = std::make_shared<Stream>();
                auto w = std::make_unique<Watch>();
                if (!stream->cancel || !w->open(path, arg)) return -1;
                stream->watches.push_back(std::move(w));
                streams.emplace(++counter, stream);
                return (int64_t)counter;
            }
            auto it = streams.find(token);
            if (it == streams.end()) return -1;
            stream = it->second;
            if (op == 3) streams.erase(it);
        }
        if (op == 3) SetEvent(stream->cancel);
        std::lock_guard guard(stream->lock);
        if (op == 3) { stream->watches.clear(); return 0; }
        if (stream->watches.empty()) return -1;
        if (op == 2 && event) return stream->read(*static_cast<Event *>(event), arg);
        if (op != 1 || stream->reading || stream->watches.size() >= MaxPaths) return -1;
        auto w = std::make_unique<Watch>();
        if (!w->open(path, arg)) return -1;
        stream->watches.push_back(std::move(w));
        return (int64_t)token;
    } catch (...) {
        return -1;
    }
}
