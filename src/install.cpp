/* install.cpp â€” macOS apps as apps of the host system.
 *   scion install App.app       Start menu shortcut with the app's icon, "Open with" for its document types, and an entry in
 *                                Windows' installed apps (its uninstaller is `scion uninstall`). Under Wine, Wine turns the
 *                                shortcut and the types into a .desktop file and MIME entries, so Linux desktops get the same.
 *   scion uninstall App.app    (or its bundle identifier) undoes it.
 *   scion App.app [args]       runs the bundle's executable.
 * A small reader for Info.plist (XML and binary) lives here: the host needs it before any guest code runs. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <objbase.h>
#include <propkey.h>
#include <string>
#include <vector>
#include <map>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <algorithm>
#include <io.h>
#include <commctrl.h>
#include <dwmapi.h>
#include <shellapi.h>
#include <cctype>
#include <atomic>
#include <thread>
#include "scion.h"

std::wstring g_bundle_path;   /* its App.app */
std::string g_bundle_id;      /* the bundle being run, if any */
std::wstring g_app_icon;      /* its installed icon (.ico), for windows and the taskbar */

static std::wstring widen(const std::string &s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0); std::wstring w(n ? n - 1 : 0, 0);
    if (n) MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, w.data(), n);
    return w;
}
static std::string utf8(const std::wstring &w) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, nullptr, 0, nullptr, nullptr); std::string s(n ? n - 1 : 0, 0);
    if (n) WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, s.data(), n, nullptr, nullptr);
    return s;
}
static bool read_file(const std::wstring &p, std::string &out) {
    HANDLE h = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER sz; GetFileSizeEx(h, &sz);
    if (sz.QuadPart > (64 << 20)) { CloseHandle(h); return false; }
    out.resize((size_t)sz.QuadPart); DWORD got = 0;
    bool ok = ReadFile(h, out.data(), (DWORD)out.size(), &got, nullptr) && got == out.size();
    CloseHandle(h);
    return ok;
}
static bool write_file(const std::wstring &p, const std::string &data) {
    HANDLE h = CreateFileW(p.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    DWORD put = 0; bool ok = WriteFile(h, data.data(), (DWORD)data.size(), &put, nullptr) && put == data.size();
    CloseHandle(h);
    return ok;
}
static bool is_dir(const std::wstring &p) { DWORD a = GetFileAttributesW(p.c_str()); return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY); }

/* Strict whitelist for CFBundleIdentifier: [A-Za-z0-9._-]+, no "..", no path/registry separators or control chars */
static bool valid_bundle_id(const std::string &id) {
    if (id.empty() || id.size() > 256 || id.find("..") != std::string::npos) return false;
    for (unsigned char c : id) {
        if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-'))
            return false;
    }
    return true;
}
static bool safe_rel_path(const std::string &rel) {
    if (rel.empty() || rel[0] == '/' || rel[0] == '\\') return false;
    for (unsigned char c : rel) if (c < 0x20 || c == 0x7f || c == ':') return false;
    size_t p = 0;
    while (p < rel.size()) {
        size_t q = rel.find_first_of("/\\", p);
        if (q == std::string::npos) q = rel.size();
        if (q - p == 2 && rel[p] == '.' && rel[p + 1] == '.') return false;
        p = q + 1;
    }
    return true;
}
static bool prefix_inside_w(const std::wstring &base, const std::wstring &target) {
    if (target.size() <= base.size()) return false;
    if (_wcsnicmp(target.c_str(), base.c_str(), base.size()) != 0) return false;
    return target[base.size()] == L'\\' || target[base.size()] == L'/';
}
static std::wstring final_path_w(const std::wstring &p, bool dir) {
    HANDLE h = CreateFileW(p.c_str(), 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, dir ? FILE_FLAG_BACKUP_SEMANTICS : 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return L"";
    wchar_t buf[MAX_PATH * 4];
    DWORD n = GetFinalPathNameByHandleW(h, buf, MAX_PATH * 4, FILE_NAME_NORMALIZED);
    CloseHandle(h);
    if (!n || n >= MAX_PATH * 4) return L"";
    std::wstring r(buf, n);
    while (r.size() > 1 && (r.back() == L'\\' || r.back() == L'/')) r.pop_back();
    return r;
}
/* Resolve base_dir + "\" + rel and verify the target stays strictly inside base_dir */
static bool resolve_inside_dir(const std::wstring &base_dir, const std::string &rel, std::wstring &out) {
    if (!safe_rel_path(rel)) return false;
    wchar_t base_full[MAX_PATH * 2], cand_full[MAX_PATH * 2];
    if (!GetFullPathNameW(base_dir.c_str(), MAX_PATH * 2, base_full, nullptr)) return false;
    std::wstring bf = base_full;
    while (bf.size() > 1 && (bf.back() == L'\\' || bf.back() == L'/')) bf.pop_back();
    std::wstring wrel = widen(rel);
    for (wchar_t &c : wrel) if (c == L'/') c = L'\\';
    std::wstring joined = bf + L"\\" + wrel;
    if (!GetFullPathNameW(joined.c_str(), MAX_PATH * 2, cand_full, nullptr)) return false;
    std::wstring cf = cand_full;
    if (!prefix_inside_w(bf, cf)) return false;
    if (GetFileAttributesW(cf.c_str()) == INVALID_FILE_ATTRIBUTES) return false;
    std::wstring br = final_path_w(bf, true), tr = final_path_w(cf, false);
    if (!br.empty() && !tr.empty() && !prefix_inside_w(br, tr)) return false;
    out = cf;
    return true;
}

#include "bundle.h"
#include "makebundle.h"
#include "doctor.h"
#include "explain.h"
#include "unpack.h"
#include "i18n.h"
#include "ask3.h"
#include "diagnose.h"
#include "library.h"
#include "update.h"
#include "appupdate.h"
using i18n::tr; using i18n::trf;
#if __has_include("version.h")
#include "version.h"
#endif
#ifndef SCION_VERSION
#define SCION_VERSION "dev"
#endif
#include <winhttp.h>
static bool read_plist(const std::wstring &path, PVal &out) { std::string f; return read_file(path, f) && parse_plist(f, out); }

/* ======================================================================= the bundle */
struct App {
    std::wstring path;   /* ...\X.app */
    PVal info;
    std::string id, name, exe, version;
};
static bool load_app(const std::wstring &arg, App &a) {
    wchar_t full[MAX_PATH * 2];
    if (!GetFullPathNameW(arg.c_str(), MAX_PATH * 2, full, nullptr)) return false;
    a.path = full;
    while (!a.path.empty() && (a.path.back() == L'\\' || a.path.back() == L'/')) a.path.pop_back();
    if (!is_dir(a.path) || !read_plist(a.path + L"\\Contents\\Info.plist", a.info) || a.info.t != PVal::DICT) return false;
    std::wstring leaf = a.path.substr(a.path.find_last_of(L"\\/") + 1);
    if (leaf.size() > 4 && !_wcsicmp(leaf.c_str() + leaf.size() - 4, L".app")) leaf.resize(leaf.size() - 4);
    a.id = a.info.str("CFBundleIdentifier"); if (a.id.empty()) a.id = utf8(leaf);
    a.name = a.info.str("CFBundleDisplayName"); if (a.name.empty()) a.name = a.info.str("CFBundleName"); if (a.name.empty()) a.name = utf8(leaf);
    a.exe = a.info.str("CFBundleExecutable"); if (a.exe.empty()) a.exe = utf8(leaf);
    a.version = a.info.str("CFBundleShortVersionString");
    return true;
}
static std::wstring data_dir(const wchar_t *sub) { /* %LOCALAPPDATA%\scion\<sub> */
    std::wstring d;
    /* Match the guest root's LOCALAPPDATA selection so a portable or diagnostic
     * profile cannot put extracted apps and icons in the real user profile. */
    if (const wchar_t *local = _wgetenv(L"LOCALAPPDATA"); local && *local) d = local;
    else {
        wchar_t *la = nullptr;
        if (SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &la) == S_OK) d = la;
        CoTaskMemFree(la);
    }
    d += L"\\scion"; CreateDirectoryW(d.c_str(), nullptr);
    d += L"\\"; d += sub; CreateDirectoryW(d.c_str(), nullptr);
    return d;
}
static std::wstring safe_name(std::string s) {
    for (char &c : s) if ((unsigned char)c < 0x20 || c == 0x7f || strchr("<>:\"/\\|?*", c)) c = '_';
    return widen(s);
}

static std::string apps_dir() { return utf8(data_dir(L"apps")); }
/* scion Foo.dmg / Foo.zip / Foo.pkg: unpacked once into %LOCALAPPDATA%\scion\apps\<name>-<fingerprint> (unpack.h), and the first App.app
 * inside is what runs; all of them in *all. 0 when path is not an archive, 1 with app set, -1 with err set. */
int mw_unpack_archive(const std::string &path, std::string &app, std::string &err, std::vector<std::string> *all) {
    std::vector<std::string> apps;
    int u = unpack::open_archive(path, apps_dir(), apps, err);
    if (u > 0) { app = apps[0]; if (all) *all = apps; }
    return u;
}

/* scion App.app: the executable to run, and what the run needs from the bundle */
static std::wstring moved(const std::wstring &path);
std::string mw_bundle_executable(const std::string &arg) {
    App a;
    if (!load_app(widen(arg), a) && !load_app(moved(widen(arg)), a)) return "";
    std::wstring exe;
    if (!resolve_inside_dir(a.path + L"\\Contents\\MacOS", a.exe, exe)) return "";
    if (valid_bundle_id(a.id)) {
        g_bundle_id = a.id; g_bundle_path = a.path;
        std::wstring ico = data_dir(L"icons") + L"\\" + safe_name(a.id) + L".ico";
        if (GetFileAttributesW(ico.c_str()) != INVALID_FILE_ATTRIBUTES) g_app_icon = ico;
        /* one taskbar button and the pinned shortcut's icon for this app, not for scion */
        SetCurrentProcessExplicitAppUserModelID(widen("scion." + a.id).c_str());
    } else {
        g_bundle_id.clear();
    }
    return utf8(exe);
}

/* ======================================================================= icon: .icns -> .ico (the PNG images it carries) */
static std::string icns_to_ico(const std::string &icns) {
    std::vector<IcnsPng> imgs;
    for (auto &i : icns_pngs(icns)) if (i.w <= 256) imgs.push_back(i);
    if (imgs.empty()) return "";
    std::string ico(6, 0); ico[2] = 1; ico[4] = (char)imgs.size();
    size_t off = 6 + 16 * imgs.size();
    for (auto &i : imgs) {
        uint8_t e[16] = {(uint8_t)(i.w >= 256 ? 0 : i.w), (uint8_t)(i.w >= 256 ? 0 : i.w), 0, 0, 1, 0, 32, 0};
        uint32_t sz = (uint32_t)i.png.size(), o = (uint32_t)off;
        memcpy(e + 8, &sz, 4); memcpy(e + 12, &o, 4);
        ico.append((const char *)e, 16); off += sz;
    }
    for (auto &i : imgs) ico += i.png;
    return ico;
}
static std::wstring install_icon(const App &a) {
    std::string name = a.info.str("CFBundleIconFile");
    if (name.empty()) name = a.info.str("CFBundleIconName");
    if (name.empty()) return L"";
    if (name.size() < 5 || _stricmp(name.c_str() + name.size() - 5, ".icns")) name += ".icns";
    std::wstring icon_path;
    std::string icns;
    if (!resolve_inside_dir(a.path + L"\\Contents\\Resources", name, icon_path) || !read_file(icon_path, icns)) return L"";
    std::string ico = icns_to_ico(icns); if (ico.empty()) return L"";
    std::wstring out = data_dir(L"icons") + L"\\" + safe_name(a.id) + L".ico";
    return write_file(out, ico) ? out : L"";
}

/* ======================================================================= registry (current user only) */
static void reg_set(HKEY root, const std::wstring &key, const wchar_t *name, const std::wstring &val) {
    HKEY h; if (RegCreateKeyExW(root, key.c_str(), 0, nullptr, 0, KEY_WRITE, nullptr, &h, nullptr)) return;
    RegSetValueExW(h, name, 0, REG_SZ, (const BYTE *)val.c_str(), (DWORD)((val.size() + 1) * sizeof(wchar_t)));
    RegCloseKey(h);
}
static void reg_dword(HKEY root, const std::wstring &key, const wchar_t *name, DWORD v) {
    HKEY h; if (RegCreateKeyExW(root, key.c_str(), 0, nullptr, 0, KEY_WRITE, nullptr, &h, nullptr)) return;
    RegSetValueExW(h, name, 0, REG_DWORD, (const BYTE *)&v, sizeof v); RegCloseKey(h);
}
static std::wstring reg_get(HKEY root, const std::wstring &key, const wchar_t *name) {
    wchar_t buf[4096]; DWORD sz = sizeof buf;
    if (RegGetValueW(root, key.c_str(), name, RRF_RT_REG_SZ, nullptr, buf, &sz)) return L"";
    return buf;
}
static std::wstring exe_path() { wchar_t b[MAX_PATH * 2]; GetModuleFileNameW(nullptr, b, MAX_PATH * 2); return b; }
static std::wstring launcher() { /* scionw.exe (no console window) next to scion.exe */
    std::wstring e = exe_path(), w = e.substr(0, e.find_last_of(L'\\')) + L"\\scionw.exe";
    return GetFileAttributesW(w.c_str()) != INVALID_FILE_ATTRIBUTES ? w : e;
}
static std::vector<std::string> document_extensions(const App &a) {
    std::vector<std::string> out;
    const PVal *types = a.info.get("CFBundleDocumentTypes");
    if (!types || types->t != PVal::ARR) return out;
    for (auto &t : types->a) {
        const PVal *exts = t.get("CFBundleTypeExtensions");
        if (!exts || exts->t != PVal::ARR) continue;
        for (auto &e : exts->a) {
            if (e.t != PVal::STR || e.s.empty() || e.s == "*") continue;
            bool ok = true;
            for (unsigned char c : e.s) if (!isalnum(c) && c != '-' && c != '_' && c != '+') { ok = false; break; }
            if (!ok) continue;
            bool have = false; for (auto &o : out) have |= !_stricmp(o.c_str(), e.s.c_str());
            if (!have) out.push_back(e.s);
        }
    }
    return out;
}
static std::wstring shortcut_path(const std::string &name) {
    wchar_t *pr = nullptr; std::wstring d;
    if (SHGetKnownFolderPath(FOLDERID_Programs, 0, nullptr, &pr) == S_OK) d = pr;
    CoTaskMemFree(pr);
    return d + L"\\" + safe_name(name) + L".lnk";
}
static bool make_shortcut(const std::wstring &lnk, const App &a, const std::wstring &icon) {
    IShellLinkW *sl = nullptr;
    if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, IID_IShellLinkW, (void **)&sl))) return false;
    sl->SetPath(launcher().c_str());
    sl->SetArguments((L"\"" + a.path + L"\"").c_str());
    sl->SetWorkingDirectory(a.path.substr(0, a.path.find_last_of(L'\\')).c_str());
    sl->SetDescription(widen(a.name).c_str());
    if (!icon.empty()) sl->SetIconLocation(icon.c_str(), 0);
    IPropertyStore *ps = nullptr; /* AppUserModelID: the running app's taskbar button belongs to this shortcut */
    if (SUCCEEDED(sl->QueryInterface(IID_IPropertyStore, (void **)&ps))) {
        std::wstring aumid = widen("scion." + a.id);
        PROPVARIANT pv{}; pv.vt = VT_LPWSTR; pv.pwszVal = aumid.data();
        ps->SetValue(PKEY_AppUserModel_ID, pv); ps->Commit(); ps->Release();
    }
    IPersistFile *pf = nullptr; bool ok = false;
    if (SUCCEEDED(sl->QueryInterface(IID_IPersistFile, (void **)&pf))) { ok = SUCCEEDED(pf->Save(lnk.c_str(), TRUE)); pf->Release(); }
    sl->Release();
    return ok;
}

/* opening at login: Windows' own list, which Settings and the Task Manager show */
static const wchar_t *RUN_KEY = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
static int install(const std::wstring &arg) {
    {   /* a .dmg, .zip or .pkg: the app inside, unpacked into Scion's data folder */
        std::string app, err; int u = mw_unpack_archive(utf8(arg), app, err);
        if (u < 0) { fprintf(stderr, "scion: %s\n", err.c_str()); return 1; }
        if (u > 0) return install(widen(app));
    }
    App a;
    if (!load_app(arg, a)) { fprintf(stderr, "scion: %s is not a macOS app (Contents/Info.plist is missing)\n", utf8(arg).c_str()); return 1; }
    if (!valid_bundle_id(a.id)) { fprintf(stderr, "scion: invalid CFBundleIdentifier: %s\n", a.id.c_str()); return 1; }
    std::wstring exe;
    if (!resolve_inside_dir(a.path + L"\\Contents\\MacOS", a.exe, exe)) {
        fprintf(stderr, "scion: invalid or missing executable Contents/MacOS/%s\n", a.exe.c_str()); return 1;
    }
    std::wstring icon = install_icon(a), lnk = shortcut_path(a.name), progid = widen("scion." + a.id);
    std::wstring run = L"\"" + launcher() + L"\" \"" + a.path + L"\"";
    if (!make_shortcut(lnk, a, icon)) { fprintf(stderr, "scion: could not create the shortcut\n"); return 1; }
    /* document types: offered in "Open with", the user's defaults are left alone */
    std::vector<std::string> exts = document_extensions(a);
    std::wstring cls = L"Software\\Classes\\" + progid, list;
    if (!exts.empty()) {
        reg_set(HKEY_CURRENT_USER, cls, nullptr, widen(a.name));
        reg_set(HKEY_CURRENT_USER, cls + L"\\shell\\open\\command", nullptr, run + L" \"%1\"");
        if (!icon.empty()) reg_set(HKEY_CURRENT_USER, cls + L"\\DefaultIcon", nullptr, icon);
        for (auto &e : exts) {
            reg_set(HKEY_CURRENT_USER, L"Software\\Classes\\." + widen(e) + L"\\OpenWithProgids", progid.c_str(), L"");
            list += widen(e) + L";";
        }
    }
    /* the links it opens (myapp://...). One that another program has is left to it */
    std::wstring schemes;
    for (auto &u : url_schemes(a.info)) {
        std::wstring k = L"Software\\Classes\\" + widen(u), was = reg_get(HKEY_CURRENT_USER, k, L"scion"); HKEY h;
        if (was != progid && !RegOpenKeyExW(HKEY_CLASSES_ROOT, widen(u).c_str(), 0, KEY_READ, &h)) { RegCloseKey(h); continue; }
        reg_set(HKEY_CURRENT_USER, k, nullptr, L"URL:" + widen(u)); reg_set(HKEY_CURRENT_USER, k, L"URL Protocol", L""); reg_set(HKEY_CURRENT_USER, k, L"scion", progid);
        reg_set(HKEY_CURRENT_USER, k + L"\\shell\\open\\command", nullptr, run + L" \"%1\""); schemes += widen(u) + L";";
    }
    /* Windows' installed apps */
    std::wstring un = L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\" + progid;
    reg_set(HKEY_CURRENT_USER, un, L"DisplayName", widen(a.name));
    reg_set(HKEY_CURRENT_USER, un, L"DisplayVersion", widen(a.version));
    reg_set(HKEY_CURRENT_USER, un, L"Publisher", L"scion");
    reg_set(HKEY_CURRENT_USER, un, L"InstallLocation", a.path);
    reg_set(HKEY_CURRENT_USER, un, L"UninstallString", L"\"" + exe_path() + L"\" uninstall " + widen(a.id));
    if (!icon.empty()) reg_set(HKEY_CURRENT_USER, un, L"DisplayIcon", icon);
    reg_dword(HKEY_CURRENT_USER, un, L"NoModify", 1); reg_dword(HKEY_CURRENT_USER, un, L"NoRepair", 1);
    /* what uninstall needs */
    std::wstring rec = L"Software\\scion\\Apps\\" + widen(a.id);
    /* the version before stays, to go back to it (installing it does); the one before that goes */
    std::wstring was = reg_get(HKEY_CURRENT_USER, rec, L"Path"), previous = reg_get(HKEY_CURRENT_USER, rec, L"Previous");
    std::string old = unpack::own_folder(utf8(previous), apps_dir());
    if (App b; !was.empty() && _wcsicmp(was.c_str(), a.path.c_str()) && load_app(was, b)) previous = was;
    if (!_wcsicmp(previous.c_str(), a.path.c_str())) previous = L"";
    if (old != unpack::own_folder(utf8(a.path), apps_dir()) && old != unpack::own_folder(utf8(previous), apps_dir())) unpack::drop_folder(old);
    reg_set(HKEY_CURRENT_USER, rec, L"Previous", previous);
    if (!reg_get(HKEY_CURRENT_USER, RUN_KEY, progid.c_str()).empty()) reg_set(HKEY_CURRENT_USER, RUN_KEY, progid.c_str(), run);
    reg_set(HKEY_CURRENT_USER, rec, L"Path", a.path); reg_set(HKEY_CURRENT_USER, rec, L"Shortcut", lnk);
    reg_set(HKEY_CURRENT_USER, rec, L"Icon", icon); reg_set(HKEY_CURRENT_USER, rec, L"Extensions", list); reg_set(HKEY_CURRENT_USER, rec, L"Schemes", schemes);
    reg_set(HKEY_CURRENT_USER, rec, L"Name", safe_name(a.name));
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
    printf("%s installed (%s)\n  shortcut: %s\n  icon: %s\n", a.name.c_str(), a.id.c_str(), utf8(lnk).c_str(), icon.empty() ? "(no .icns with PNG images)" : utf8(icon).c_str());
    if (!exts.empty()) { printf("  opens: "); for (auto &e : exts) printf(".%s ", e.c_str()); printf("\n"); }
    return 0;
}
int mw_login_item(int op) {
    if (g_bundle_id.empty() || g_bundle_path.empty()) return -1;
    std::wstring v = L"scion." + widen(g_bundle_id); wchar_t full[4096]; std::wstring path = GetFullPathNameW(g_bundle_path.c_str(), 4096, full, nullptr) ? full : g_bundle_path;
    if (op == 1) reg_set(HKEY_CURRENT_USER, RUN_KEY, v.c_str(), L"\"" + launcher() + L"\" \"" + path + L"\"");
    else if (op == 2) RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN_KEY, v.c_str());
    return !reg_get(HKEY_CURRENT_USER, RUN_KEY, v.c_str()).empty();
}
static int uninstall(const std::wstring &arg) {
    std::wstring id = arg;
    App a; if (load_app(arg, a)) id = widen(a.id);
    std::string id_u8 = utf8(id);
    if (!valid_bundle_id(id_u8)) { fprintf(stderr, "scion: invalid CFBundleIdentifier: %s\n", id_u8.c_str()); return 1; }
    std::wstring rec = L"Software\\scion\\Apps\\" + id, progid = L"scion." + id;
    std::wstring lnk = reg_get(HKEY_CURRENT_USER, rec, L"Shortcut");
    if (lnk.empty()) { fprintf(stderr, "scion: %s is not installed\n", id_u8.c_str()); return 1; }
    std::string own = unpack::own_folder(utf8(reg_get(HKEY_CURRENT_USER, rec, L"Path")), apps_dir());
    DeleteFileW(lnk.c_str()); unpack::drop_folder(own); unpack::drop_folder(unpack::own_folder(utf8(reg_get(HKEY_CURRENT_USER, rec, L"Previous")), apps_dir()));
    /* under Wine the shortcut became a .desktop file (winemenubuilder), which Wine leaves behind: remove it too */
    if (GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "wine_get_version")) {
        std::wstring base; /* Wine hides HOME but gives it as WINEHOMEDIR (\??\Z:\home\user) */
        if (const wchar_t *x = _wgetenv(L"XDG_DATA_HOME")) { base = std::wstring(L"Z:") + x; for (auto &c : base) if (c == L'/') c = L'\\'; }
        else if (const wchar_t *h = _wgetenv(L"WINEHOMEDIR")) { base = h; if (base.rfind(L"\\??\\", 0) == 0) base = base.substr(4); base += L"\\.local\\share"; }
        if (!base.empty()) DeleteFileW((base + L"\\applications\\wine\\Programs\\" + reg_get(HKEY_CURRENT_USER, rec, L"Name") + L".desktop").c_str());
    }
    std::wstring icon = reg_get(HKEY_CURRENT_USER, rec, L"Icon"); if (!icon.empty()) DeleteFileW(icon.c_str());
    std::wstring list = reg_get(HKEY_CURRENT_USER, rec, L"Extensions");
    for (size_t p = 0, q; (q = list.find(L';', p)) != std::wstring::npos; p = q + 1) {
        HKEY h;
        if (!RegOpenKeyExW(HKEY_CURRENT_USER, (L"Software\\Classes\\." + list.substr(p, q - p) + L"\\OpenWithProgids").c_str(), 0, KEY_SET_VALUE, &h)) {
            RegDeleteValueW(h, progid.c_str()); RegCloseKey(h);
        }
    }
    list = reg_get(HKEY_CURRENT_USER, rec, L"Schemes");
    for (size_t p = 0, q; (q = list.find(L';', p)) != std::wstring::npos; p = q + 1) {
        std::wstring k = L"Software\\Classes\\" + list.substr(p, q - p);
        if (q > p && reg_get(HKEY_CURRENT_USER, k, L"scion") == progid) RegDeleteTreeW(HKEY_CURRENT_USER, k.c_str());
    }
    RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN_KEY, progid.c_str());
    RegDeleteTreeW(HKEY_CURRENT_USER, (L"Software\\Classes\\" + progid).c_str());
    RegDeleteTreeW(HKEY_CURRENT_USER, (L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\" + progid).c_str());
    RegDeleteTreeW(HKEY_CURRENT_USER, rec.c_str());
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
    printf("%s uninstalled (%s)\n", id_u8.c_str(), own.empty() ? "the app itself stays in its folder" : "with Scion's copy of it");
    return 0;
}

/* ======================================================================= scion library: the installed apps, in a window */
#define WIDEN2(s) L##s
#define WIDEN(s) WIDEN2(s)
struct LibEntry { std::wstring id, name, version, path, icon, previous, previous_version; };
static std::vector<LibEntry> lib_apps() {
    std::vector<LibEntry> out; HKEY h;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\scion\\Apps", 0, KEY_READ, &h)) return out;
    wchar_t id[512];
    for (DWORD i = 0, n = 512; !RegEnumKeyExW(h, i, id, &n, nullptr, nullptr, nullptr, nullptr); i++, n = 512) {
        std::wstring rec = L"Software\\scion\\Apps\\" + std::wstring(id), un = L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\scion." + std::wstring(id);
        LibEntry e; e.id = id; e.path = reg_get(HKEY_CURRENT_USER, rec, L"Path"); e.icon = reg_get(HKEY_CURRENT_USER, rec, L"Icon");
        e.name = reg_get(HKEY_CURRENT_USER, un, L"DisplayName"); if (e.name.empty()) e.name = e.id;
        e.version = reg_get(HKEY_CURRENT_USER, un, L"DisplayVersion");
        if (App b; load_app(reg_get(HKEY_CURRENT_USER, rec, L"Previous"), b)) { e.previous = b.path; e.previous_version = widen(b.version); }
        out.push_back(e);
    }
    RegCloseKey(h);
    std::sort(out.begin(), out.end(), [](const LibEntry &a, const LibEntry &b) { return _wcsicmp(a.name.c_str(), b.name.c_str()) < 0; });
    return out;
}
/* a shortcut pinned to the taskbar keeps the path of a version that an update has replaced: where that app is now */
static std::wstring moved(const std::wstring &path) {
    if (unpack::own_folder(utf8(path), apps_dir()).empty()) return L"";
    for (auto &e : lib_apps()) if (!_wcsicmp(e.path.substr(e.path.find_last_of(L'\\') + 1).c_str(), path.substr(path.find_last_of(L"\\/") + 1).c_str())) return e.path;
    return L"";
}
static int lib_list() {   /* scion library --list: "Name (bundle id)" per line, for scripts and tests */
    for (auto &e : lib_apps()) printf("%s (%s)\n", utf8(e.name).c_str(), utf8(e.id).c_str());
    return 0;
}
static void to_clipboard(const std::wstring &w) {
    if (!OpenClipboard(nullptr)) return;
    EmptyClipboard();
    HGLOBAL g = GlobalAlloc(GMEM_MOVEABLE, (w.size() + 1) * sizeof(wchar_t));
    if (g) { memcpy(GlobalLock(g), w.c_str(), (w.size() + 1) * sizeof(wchar_t)); GlobalUnlock(g); SetClipboardData(CF_UNICODETEXT, g); }
    CloseClipboard();
}
/* ======================================================================= scion report: what a bug report needs, in one file */
static std::wstring make_report() {   /* returns the path of the report, saved in the temp folder and also copied to the clipboard */
    wchar_t tmp[MAX_PATH]; GetTempPathW(MAX_PATH, tmp);
    std::wstring path = std::wstring(tmp) + L"scion-report.txt";
    std::string dir = utf8(exe_path()); dir.resize(dir.find_last_of("\\/"));
    fflush(stdout);
    int saved = _dup(1);
    if (!_wfreopen(path.c_str(), L"wb", stdout)) return L"";   /* doctor::run prints: into the report */
    printf("Scion %s\n\n", SCION_VERSION);
    doctor::run(dir);
    printf("\n== Installed apps\n");
    lib_list();
    printf("\n== Latest logs (%%LOCALAPPDATA%%\\scion\\logs, the last 4 KB of each)\n");
    std::wstring logs = data_dir(L"logs"); WIN32_FIND_DATAW fd;
    std::vector<std::pair<FILETIME, std::wstring>> files;
    if (HANDLE h = FindFirstFileW((logs + L"\\*.log").c_str(), &fd); h != INVALID_HANDLE_VALUE) {
        do files.push_back({fd.ftLastWriteTime, fd.cFileName}); while (FindNextFileW(h, &fd));
        FindClose(h);
    }
    std::sort(files.begin(), files.end(), [](auto &a, auto &b) { return CompareFileTime(&a.first, &b.first) > 0; });
    for (size_t i = 0; i < files.size() && i < 3; i++) {
        std::string t; read_file(logs + L"\\" + files[i].second, t);
        if (t.size() > 4096) t = t.substr(t.size() - 4096);
        printf("\n-- %s\n%s\n", utf8(files[i].second).c_str(), t.c_str());
    }
    fflush(stdout); _dup2(saved, 1); _close(saved);   /* stdout is the console (or pipe) again */
    std::string all; read_file(path, all);
    to_clipboard(widen(all));
    return path;
}

/* updates (update.h): an installed Scion runs the new setup.exe, once it is known to be GitHub's; a copy from the .zip, Scoop or
 * winget is updated the way it came */
static bool http_get(const std::string &url, const update::Sink &sink) {
    std::wstring u = widen(url); URL_COMPONENTS p{}; p.dwStructSize = sizeof p; wchar_t host[256], path[2048];
    p.lpszHostName = host; p.dwHostNameLength = 256; p.lpszUrlPath = path; p.dwUrlPathLength = 2048;
    if (!WinHttpCrackUrl(u.c_str(), 0, 0, &p)) return false;
    bool ok = false; DWORD code = 0, n = sizeof code;
    HINTERNET s = WinHttpOpen(L"Scion", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    HINTERNET c = s ? WinHttpConnect(s, host, p.nPort, 0) : nullptr;   /* (redirects from https to http are not followed: WinHTTP's default) */
    HINTERNET r = c ? WinHttpOpenRequest(c, L"GET", path, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, p.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0) : nullptr;
    if (r && WinHttpSendRequest(r, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) && WinHttpReceiveResponse(r, nullptr)
        && WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, nullptr, &code, &n, nullptr) && code == 200) {
        std::vector<char> buf(65536);
        while ((ok = WinHttpReadData(r, buf.data(), (DWORD)buf.size(), &n)) && n) if (!sink(buf.data(), n)) { ok = false; break; }
    }
    if (r) WinHttpCloseHandle(r);
    if (c) WinHttpCloseHandle(c);
    if (s) WinHttpCloseHandle(s);
    return ok;
}
static bool installed_by_setup() { std::wstring e = exe_path(); return GetFileAttributesW((e.substr(0, e.find_last_of(L'\\')) + L"\\unins000.exe").c_str()) != INVALID_FILE_ATTRIBUTES; }
/* downloads and starts the setup: "" or why not */
static std::string install_update(const update::Release &r, const std::function<void(int)> &percent) {
    std::wstring file = data_dir(L"update") + L"\\scion-" + widen(r.version) + L"-setup.exe";
    FILE *f = _wfopen(file.c_str(), L"wb"); if (!f) return "The update could not be saved: is the disk full?";
    std::string why = update::download(http_get, r, f, percent);
    if (fclose(f) && why.empty()) why = "The update could not be saved: is the disk full?";
    if (!why.empty()) { DeleteFileW(file.c_str()); return why; }
    /* its own small window, no questions, the same choices as last time; Scion's window opens again at the end (scion.iss) */
    return (INT_PTR)ShellExecuteW(nullptr, L"open", file.c_str(), L"/SILENT /NORESTART /reopen=1", nullptr, SW_SHOWNORMAL) > 32 ? "" : "Windows did not start the installer.";
}
static int update_command() {   /* scion update */
    update::Release r = update::latest(http_get, "-windows-x64-setup.exe");
    if (r.version.empty()) { fprintf(stderr, "scion: could not reach GitHub to look for a new version\n"); return 1; }
    if (!update::newer(r.version, SCION_VERSION)) { printf("Scion %s is up to date (the newest release is %s).\n", SCION_VERSION, r.version.c_str()); return 0; }
    if (r.url.empty() || !installed_by_setup()) { printf("Scion %s is out (you have %s). Update it the way you installed it, or see https://github.com/inigo99/scion/releases/latest\n", r.version.c_str(), SCION_VERSION); return 0; }
    printf("Downloading Scion %s...\n", r.version.c_str()); fflush(stdout);
    std::string why = install_update(r, nullptr); if (!why.empty()) { fprintf(stderr, "scion: %s\n", why.c_str()); return 1; }
    printf("Its installer is running.\n"); return 0;
}
/* ---- the apps' own updates (appupdate.h) */
static bool app_source(const std::string &path, appupdate::App &s, std::string *minimum) {
    App a; if (!load_app(widen(path), a)) return false;
    s = {a.id, a.name, a.version, a.info.str("CFBundleVersion"), a.info.str("SUFeedURL"), a.info.str("SUPublicEDKey")};
    if (minimum) *minimum = a.info.str("LSMinimumSystemVersion");
    return true;
}
/* downloads, checks and unpacks it into Scion's folder: "" with app (its path, for install), or why not */
static std::string app_fetch(const appupdate::App &a, const appupdate::Found &d, const std::function<void(int)> &percent, std::string &app) {
    std::wstring file = data_dir(L"update") + L"\\" + widen(appupdate::leaf(d.url)); std::string first, why = "The update could not be saved: is the disk full?";
    if (FILE *f = _wfopen(file.c_str(), L"wb")) { why = appupdate::download(http_get, a, d, f, percent); if (fclose(f) && why.empty()) why = "The update could not be saved: is the disk full?"; }
    if (why.empty()) why = appupdate::unpacked(a, d, [&](std::vector<std::string> &all, std::string &err) { return mw_unpack_archive(utf8(file), first, err, &all) > 0; }, app_source, app);
    DeleteFileW(file.c_str());
    if (std::string own = unpack::own_folder(first, apps_dir()); !why.empty() && !own.empty()) {   /* not wanted: gone, unless an app is in the same folder */
        bool used = false; for (auto &e : lib_apps()) used |= own == unpack::own_folder(utf8(e.path), apps_dir()) || own == unpack::own_folder(utf8(e.previous), apps_dir());
        if (!used) unpack::drop_folder(own);
    }
    return why;
}
static std::string app_install(const std::string &path) { return install(widen(path)) ? mw_why_not(path) : ""; }
static int apps_command(int argc, wchar_t **argv) {   /* scion update apps ... */
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    std::vector<std::string> args; for (int i = 0; i < argc; i++) args.push_back(utf8(argv[i]));
    std::vector<char *> p; for (auto &a : args) p.push_back(a.data());
    struct E { std::string id, name, path, previous, previous_version; }; std::vector<E> apps;
    for (auto &e : lib_apps()) apps.push_back({utf8(e.id), utf8(e.name), utf8(e.path), utf8(e.previous), utf8(e.previous_version)});
    return appupdate::command(argc, p.data(), apps, app_source, [](const std::vector<appupdate::App> &a) { return appupdate::look(http_get, a); },
                              [](const appupdate::App &a, const appupdate::Found &d, std::string &app) { return app_fetch(a, d, nullptr, app); }, app_install);
}
/* text, into the bitmap the window is drawn on */
static HDC g_dc; static HBITMAP g_bits;
static HFONT lib_font(int px, bool bold) {
    static std::map<int, HFONT> fonts; HFONT &f = fonts[px * 2 + bold];
    if (!f) f = CreateFontW(-px, 0, 0, 0, bold ? FW_SEMIBOLD : FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Segoe UI");
    return f;
}
int view::text_width(const std::string &s, int px, bool bold) {
    if (!g_dc) g_dc = CreateCompatibleDC(nullptr);
    std::wstring w = widen(s); SIZE z{}; SelectObject(g_dc, lib_font(px, bold)); GetTextExtentPoint32W(g_dc, w.c_str(), (int)w.size(), &z); return z.cx;
}
void view::text(Pic &, int x, int y, const std::string &s, int px, uint32_t c, bool bold) {
    std::wstring w = widen(s); SelectObject(g_dc, lib_font(px, bold)); SetBkMode(g_dc, TRANSPARENT); SetTextAlign(g_dc, TA_BASELINE | TA_LEFT);
    SetTextColor(g_dc, RGB(c >> 16 & 255, c >> 8 & 255, c & 255)); TextOutW(g_dc, x, y + px * 3 / 8, w.c_str(), (int)w.size()); GdiFlush();   /* (its pixels are written by hand too) */
}
static bool load_ico(const std::wstring &file, view::Icon &ic) {
    HICON h = file.empty() ? nullptr : (HICON)LoadImageW(nullptr, file.c_str(), IMAGE_ICON, 256, 256, LR_LOADFROMFILE); ICONINFO ii{}; if (!h) return false;
    BITMAP b{}; bool ok = GetIconInfo(h, &ii) && ii.hbmColor && GetObjectW(ii.hbmColor, sizeof b, &b) && b.bmWidth > 0 && b.bmHeight > 0;
    if (ok) {
        ic.w = b.bmWidth; ic.h = b.bmHeight; ic.px.resize((size_t)ic.w * ic.h); BITMAPINFO bi{}; bi.bmiHeader = {sizeof(BITMAPINFOHEADER), ic.w, -ic.h, 1, 32, BI_RGB, 0, 0, 0, 0, 0};
        HDC dc = GetDC(nullptr); ok = GetDIBits(dc, ii.hbmColor, 0, (UINT)ic.h, ic.px.data(), &bi, DIB_RGB_COLORS) == ic.h; ReleaseDC(nullptr, dc);
    }
    DeleteObject(ii.hbmColor); DeleteObject(ii.hbmMask); DestroyIcon(h); if (!ok) ic = {}; return ok;
}

namespace lib {
using view::G;
static HWND win; static view::Pic pic; static std::map<int, HWND> kids;   /* a button for each thing that can be clicked, by its act: the keyboard and screen readers know them; what they look like is a piece of the picture */
static std::vector<LibEntry> apps;   /* as G.apps */
static bool keys;   /* the last input was a key: the focused button is marked */
static std::function<void()> upd_ok;   /* what the button of the updates page does */
static int selected() { return G.sel >= 0 && G.sel < (int)apps.size() ? G.sel : -1; }

/* the window as it is now: the picture, and a button over each thing in it */
static void show() {
    RECT r; GetClientRect(win, &r); if (r.right <= 0 || r.bottom <= 0) return;
    if (r.right != pic.w || r.bottom != pic.h) {
        BITMAPINFO bi{}; bi.bmiHeader = {sizeof(BITMAPINFOHEADER), r.right, -r.bottom, 1, 32, BI_RGB, 0, 0, 0, 0, 0}; void *p = nullptr;
        HBITMAP b = CreateDIBSection(nullptr, &bi, DIB_RGB_COLORS, &p, nullptr, 0); if (!b) return;
        if (!g_dc) g_dc = CreateCompatibleDC(nullptr);
        SelectObject(g_dc, b); if (g_bits) DeleteObject(g_bits);
        g_bits = b; pic.resize(r.right, r.bottom, (uint32_t *)p);
    }
    auto hs = view::hits(pic.w, pic.h); std::map<int, HWND> gone; gone.swap(kids); HWND before = HWND_TOP, focus = GetFocus();
    for (auto &h : hs) {
        std::wstring say = widen((h.say.empty() ? h.label : h.say) + (h.on ? " " + view::T("(selected)") : "")); HWND &k = kids[h.act];
        if (auto it = gone.find(h.act); it != gone.end()) {
            k = it->second; gone.erase(it); wchar_t t[512]; GetWindowTextW(k, t, 512); if (say != t) SetWindowTextW(k, say.c_str());
        } else k = CreateWindowExW(0, L"BUTTON", say.c_str(), WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_OWNERDRAW, h.x, h.y, h.w, h.h, win, (HMENU)(INT_PTR)h.act, GetModuleHandleW(nullptr), nullptr);
        SetWindowPos(k, before, h.x, h.y, h.w, h.h, SWP_NOACTIVATE); before = k;
    }
    for (auto &[act, k] : gone) { if (k == focus) SetFocus(kids.count(view::APP + G.sel) ? kids[view::APP + G.sel] : win); DestroyWindow(k); }
    view::draw(pic); RedrawWindow(win, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW);
}
static void hover(int act) { if (act == G.hover) return; G.hover = act; show(); if (act) SetTimer(win, 1, 100, nullptr); else KillTimer(win, 1); }
static void fill(const std::wstring &select = L"") {
    std::vector<view::App> was = std::move(G.apps); std::string keep = !select.empty() ? utf8(select) : selected() >= 0 ? utf8(apps[(size_t)G.sel].id) : "";
    apps = lib_apps(); G.apps.clear(); G.sel = 0;
    for (auto &e : apps) {
        view::App v; v.id = utf8(e.id); v.name = utf8(e.name); v.version = utf8(e.version); v.fixes = diagnose::has_fixes(v.id); v.universal = mw_is_universal(mw_bundle_executable(utf8(e.path)));
        for (auto &w : was) if (w.id == v.id) v.arch = w.arch;
        load_ico(e.icon, v.icon); v.color = view::tint(v.icon); if (v.id == keep) G.sel = (int)G.apps.size();
        G.apps.push_back(std::move(v));
    }
    if (!select.empty()) G.updates = false;
    if (win) { RECT r; GetClientRect(win, &r); view::app_in_sight(r.bottom); show(); }
}
static void run(const std::wstring &path, const wchar_t *arch = nullptr) {
    std::wstring cmd = L"\"" + launcher() + L"\" \"" + path + L"\"";
    STARTUPINFOW si{sizeof si}; PROCESS_INFORMATION pi;
    if (arch) SetEnvironmentVariableW(L"SCION_ARCH", arch);
    AllowSetForegroundWindow(ASFW_ANY);   /* an app that runs already comes to the front (mw_open_running, two programs from here) */
    BOOL ok = CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi);
    if (arch) SetEnvironmentVariableW(L"SCION_ARCH", nullptr);
    if (ok) { CloseHandle(pi.hThread); CloseHandle(pi.hProcess); }
    else MessageBoxW(nullptr, tr(L"Scion could not start the app.").c_str(), L"Scion", MB_ICONERROR);
}
static std::wstring browse(HWND w, const wchar_t *title, bool files) {
    wchar_t name[MAX_PATH] = L"", path[MAX_PATH * 2] = L"";
    BROWSEINFOW bi{}; bi.hwndOwner = w; bi.pszDisplayName = name; bi.lpszTitle = title;
    bi.ulFlags = BIF_NEWDIALOGSTYLE | (files ? BIF_BROWSEINCLUDEFILES : 0);
    PIDLIST_ABSOLUTE pidl = SHBrowseForFolderW(&bi);
    if (!pidl) return L"";
    bool ok = SHGetPathFromIDListW(pidl, path); CoTaskMemFree(pidl);
    return ok ? path : L"";
}
static void on_run() { int i = selected(); if (i >= 0) run(apps[i].path, G.apps[i].arch ? G.apps[i].arch == 1 ? L"x86_64" : L"arm64" : nullptr); }
/* adds an App.app, or those inside a .dmg, .zip or .pkg (a: the last one); false when it could add none (it says why) */
static bool add_path(HWND w, std::wstring p, App &a) {
    SetCursor(LoadCursorW(nullptr, MAKEINTRESOURCEW(32514)));   /* the hourglass: a large image takes a few seconds */
    std::string app, err; std::vector<std::string> all{utf8(p)}; std::wstring why; bool added = false;
    if (mw_unpack_archive(utf8(p), app, err, &all) < 0) { why = i18n::err(widen(err)); all.clear(); }
    for (auto &q : unpack::split(all, apps_dir())) {
        App b; std::string copy; p = widen(q);
        if (load_app(p, b) && valid_bundle_id(b.id) && unpack::own_folder(utf8(b.path), apps_dir()).empty() && unpack::keep_copy(utf8(b.path), apps_dir(), b.id, copy)) p = widen(copy);
        if (!load_app(p, b) || install(p)) why += (why.empty() ? L"" : L"\n") + i18n::err(widen(mw_why_not(utf8(p)))); else { a = b; added = true; }
    }
    SetCursor(LoadCursorW(nullptr, MAKEINTRESOURCEW(32512)));
    if (!why.empty()) MessageBoxW(w, (tr(L"Scion could not add it:\n\n") + why).c_str(), L"Scion", MB_ICONERROR);
    if (added) fill(widen(a.id));
    return added;
}
static std::wstring about(const std::string &id) { const known::App *k = known::find(id); return k && *k->note ? L"\n\n" + tr(widen(k->note)) : L""; }
/* something dropped on the window, or (open) opened with Scion from the Explorer: an app is added, and opened (a drop asks); any other
 * program just runs */
static void on_drop(HWND w, const std::wstring &p, bool open = false) {
    App a; std::string s = utf8(p);
    if (!unpack::is_archive(s) && !load_app(p, a)) { run(p); return; }
    if (add_path(w, p, a) && ((open && about(a.id).empty()) || MessageBoxW(w, (trf(L"%s is in your apps now.\n\nOpen it?", {widen(a.name)}) + about(a.id)).c_str(), L"Scion", MB_YESNO | MB_ICONQUESTION) == IDYES)) run(a.path);
}
static void on_add(HWND w) {
    std::wstring p = browse(w, tr(L"Choose an App.app folder, or a .dmg, .zip or .pkg that has one, to add to your apps").c_str(), true);
    App a; if (!p.empty()) add_path(w, p, a);
}
static void on_remove(HWND w) {
    int i = selected(); if (i < 0 || i >= (int)apps.size()) return;
    bool own = !unpack::own_folder(utf8(apps[i].path), apps_dir()).empty();
    if (MessageBoxW(w, trf(own ? L"Remove %s?\n\nScion's copy of the app is deleted. Its documents and settings stay."
                               : L"Remove %s from the Start menu and Windows' installed apps?\n\nThe app itself stays in its folder.", {apps[i].name}).c_str(),
                    L"Scion", MB_YESNO | MB_ICONQUESTION) != IDYES) return;
    uninstall(apps[i].id);
    fill();
}
/* `work` in a thread, while the window keeps drawing and takes no clicks */
static void in_background(HWND w, const std::function<void()> &work, const std::function<void()> &tick = nullptr) {
    std::atomic<bool> done{false}; std::thread t([&] { work(); done = true; });
    EnableWindow(w, FALSE); SetCursor(LoadCursorW(nullptr, MAKEINTRESOURCEW(32514)));   /* the hourglass */
    while (!done) { MsgWaitForMultipleObjects(0, nullptr, FALSE, 50, QS_ALLINPUT); if (tick) tick(); for (MSG m; PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE);) { TranslateMessage(&m); DispatchMessageW(&m); } }
    t.join(); EnableWindow(w, TRUE); SetForegroundWindow(w);
}
static void page(const std::wstring &title, const std::wstring &text = L"", const std::wstring &ok = L"", const std::wstring &close = L"") {
    G.updates = true; G.upd.title = utf8(title); G.upd.text = utf8(text); G.upd.ok = utf8(ok); G.upd.close = utf8(close); G.upd.percent = -1; G.upd.rows.clear(); upd_ok = nullptr;
}
struct NewApp { appupdate::App app; appupdate::Found found; std::string path, why; };
static struct { std::vector<NewApp> all; std::vector<int> which; update::Release r; } upd;   /* which: of each row, -1 is Scion */
static void update_go(HWND w) {   /* the apps ticked first, then Scion */
    std::atomic<int> percent{0}, at{-1}; std::string why; int shown = -1; bool scion = false, any = false; std::vector<NewApp *> todo; std::wstring told; const std::wstring v = widen(upd.r.version);
    for (size_t k = 0; k < upd.which.size(); k++) if (const view::Row &r = G.upd.rows[k]; r.on && r.can) { if (upd.which[k] < 0) scion = true; else todo.push_back(&upd.all[(size_t)upd.which[k]]); }
    if (!scion && todo.empty()) return;
    auto tick = [&] {
        int a = at, p = percent; if (a < 0 || shown == a * 1000 + p) return;
        shown = a * 1000 + p; G.upd.percent = p; G.upd.title = a < (int)todo.size() ? view::Tf("Downloading %s %s...", {todo[(size_t)a]->app.name, todo[(size_t)a]->found.version}) : view::Tf("Downloading Scion %s...", {upd.r.version}); show();
    };
    page(tr(L"Downloading...")); G.upd.percent = 0; show();
    if (!todo.empty()) {
        in_background(w, [&] { for (size_t i = 0; i < todo.size(); i++) { percent = 0; at = (int)i; NewApp &n = *todo[i]; n.why = app_fetch(n.app, n.found, [&](int p) { percent = p; }, n.path); } }, tick);
        for (NewApp *n : todo) {
            if (n->why.empty()) n->why = app_install(n->path);
            any |= n->why.empty(); told += (told.empty() ? L"" : L"\n") + (n->why.empty() ? trf(L"%s is now %s.", {widen(n->app.name), widen(n->found.version)}) : widen(n->app.name) + L": " + i18n::err(tr(widen(n->why))));
        }
        if (any) told += L"\n\n" + tr(L"Apps that are open go on with the version before until you close them. If one does not work as it did, a right click on it goes back.");
        fill();
    }
    if (scion) {
        at = (int)todo.size(); percent = 0; in_background(w, [&] { why = install_update(upd.r, [&](int p) { percent = p; }); }, tick);
        if (why.empty()) { DestroyWindow(w); return; }
        told += (told.empty() ? L"" : L"\n\n") + tr(widen(why));
    }
    page(tr(any ? L"Updated" : L"Nothing was updated"), told, L"", tr(L"Close")); show();
}
static void on_update(HWND w) {   /* Scion and the apps, on the user's click. With new versions listed, it shows them */
    G.updates = true; if (!G.upd.rows.empty()) { show(); return; }
    std::vector<appupdate::App> ask; upd.all.clear(); upd.which.clear(); upd.r = {};
    for (auto &e : apps) if (NewApp n; app_source(utf8(e.path), n.app, nullptr)) { upd.all.push_back(n); ask.push_back(n.app); }
    std::vector<appupdate::Found> found; page(tr(L"Checking for updates...")); show();
    in_background(w, [&] { std::thread t([&] { found = appupdate::look(http_get, ask); }); upd.r = update::latest(http_get, "-windows-x64-setup.exe"); t.join(); });
    const update::Release &r = upd.r; const std::wstring v = widen(r.version); const bool out = update::newer(r.version, SCION_VERSION), self = out && !r.url.empty() && installed_by_setup();
    std::vector<view::Row> rows; std::wstring said, unknown, lost; int current = 0;
    auto versions = [](const std::string &from, const std::string &to, const char *how) { return view::Tf("From %s to %s", {from, to}) + ", " + view::T(how); };
    if (self) { rows.push_back({"Scion", versions(SCION_VERSION, r.version, "checked with GitHub"), true, true, ""}); upd.which.push_back(-1); }
    for (size_t i = 0; i < upd.all.size(); i++) {
        NewApp &n = upd.all[i]; n.found = found[i]; auto to = [&](std::wstring &l) { l += (l.empty() ? L"" : L", ") + widen(n.app.name); };
        if (n.found.state == appupdate::CURRENT) current++; else if (n.found.state == appupdate::NO_SOURCE) to(unknown); else if (n.found.state == appupdate::UNREACHABLE) to(lost);
        else { rows.push_back({n.app.name, versions(n.app.version, n.found.version, appupdate::checked(n.found.how)), n.found.how == appupdate::SIGNED || n.found.how == appupdate::GITHUB, n.found.how != appupdate::REFUSED, n.app.id}); upd.which.push_back((int)i); }
    }
    if (v.empty() && rows.empty() && !current) { page(tr(L"No answer"), tr(L"Could not reach GitHub to look for a new version. Check your connection and try again."), L"", tr(L"Close")); show(); return; }
    if (v.empty()) lost = L"Scion" + (lost.empty() ? L"" : L", " + lost);
    else if (!out) said = trf(L"Scion %s is up to date (the newest release is %s).", {WIDEN(SCION_VERSION), v});
    else if (!self) said = trf(L"Scion %s is out (you have %s).\n\nUpdate it the way you installed it (your package manager, or the download page).", {v, WIDEN(SCION_VERSION)});
    auto line = [&](const std::wstring &t) { said += (said.empty() ? L"" : L"\n") + t; };
    if (current) line(trf(L"Your apps that are up to date: %s.", {std::to_wstring(current)}));
    if (!lost.empty()) line(trf(L"No answer about: %s.", {lost}));
    if (!unknown.empty()) line(trf(L"These do not say where their updates are: %s.", {unknown}));
    if (rows.empty()) {
        page(tr(out ? L"New versions" : L"Everything is up to date"), said, out ? tr(L"Open the page") : L"", tr(L"Close"));
        if (out) upd_ok = [w] { ShellExecuteW(w, L"open", L"https://github.com/inigo99/scion/releases/latest", nullptr, nullptr, SW_SHOWNORMAL); };
        show(); return;
    }
    std::wstring text = tr(L"Your documents and settings stay, and the version of an app that you have is kept, to go back to it.");
    if (self) text += L"\n" + tr(L"Updating Scion closes the Mac apps that are open: save your work first.");
    if (size_t p = said.find(L"\n\n"); p != std::wstring::npos) said.replace(p, 2, L" ");   /* room for the rows */
    page(tr(L"New versions"), text + (said.empty() ? L"" : L"\n" + said), tr(L"Update"), tr(L"Not now")); G.upd.rows = std::move(rows); upd_ok = [w] { update_go(w); }; show();
}
/* runs the selected app for a while to see what it is missing, and offers to go on without it */
static void on_diagnose(HWND w, const LibEntry &e) {
    if (MessageBoxW(w, trf(L"Running %s for 20 seconds to see what it is missing...\n\nThe app opens by itself and is closed afterwards.", {e.name}).c_str(), L"Scion", MB_OKCANCEL | MB_ICONINFORMATION) != IDOK) return;
    std::string self = utf8(exe_path()), path = utf8(e.path), id = utf8(e.id); diagnose::Result r;
    in_background(w, [&] { r = diagnose::run(self, {path}, 20, nullptr); });
    std::string text = diagnose::report(r, path), url = text.substr(text.rfind("https://")); while (!url.empty() && isspace((unsigned char)url.back())) url.pop_back();
    std::wstring file = data_dir(L"logs") + L"\\diagnose-" + safe_name(utf8(e.name)) + L".md";
    if (FILE *f = _wfopen(file.c_str(), L"wb")) { fwrite(text.data(), 1, text.size(), f); fclose(f); }
    to_clipboard(widen(text));
    if (!r.sels.empty() && (!profile::readable(diagnose::fixes_path(id)) || diagnose::has_fixes(id))) {
        int b = ask3(w, trf(L"%s asks for %s things Scion does not have.\n\nScion can start it telling it that they are not there, instead of stopping: it may work in part. Nothing in the app changes, and the fixes can be removed from this menu.\n\nThe report is copied to the clipboard and saved as\n%s",
                               {e.name, std::to_wstring(r.sels.size()), file}), L"Try with fixes", L"Open the page", L"Close", MB_ICONINFORMATION);
        if (b == IDYES && !diagnose::write_fixes(id, r).empty()) { run(e.path); fill(e.id); }
        if (b != IDNO) return;
    } else if (MessageBoxW(w, trf(L"The report is copied to the clipboard and saved as\n%s\n\nIt lists what the app asks for and Scion lacks, and a shims.conf to try (docs/shims.md). "
                                  L"It includes folder paths: read it before you post it.\n\nOpen the page to tell how it went, to paste it there?", {file}).c_str(), L"Scion", MB_YESNO | MB_ICONINFORMATION) != IDYES) return;
    ShellExecuteW(w, L"open", widen(url).c_str(), nullptr, nullptr, SW_SHOWNORMAL);
}
static void on_report(HWND w) {
    if (int i = selected(); i >= 0 && i < (int)apps.size()) {   /* that app, or the system */
        int b = ask3(w, trf(L"What do you want to report?\n\nIf %s does not work, Scion can run it for a few seconds and list what it is missing.", {apps[i].name}), L"This app does not work", L"Something else", L"Cancel", MB_ICONQUESTION);
        if (b == IDYES) on_diagnose(w, apps[i]);
        if (b != IDNO) return;
    }
    std::wstring p = make_report();
    if (p.empty()) { MessageBoxW(w, tr(L"Could not write the report.").c_str(), L"Scion", MB_ICONERROR); return; }
    if (MessageBoxW(w, trf(L"A report with Scion's version, the checks of \"scion doctor\", your apps and the latest logs is copied to the clipboard and saved as\n%s"
                            L"\n\nIt includes folder paths (and so your Windows user name): read it before you post it.\n\nOpen the page to report a problem, to paste it there?", {p}).c_str(),
                    L"Scion", MB_YESNO | MB_ICONINFORMATION) == IDYES)
        ShellExecuteW(w, L"open", L"https://github.com/inigo99/scion/issues/new/choose", nullptr, nullptr, SW_SHOWNORMAL);
}
static void show_log(HWND w, const LibEntry &e) {
    std::wstring l = data_dir(L"logs") + L"\\" + e.path.substr(e.path.find_last_of(L"\\/") + 1) + L".log";
    if (GetFileAttributesW(l.c_str()) == INVALID_FILE_ATTRIBUTES) MessageBoxW(w, tr(L"It has not been opened from Scion yet: there is no log.").c_str(), L"Scion", MB_ICONINFORMATION);
    else ShellExecuteW(w, nullptr, L"notepad.exe", (L"\"" + l + L"\"").c_str(), nullptr, SW_SHOWNORMAL);
}
static void remove_fixes(const LibEntry &e) { remove(diagnose::fixes_path(utf8(e.id)).c_str()); fill(e.id); }   /* (written with fopen: the same narrow path) */
/* the app's own menu: its button, a right click on it, or the menu key */
static void app_menu(HWND w, int x, int y) {
    int i = selected(); if (i < 0 || i >= (int)apps.size()) return;
    LibEntry e = apps[i]; std::string id = utf8(e.id); HMENU m = CreatePopupMenu();
    enum { RUN = 1, INTEL, ARM, UNFIX, FIX, LOG, FOLDER, RESET, BACK, REMOVE };
    const wchar_t *home = _wgetenv(L"USERPROFILE"); std::wstring prefs = (home ? home : L"") + (L"\\Library\\Preferences\\" + e.id + L".plist");
    auto add = [&](UINT_PTR n, const wchar_t *t) { AppendMenuW(m, MF_STRING, n, tr(t).c_str()); };
    add(RUN, L"Open"); SetMenuDefaultItem(m, RUN, FALSE);
    if (mw_is_universal(mw_bundle_executable(utf8(e.path)))) { add(INTEL, L"Open the Intel version"); add(ARM, L"Open the Apple Silicon version"); }
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    if (diagnose::has_fixes(id)) add(UNFIX, L"Remove the fixes");
    add(FIX, L"Try with fixes..."); add(LOG, L"Show its log"); add(FOLDER, L"Open its folder");
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    if (GetFileAttributesW(prefs.c_str()) != INVALID_FILE_ATTRIBUTES) add(RESET, L"Reset its settings...");
    if (!e.previous.empty()) AppendMenuW(m, MF_STRING, BACK, trf(L"Go back to %s", {e.previous_version}).c_str());
    add(REMOVE, L"Remove...");
    if (x == -1 && y == -1 && kids.count(view::MORE)) { RECT r; GetWindowRect(kids[view::MORE], &r); x = r.left; y = r.bottom + 6; }
    int c = TrackPopupMenu(m, TPM_RETURNCMD | TPM_RIGHTBUTTON, x, y, 0, w, nullptr); DestroyMenu(m);
    switch (c) {
    case RUN: run(e.path); break;
    case INTEL: run(e.path, L"x86_64"); break;
    case ARM: run(e.path, L"arm64"); break;
    case UNFIX: remove_fixes(e); break;
    case FIX: on_diagnose(w, e); break;
    case LOG: show_log(w, e); break;
    case FOLDER: ShellExecuteW(w, nullptr, L"explorer.exe", (L"/select,\"" + e.path + L"\"").c_str(), nullptr, SW_SHOWNORMAL); break;
    case RESET:
        if (MessageBoxW(w, trf(L"Reset the settings of %s?\n\nIt starts as if it were new. Close it first. Its documents stay.", {e.name}).c_str(), L"Scion", MB_YESNO | MB_ICONQUESTION | MB_DEFBUTTON2) == IDYES) DeleteFileW(prefs.c_str());
        break;
    case BACK:
        if (MessageBoxW(w, trf(L"Go back to %s %s?\n\nYour documents and settings stay. The version you have now is kept too.", {e.name, e.previous_version}).c_str(), L"Scion", MB_YESNO | MB_ICONQUESTION) != IDYES) break;
        if (std::string why = app_install(utf8(e.previous)); !why.empty()) MessageBoxW(w, i18n::err(widen(why)).c_str(), L"Scion", MB_ICONERROR);
        fill(e.id); break;
    case REMOVE: on_remove(w); break;
    }
}
static void act(HWND w, int a) {   /* a click on something of the window */
    int i = selected();
    if (a >= view::APP) { view::pick_app(a - view::APP); show(); return; }
    if (a >= view::ROW) { view::tick(a - view::ROW); show(); return; }
    if (a >= view::ARCH && a <= view::ARCH_LAST) { if (i >= 0) G.apps[i].arch = a - view::ARCH; show(); return; }
    switch (a) {
    case view::OPEN: on_run(); break;
    case view::MORE: app_menu(w, -1, -1); break;
    case view::FIX: if (i >= 0) { if (G.apps[i].fixes) remove_fixes(apps[i]); else on_diagnose(w, apps[i]); } break;
    case view::LOG: if (i >= 0) show_log(w, apps[i]); break;
    case view::REPORT: on_report(w); break;
    case view::ADD: on_add(w); break;
    case view::RUN_FILE: { std::wstring p = browse(w, tr(L"Choose a macOS program or App.app to run once").c_str(), true); if (!p.empty()) run(p); break; }
    case view::UPDATES: on_update(w); break;
    case view::UPD_OK: if (auto f = upd_ok) f(); break;
    case view::UPD_CLOSE: G.updates = false; show(); break;
    case view::COMPAT: ShellExecuteW(w, L"open", L"https://github.com/inigo99/scion/blob/main/docs/compatibility.md", nullptr, nullptr, SW_SHOWNORMAL); break;
    }
}
/* the keys that are not Tab and Space, which the buttons know: true when it took it */
static bool key(HWND w, const MSG &m) {
    if (m.message == WM_KEYDOWN) keys = true; else if (m.message == WM_LBUTTONDOWN || m.message == WM_RBUTTONDOWN) keys = false;
    if (m.message != WM_KEYDOWN || (m.hwnd != w && GetParent(m.hwnd) != w)) return false;
    int k = (int)m.wParam, on = GetDlgCtrlID(m.hwnd);
    if (k == VK_UP || k == VK_DOWN || k == VK_HOME || k == VK_END) {
        view::pick_app(k == VK_HOME ? 0 : k == VK_END ? (int)G.apps.size() - 1 : G.sel + (k == VK_UP ? -1 : 1)); view::app_in_sight(pic.h); show();
        if (kids.count(view::APP + G.sel)) SetFocus(kids[view::APP + G.sel]);
    } else if (k == VK_RETURN) act(w, m.hwnd == w ? (G.updates ? view::UPD_OK : view::OPEN) : on >= view::APP ? view::OPEN : on);
    else if (k == VK_ESCAPE) { G.updates = false; show(); }
    else if (k == VK_DELETE && !G.updates) on_remove(w);
    else if (k == VK_F5) fill();
    else return false;
    return true;
}
static void dress(HWND w) {   /* light or dark, as Windows is */
    view::C = mw_system_dark() ? view::DARK : view::LIGHT; BOOL d = view::is_dark(); DwmSetWindowAttribute(w, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &d, sizeof d);
    for (auto &a : G.apps) a.color = view::tint(a.icon);
}
enum { ADD_MAGIC = 0x5343414C };
static LRESULT CALLBACK proc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
    switch (m) {
    case WM_COMMAND:
        if (LOWORD(wp) < view::OPEN) return 0;   /* IDOK and IDCANCEL of IsDialogMessage */
        if (HIWORD(wp) == BN_CLICKED || HIWORD(wp) == BN_DOUBLECLICKED) PostMessageW(w, WM_APP + 1, LOWORD(wp) >= view::APP && HIWORD(wp) == BN_DOUBLECLICKED ? view::OPEN : LOWORD(wp), 0);   /* (after the button is done: it may go) */
        return 0;
    case WM_APP + 1: act(w, (int)wp); return 0;
    case WM_DRAWITEM: {   /* a button is its piece of the picture; the focused one, when keys are used, with a line around */
        auto *d = (const DRAWITEMSTRUCT *)lp; RECT r = d->rcItem; POINT p{0, 0}; MapWindowPoints(d->hwndItem, w, &p, 1);
        BitBlt(d->hDC, 0, 0, r.right, r.bottom, g_dc, p.x, p.y, SRCCOPY);
        int f = (d->itemState & ODS_FOCUS) && keys ? (int)d->CtlID : 0; HWND now = GetFocus();
        if (f ? G.focus != f : G.focus == (int)d->CtlID && (!keys || d->hwndItem != now)) { G.focus = f; PostMessageW(w, WM_APP, 0, 0); }
        return TRUE; }
    case WM_APP: show(); return 0;
    case WM_ERASEBKGND: return 1;
    case WM_PAINT: { PAINTSTRUCT ps; HDC dc = BeginPaint(w, &ps); if (pic.w) BitBlt(dc, 0, 0, pic.w, pic.h, g_dc, 0, 0, SRCCOPY); EndPaint(w, &ps); return 0; }
    case WM_SETCURSOR: hover((HWND)wp != w && GetParent((HWND)wp) == w ? GetDlgCtrlID((HWND)wp) : 0); break;
    case WM_TIMER: { POINT p; GetCursorPos(&p); HWND at = WindowFromPoint(p); if (GetParent(at) != w) hover(0); return 0; }
    case WM_MOUSEWHEEL: { POINT p{(short)LOWORD(lp), (short)HIWORD(lp)}; ScreenToClient(w, &p); (p.x < view::geo(pic.w, pic.h).side ? G.top : G.upd.top) -= (short)HIWORD(wp) / WHEEL_DELTA; show(); return 0; }
    case WM_CONTEXTMENU: {
        int a = GetDlgCtrlID((HWND)wp); if ((HWND)wp == w || G.updates) return 0;
        if (a >= view::APP) act(w, a);
        app_menu(w, (short)LOWORD(lp), (short)HIWORD(lp)); return 0; }
    case WM_GETMINMAXINFO: ((MINMAXINFO *)lp)->ptMinTrackSize = {view::px_(816), view::px_(540)}; return 0;
    case WM_SIZE: show(); return 0;
    case WM_SETTINGCHANGE: if ((mw_system_dark() ? 1 : 0) != (view::is_dark() ? 1 : 0)) { dress(w); show(); } break;
    case WM_DPICHANGED: { view::S = LOWORD(wp) / 96.0; auto *r = (const RECT *)lp; SetWindowPos(w, nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE); show(); return 0; }
    case WM_COPYDATA: {   /* mw_library, of a second Scion: this window comes to the front, with what that one was to open */
        auto *c = (const COPYDATASTRUCT *)lp; if (c->dwData != ADD_MAGIC || !IsWindowEnabled(w)) return FALSE;
        std::wstring p((const wchar_t *)c->lpData, c->cbData / sizeof(wchar_t)); ReplyMessage(TRUE);
        if (IsIconic(w)) ShowWindow(w, SW_RESTORE);
        SetForegroundWindow(w); if (!p.empty()) on_drop(w, p, true);
        return TRUE; }
    case WM_DROPFILES: {
        std::vector<std::wstring> files;
        for (UINT i = 0, n = DragQueryFileW((HDROP)wp, 0xFFFFFFFF, nullptr, 0); i < n; i++) {
            std::wstring f(DragQueryFileW((HDROP)wp, i, nullptr, 0) + 1, 0);
            DragQueryFileW((HDROP)wp, i, f.data(), (UINT)f.size()); f.pop_back(); files.push_back(f);
        }
        DragFinish((HDROP)wp); SetForegroundWindow(w);
        for (auto &f : files) on_drop(w, f);
        return 0; }
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(w, m, wp, lp);
}
}  // namespace lib

/* the window (library.h draws it); an app dropped on it (or `add`) is added */
int mw_library(const std::wstring &add) {
    DWORD pid[2];
    if (GetConsoleProcessList(pid, 2) <= 1) FreeConsole();   /* double-clicked: no console window behind it */
    std::wstring full(add.empty() ? 0 : 32768, 0); if (!add.empty()) full.resize(GetFullPathNameW(add.c_str(), 32768, full.data(), nullptr));
    if (HWND o = FindWindowW(L"ScionLibrary", nullptr)) {   /* one window of apps */
        DWORD id = 0; GetWindowThreadProcessId(o, &id); AllowSetForegroundWindow(id); DWORD_PTR r = 0;
        COPYDATASTRUCT c{lib::ADD_MAGIC, (DWORD)(full.size() * sizeof(wchar_t)), full.data()};
        if (SendMessageTimeoutW(o, WM_COPYDATA, 0, (LPARAM)&c, SMTO_ABORTIFHUNG, 3000, &r) && r) return 0;
    }
    SetCurrentProcessExplicitAppUserModelID(L"inigo99.Scion");   /* the Start menu entry's (scion.iss): the taskbar shows its icon and name */
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (auto f = (BOOL(WINAPI *)(HANDLE))GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetProcessDpiAwarenessContext")) f((HANDLE)-4 /* PER_MONITOR_AWARE_V2 */);
    WNDCLASSW wc{}; wc.lpfnWndProc = lib::proc; wc.hInstance = GetModuleHandleW(nullptr); wc.lpszClassName = L"ScionLibrary";
    wc.hCursor = LoadCursorW(nullptr, MAKEINTRESOURCEW(32512)); wc.hbrBackground = nullptr;
    wc.hIcon = (HICON)LoadImageW(wc.hInstance, MAKEINTRESOURCEW(1), IMAGE_ICON, 0, 0, LR_DEFAULTSIZE | LR_SHARED);
    RegisterClassW(&wc);
    const char *shot = getenv("SCION_LIBRARY_SHOT"), *e = getenv("SCION_SCALE");
    { HDC dc = GetDC(nullptr); view::S = e && atof(e) >= 1 && atof(e) <= 4 ? atof(e) : GetDeviceCaps(dc, LOGPIXELSX) / 96.0; ReleaseDC(nullptr, dc); }
    int cw = 1000, ch = 640; if (const char *z = shot ? getenv("SCION_LIBRARY_SIZE") : nullptr) sscanf(z, "%dx%d", &cw, &ch);
    RECT r{0, 0, view::px_(cw), view::px_(ch)}, area{0, 0, 4096, 4096}; const DWORD st = shot ? WS_POPUP : WS_OVERLAPPEDWINDOW; AdjustWindowRect(&r, st, FALSE);
    if (!shot) SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
    HWND w = CreateWindowExW(WS_EX_ACCEPTFILES, L"ScionLibrary", (std::wstring(L"Scion " WIDEN(SCION_VERSION)) + tr(L" - your macOS apps")).c_str(), st | WS_CLIPCHILDREN, shot ? 0 : CW_USEDEFAULT, shot ? 0 : CW_USEDEFAULT,
                             std::min(r.right - r.left, area.right - area.left), std::min(r.bottom - r.top, area.bottom - area.top), nullptr, nullptr, wc.hInstance, nullptr);
    if (!w) { fprintf(stderr, "scion: cannot open a window (%lu)\n", GetLastError()); return 1; }
    lib::win = w; lib::dress(w); lib::fill();
    if (shot) { if (!full.empty()) lib::on_drop(w, full); lib::show(); int rc = view::shot(lib::pic, shot); fflush(stdout); return rc; }   /* draws once, saves it (tests, screenshots) */
    ShowWindow(w, SW_SHOW);
    { /* the first words a new user hears: what is missing, and (once) what only Metal apps need */
        std::string dir = utf8(exe_path()); dir.resize(dir.find_last_of("\\/"));
        std::string p = doctor::first_run_problem(dir);
        if (!p.empty()) MessageBoxW(w, tr(widen(p)).c_str(), L"Scion", MB_ICONWARNING);
        else if (reg_get(HKEY_CURRENT_USER, L"Software\\scion\\Notices", L"vulkan").empty()) {
            std::string n = doctor::first_run_vulkan_note();
            if (!n.empty()) MessageBoxW(w, tr(widen(n)).c_str(), L"Scion", MB_ICONINFORMATION);
            reg_set(HKEY_CURRENT_USER, L"Software\\scion\\Notices", L"vulkan", L"1");
        }
    }
    if (!full.empty()) lib::on_drop(w, full, true);
    MSG msg;
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) { if (!lib::key(w, msg) && !IsDialogMessageW(w, &msg)) { TranslateMessage(&msg); DispatchMessageW(&msg); } }
    return 0;
}

/* scion install|uninstall ...: handled here, before any guest is loaded */
bool mw_subcommand(int argc, wchar_t **argv, int *rc) {
    if (!wcscmp(argv[1], L"doctor")) {   /* what Scion needs on this machine */
        wchar_t w[MAX_PATH]; GetModuleFileNameW(nullptr, w, MAX_PATH);
        std::string s = utf8(w);
        *rc = doctor::run(s.substr(0, s.find_last_of("\\/")));
        return true;
    }
    if (!wcscmp(argv[1], L"caffeinate")) {   /* /usr/bin/caffeinate, as an app starts it (proc.cpp): [-disu] [-t seconds] [-w pid] */
        DWORD ms = INFINITE; HANDLE of = nullptr; EXECUTION_STATE st = ES_CONTINUOUS | ES_SYSTEM_REQUIRED;
        for (int i = 2; i < argc; i++) {
            if (wcschr(argv[i], L'd')) st |= ES_DISPLAY_REQUIRED;
            wchar_t last = argv[i][0] ? argv[i][wcslen(argv[i]) - 1] : 0;
            if (last == L't' && i + 1 < argc) ms = (DWORD)std::min(wcstoull(argv[++i], nullptr, 10) * 1000, 0xfffffffeull);
            else if (last == L'w' && i + 1 < argc) of = OpenProcess(SYNCHRONIZE, FALSE, (DWORD)wcstoul(argv[++i], nullptr, 10));
        }
        *rc = SetThreadExecutionState(st) ? 0 : 1;
        if (of) WaitForSingleObject(of, ms); else Sleep(ms);
        return true;
    }
    if (!wcscmp(argv[1], L"diagnose")) {   /* run an app a while and list what it is missing (diagnose.h) */
        std::vector<std::string> args; for (int i = 2; i < argc; i++) args.push_back(utf8(argv[i]));
        std::vector<char *> p; for (auto &a : args) p.push_back(a.data());
        *rc = diagnose::main_cmd(utf8(exe_path()), (int)p.size(), p.data()); return true;
    }
    if (!wcscmp(argv[1], L"update")) { *rc = argc > 2 && !wcscmp(argv[2], L"apps") ? apps_command(argc - 3, argv + 3) : update_command(); return true; }
    if (!wcscmp(argv[1], L"version") || !wcscmp(argv[1], L"--version")) { printf("scion %s\n", SCION_VERSION); *rc = 0; return true; }
    if (!wcscmp(argv[1], L"report")) {   /* a bug report's facts, in a file and on the clipboard */
        std::wstring p = make_report();
        if (p.empty()) { fprintf(stderr, "scion: could not write the report\n"); *rc = 1; return true; }
        CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
        printf("Report saved as %s and copied to the clipboard. It includes folder paths (and your Windows user name): read it before you post it.\n", utf8(p).c_str());
        *rc = 0; return true;
    }
    if (!wcscmp(argv[1], L"library")) { *rc = argc > 2 && !wcscmp(argv[2], L"--list") ? lib_list() : mw_library(argc > 3 && !wcscmp(argv[2], L"--add") ? argv[3] : L""); return true; }
    if (!wcscmp(argv[1], L"bundle")) {
        std::vector<std::string> args; for (int i = 2; i < argc; i++) args.push_back(utf8(argv[i]));
        *rc = mw_make_bundle(args); return true;
    }
    bool ins = !wcscmp(argv[1], L"install");
    bool des = !wcscmp(argv[1], L"uninstall");
    if (!ins && !des) return false;
    if (argc < 3) { fprintf(stderr, "usage: scion %s <App.app>%s\n", ins ? "install" : "uninstall", ins ? "" : " | <bundle id>"); *rc = 2; return true; }
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    *rc = ins ? install(argv[2]) : uninstall(argv[2]);
    CoUninitialize();
    return true;
}
