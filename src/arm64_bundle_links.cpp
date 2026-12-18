/* Resolve the extractor's UTF-8 link manifest without adding symlinks to a
 * macOS bundle. Loaded once before the guest or its worker threads start. */
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include "arm64_platform.h"
#include <algorithm>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace native_platform {
namespace {
using std::string;
using std::wstring;
using View = std::wstring_view;
struct Link { wstring name, target; };

// Immutable during guest execution. A missing or malformed manifest disables
// substitution for the whole bundle.
wstring bundle;
std::vector<Link> links;

wstring decode(const string &s) {
    if (s.empty() || s.size() > 1024 * 1024 || s.find('\0') != string::npos) return {};
    wstring value(s.size(), L'\0');
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), (int)s.size(),
                                value.data(), (int)value.size());
    value.resize(n);
    std::replace(value.begin(), value.end(), L'/', L'\\');
    return value;
}

string encode(const wstring &s) {
    string value(s.size() * 3, '\0');
    int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, s.data(), (int)s.size(),
                                value.data(), (int)value.size(), nullptr, nullptr);
    value.resize(n);
    return value;
}

bool same(View a, View b) {
    return a.size() == b.size() &&
           CompareStringOrdinal(a.data(), (int)a.size(), b.data(), (int)b.size(), TRUE) == CSTR_EQUAL;
}

bool prefix(View path, View name) {
    return path.size() >= name.size() &&
           (path.size() == name.size() || path[name.size()] == L'\\') &&
           same(path.substr(0, name.size()), name);
}

// Reject Win32 alternate data streams, reserved devices and names which the
// filesystem would trim or reinterpret before opening them.
bool component(View name) {
    if (name.empty() || name.size() > 255 || name.back() == L' ' || name.back() == L'.' ||
        name.find_first_of(L"<>:\"|?*") != View::npos) return false;
    for (auto c : name) if (c < 32) return false;
    View stem = name.substr(0, name.find(L'.'));
    while (!stem.empty() && stem.back() == L' ') stem.remove_suffix(1);
    for (View device : {L"CON", L"PRN", L"AUX", L"NUL", L"CONIN$", L"CONOUT$"})
        if (same(stem, device)) return false;
    if (stem.size() == 4 && (same(stem.substr(0,3), L"COM") || same(stem.substr(0,3), L"LPT")) &&
        View(L"0123456789\u00b9\u00b2\u00b3").find(stem[3]) != View::npos) return false;
    return true;
}

// dyld expands @loader_path into paths such as Contents\MacOS\..\Frameworks.
// Only the request may contain these segments, never a manifest entry.
wstring relative(View input, bool request) {
    if (input.empty() || input.size() > 32767 || input.front() == L'\\') return {};
    wstring out;
    while (!input.empty()) {
        size_t end = input.find(L'\\');
        View part = input.substr(0, end);
        if (request && part == L"..") {
            if (out.empty()) return {};
            auto cut = out.rfind(L'\\');
            out.resize(cut == wstring::npos ? 0 : cut);
        } else if (!(request && (part.empty() || part == L"."))) {
            if (!component(part)) return {};
            if (!out.empty()) out += L'\\';
            out += part;
        }
        if (end == View::npos) break;
        input.remove_prefix(end + 1);
        if (input.empty() && !request) return {};
    }
    return out;
}

// Do not follow a junction, symlink or other reparse point under the bundle.
// A missing suffix is fine for a path the caller is about to create.
bool ordinaryPath(wstring &path) {
    size_t end = bundle.size();
    for (;;) {
        wchar_t saved = path[end];
        if (saved) path[end] = 0;
        DWORD attrs = GetFileAttributesW(path.c_str());
        DWORD error = GetLastError();
        if (saved) path[end] = saved;
        if (attrs == INVALID_FILE_ATTRIBUTES)
            return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND;
        if (attrs & FILE_ATTRIBUTE_REPARSE_POINT) return false;
        if (!saved) return true;
        if (!(attrs & FILE_ATTRIBUTE_DIRECTORY)) return false;
        end = path.find(L'\\', end + 1);
        if (end == wstring::npos) end = path.size();
    }
}
} // namespace

void load_bundle_links(const string &mainpath) {
    links.clear();
    bundle.clear();
    wstring path = decode(mainpath);
    size_t leaf = path.rfind(L'\\');
    constexpr View subdir = L"\\Contents\\MacOS";
    if (leaf == wstring::npos || leaf + 1 >= path.size() || leaf < subdir.size() + 7 ||
        path[1] != L':' || path[2] != L'\\' ||
        !same(View(path).substr(leaf - subdir.size(), subdir.size()), subdir)) return;
    path.resize(leaf - subdir.size());
    if (!same(View(path).substr(path.size() - 4), L".app")) return;

    // A nested helper's @executable_path can point back through its enclosing
    // app's Frameworks directory. Extraction writes one manifest beside the
    // outer .app, not inside each nested helper. Prefer the nearest manifest
    // and only search enclosing .app/Contents trees if it is absent.
    HANDLE file;
    for (;;) {
        file = CreateFileW((path + L".scion-links").c_str(), GENERIC_READ, FILE_SHARE_READ,
                           nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
        if (file != INVALID_HANDLE_VALUE) break;
        DWORD error = GetLastError();
        if (error != ERROR_FILE_NOT_FOUND && error != ERROR_PATH_NOT_FOUND) return;
        constexpr View parent = L".app\\Contents\\";
        size_t cut = path.rfind(L'\\');
        while (cut != wstring::npos && cut >= 7 &&
               !same(View(path).substr(cut - 4, parent.size()), parent)) {
            cut = path.rfind(L'\\', cut - 1);
        }
        if (cut == wstring::npos || cut < 7) return;
        path.resize(cut);
    }
    BY_HANDLE_FILE_INFORMATION info{};
    string bytes;
    DWORD read = 0;
    if (GetFileType(file) == FILE_TYPE_DISK && GetFileInformationByHandle(file, &info) &&
        !(info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) &&
        !info.nFileSizeHigh && info.nFileSizeLow && info.nFileSizeLow <= 1024 * 1024) {
        bytes.resize(info.nFileSizeLow);
        if (!ReadFile(file, bytes.data(), info.nFileSizeLow, &read, nullptr) || read != bytes.size())
            bytes.clear();
    }
    CloseHandle(file);

    wstring text = decode(bytes);
    View lines(text);
    std::vector<Link> entries;
    while (!lines.empty()) {
        size_t end = lines.find(L'\n');
        View row = lines.substr(0, end);
        if (row.ends_with(L'\r')) row.remove_suffix(1);
        size_t tab = row.find(L'\t');
        if (tab == View::npos || entries.size() >= 4096) return;
        Link link{relative(row.substr(0, tab), false), relative(row.substr(tab + 1), false)};
        if (link.name.empty() || link.target.empty() || same(link.name, link.target)) return;
        entries.push_back(std::move(link));
        if (end == View::npos) break;
        lines.remove_prefix(end + 1);
    }
    // More specific aliases win over a containing directory alias.
    std::sort(entries.begin(), entries.end(), [](const Link &a, const Link &b) {
        if (a.name.size() != b.name.size()) return a.name.size() > b.name.size();
        return CompareStringOrdinal(a.name.c_str(), -1, b.name.c_str(), -1, TRUE) == CSTR_LESS_THAN;
    });
    for (size_t i = 1; i < entries.size(); ++i)
        if (same(entries[i-1].name, entries[i].name)) return;
    bundle = std::move(path);
    links = std::move(entries);
}

string resolve_bundle_link(const string &path) {
    if (links.empty()) return path;
    wstring input = decode(path);
    if (input.size() <= bundle.size() || !prefix(input, bundle)) return path;
    wstring name = relative(View(input).substr(bundle.size() + 1), true);
    for (const auto &link : links) {
        if (!prefix(name, link.name)) continue;
        // Targets in the sidecar are already fully resolved.
        wstring result = bundle + L"\\" + link.target + name.substr(link.name.size());
        if (result.size() >= 32767 || !ordinaryPath(result)) return path;
        return encode(result);
    }
    return path;
}
} // namespace native_platform
