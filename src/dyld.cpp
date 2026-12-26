/* dyld.cpp — dyld-lite: maps Mach-O images, rebases, binds, exports, TLV, initializers. */
#include "scion.h"
#ifdef SCION_WINDOWS_ARM64_NATIVE
#include "arm64_platform.h"
#endif

#include "readers.h"
#include "explain.h"
#include <string_view>

/* ======================================================================= Mach-O */
/* Everything read from the file goes through scion-readers (src/readers, Rust): a malformed image (or one made to attack
 * the loader) is refused, never followed out of its buffer. tests/fuzz/fuzz_macho.cpp runs this whole path on
 * generated inputs. */
struct mh64 { uint32_t magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, reserved; };

static void on_command(void *ctx, uint32_t kind, uint64_t v) {
    Image *im = (Image *)ctx;
    auto str = [&] { return (const char *)im->mh + v; };   /* only for the kinds whose value is a name's offset */
    switch (kind) {
    case SCION_LC_SEGMENT: im->segs.push_back((seg64 *)(im->mh + v)); break;
    case SCION_LC_DYLD_INFO: im->di = (dyldinfo *)(im->mh + v); break;
    case SCION_LC_CHAINED_FIXUPS: im->chained = (linkedit *)(im->mh + v); break;
    case SCION_LC_EXPORTS_TRIE: im->exports = (linkedit *)(im->mh + v); break;
    case SCION_LC_MAIN: im->entry = v; break;
    case SCION_LC_UNIXTHREAD: im->entry = v; im->unixthread = true; break;
    case SCION_LC_DYLIB: case SCION_LC_WEAK_DYLIB: case SCION_LC_REEXPORT_DYLIB:
        im->dep_names.push_back(str());
        im->dep_weak.push_back(kind == SCION_LC_WEAK_DYLIB);
        im->dep_reexport.push_back(kind == SCION_LC_REEXPORT_DYLIB);
        break;
    case SCION_LC_ID_DYLIB: im->install_name = str(); break;
    case SCION_LC_RPATH: im->rpaths.push_back(str()); break;
    }
}
struct ExportsCtx { Image *im; uint64_t mh_rt; };
static void on_export(void *ctx, const uint8_t *name, size_t len, uint64_t value, bool absolute) {
    ExportsCtx *e = (ExportsCtx *)ctx;
    e->im->syms[std::string((const char *)name, len)] = absolute ? value : e->mh_rt + value;
}
static void on_reexport(void *ctx, const uint8_t *name, size_t len, int32_t ord, const uint8_t *imp, size_t imp_len) {
    std::string n((const char *)name, len);
    ((ExportsCtx *)ctx)->im->reexported[n] = {ord, imp_len ? std::string((const char *)imp, imp_len) : n};
}
static bool parse_exports(Image &im, const uint8_t *trie, uint64_t size, uint64_t mh_rt) {
    ExportsCtx e{&im, mh_rt};
    return scion_macho_exports(trie, size, &e, on_export, on_reexport);
}
static std::string g_load_err;   /* why map_image refused the last file */
/* ponytail: a refused file stays mapped (the program usually stops there) */
Image *map_image(const std::string &path, uint32_t want) {
    Image *im = new Image;
    g_load_err = "no " + std::string(want == CPU_ARM64 ? "arm64 " : want ? "x86_64 " : "") + "Mach-O slice";
    im->path = path;
    size_t n = 0;
    if (!(im->file = host_map_file(path, &im->file_size))) { g_load_err = "cannot read the file"; delete im; return nullptr; }
    size_t off = 0;
    if (!scion_macho_slice(im->file, im->file_size, want, &off, &n)) { delete im; return nullptr; }
    im->mh = (uint8_t *)im->file + off;
#ifdef SCION_WINDOWS_ARM64_NATIVE
    const mh64 &header = *(const mh64 *)im->mh;
    if (n < sizeof(mh64) || header.magic != 0xfeedfacf || header.cputype != CPU_ARM64 ||
        (header.cpusub & 0x00ffffffu) == 2 /* CPU_SUBTYPE_ARM64E */) {
        g_load_err = "native Windows ARM64 needs an arm64 Mach-O slice (arm64e unsupported)";
        host_unmap_file(im->file, im->file_size);
        delete im;
        return nullptr;
    }
#endif
    ScionMachoLayout lay;
    if (const char *err = scion_macho_commands(im->mh, n, im, on_command, &lay)) { g_load_err = err; delete im; return nullptr; }
    uint64_t lo = lay.lo, hi = lay.hi;
    im->arm = lay.arm;
    if (!im->unixthread && im->entry) {
        for (seg64 *s : im->segs) if (!strncmp(s->segname, "__TEXT", 16)) im->entry += s->vmaddr; /* LC_MAIN is an offset */
    }
    if (im->entry && (im->entry < lo || im->entry >= hi)) { g_load_err = "entry point outside the image"; delete im; return nullptr; }
    /* ponytail: one RWX mapping per image; per-segment VirtualProtect when W^X matters */
    uint64_t len = hi - lo;
    im->base = (uint8_t *)image_alloc(lo, len);
    if (!im->base) { g_load_err = "could not map " + std::to_string(len) + " bytes"; delete im; return nullptr; }
    im->slide = (int64_t)((uint64_t)im->base - lo);
    im->size = len;
    g_images.push_back(im);
    /* segments: whole pages mapped from the file (copy-on-write, loaded on first touch), the rest copied */
    for (seg64 *s : im->segs) {
        if (!s->filesize || !s->maxprot) continue;
        uint64_t off = (uint64_t)(im->mh - im->file) + s->fileoff, whole = s->filesize & ~0xFFFull;
        if (whole && !host_map_segment((void *)im->vm(s->vmaddr), whole, path, off)) whole = 0;
        memcpy((void *)(im->vm(s->vmaddr) + whole), im->mh + s->fileoff + whole, s->filesize - whole);
    }
    im->entry = im->entry ? im->vm(im->entry) : 0;
    bool ok = true;
    if (im->exports) ok = parse_exports(*im, im->mh + im->exports->off, im->exports->size, im->mh_rt());
    else if (im->di && im->di->export_size) ok = parse_exports(*im, im->mh + im->di->export_off, im->di->export_size, im->mh_rt());
    if (!ok) TRACE("%s: malformed export trie (the exports read so far are kept)\n", path.c_str());
    TRACE("%s: %s at %p, %zu exports\n", path.c_str(), im->arm ? "arm64" : "x86_64", im->base, im->syms.size());
    return im;
}

/* ---------------- images and symbol resolution ---------------- */
Image *g_libsys;
std::vector<Image *> g_images;
std::string g_lib_dir;
Image *g_main;
bool guest_pc(uint64_t pc) {
    for (Image *i : g_images) if (pc >= (uint64_t)i->base && pc < (uint64_t)i->base + i->size) return true;
    return false;
}
uint64_t g_missing_stub; /* address that reports an unimplemented import if called */
std::vector<std::string> g_missing;
std::set<std::string> g_missing_weak; /* weak imports bound to NULL (an app calls them only where the OS is new enough) */

static uint64_t find_export(Image *im, const std::string &name, int depth = 0) {
    if (!im || depth > 8) return 0;
    auto it = im->syms.find(name);
    if (it != im->syms.end()) return it->second;
    auto re = im->reexported.find(name);
    if (re != im->reexported.end() && re->second.first >= 1 && re->second.first <= (int)im->deps.size())
        return find_export(im->deps[re->second.first - 1], re->second.second, depth + 1);
    for (size_t i = 0; i < im->deps.size(); i++)
        if (im->dep_reexport[i]) if (uint64_t v = find_export(im->deps[i], name, depth + 1)) return v;
    return 0;
}
/* two-level lookup by library ordinal; scion falls back to a flat search because its libraries
 * do not always place a symbol in the same dylib Apple does */
static uint64_t resolve(Image &im, int ord, const char *name, bool weak = false) {
    Image *target = ord > 0 && ord <= (int)im.deps.size() ? im.deps[ord - 1] : ord == 0 ? &im : ord == -1 ? g_main : nullptr;
    if (uint64_t v = find_export(target, name)) return v;
    for (Image *i : g_images) if (i != target) if (uint64_t v = find_export(i, name)) return v;
    if (weak) { g_missing_weak.insert(name); return 0; } /* weak import not provided: NULL, like dyld */
    g_missing.push_back(name);
#ifdef SCION_WINDOWS_ARM64_NATIVE
    return native_missing_import(name);
#else
    return g_missing_stub;
#endif
}

static std::string dir_of(const std::string &p) { size_t k = p.find_last_of("\\/"); return k == std::string::npos ? "." : p.substr(0, k); }
#ifdef _WIN32
static bool file_exists(const std::string &p) {
#ifdef SCION_WINDOWS_ARM64_NATIVE
    auto path = native_platform::resolve_bundle_link(p);
    std::wstring wide(path.size(),L'\0');
    int n = MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path.data(),(int)path.size(),wide.data(),(int)wide.size());
    if (!n) return false;
    wide.resize(n);
    DWORD a = GetFileAttributesW(wide.c_str());
#else
    DWORD a = GetFileAttributesW(u8w(p).c_str());
#endif
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}
#else
static bool file_exists(const std::string &p) { struct stat st; return !stat(p.c_str(), &st) && S_ISREG(st.st_mode); }
#endif
static std::string expand(const std::string &p, Image *loader) {
    if (!p.rfind("@executable_path", 0)) return dir_of(g_main->path) + p.substr(16);
    if (!p.rfind("@loader_path", 0)) return dir_of(loader->path) + p.substr(12);
    return p;
}
/* install name -> file on disk. Apple system libraries map to scion's lib directory; anything we do not ship
 * resolves to libSystem, whose stubs (and the flat fallback) take over. */
static std::string locate(const std::string &name, Image *loader) {
    static const std::map<std::string, std::string> alias = {
        {"CoreFoundation", "Foundation"}, {"QuartzCore", "Metal"}, {"MetalFX", "Metal"}, {"Cocoa", "AppKit"}, {"OpenGL", "AppKit"}, {"CoreGraphics", "AppKit"}, {"CoreText", "AppKit"}, {"ApplicationServices", "AppKit"},
        {"CoreVideo", "AppKit"}, {"IOSurface", "AppKit"}, {"ImageIO", "AppKit"}, {"UserNotifications", "AppKit"}, {"MetalKit", "AppKit"}, {"IOKit", "AppKit"}, {"CoreBluetooth", "AppKit"}, {"IOBluetooth", "AppKit"}, {"SpriteKit", "AppKit"}, {"Intents", "AppKit"}, {"CoreLocation", "AppKit"}, {"CoreHaptics", "GameController"}, {"AudioUnit", "AudioToolbox"}, {"CoreAudio", "AudioToolbox"}, {"CoreServices", "Foundation"}, {"EventKit", "Foundation"}, {"ScriptingBridge", "Foundation"}, {"libSystem.B", "libSystem.B"},
        {"libc++abi", "libc++.1"}, {"libc++", "libc++.1"},
        {"libswiftUniformTypeIdentifiers", "UniformTypeIdentifiers"},   /* the Swift overlay ships inside scion's framework */
        {"libswiftIOKit", "AppKit"},
        {"OpenGL", "AppKit"},
    };
    if (!name.rfind("@rpath/", 0)) {
        std::vector<std::string> rp = loader->rpaths;
        rp.insert(rp.end(), g_main->rpaths.begin(), g_main->rpaths.end());
        std::string leaf = name.substr(name.find_last_of('/') + 1), own = g_lib_dir + "/" + leaf;
        bool dylib = leaf.find(".dylib") != std::string::npos;
        for (auto &r : rp) {
            /* an rpath into Apple's system (/usr/lib/swift, where macOS 10.14.4 and later keep the Swift runtime) means
               scion's own copy, in that rpath's turn: apps that also run on older macOS ship the old runtime in their
               Frameworks after it (Telegram), and that copy refuses to run on a newer system */
            if (!r.rfind("/usr/lib/swift", 0) || !r.rfind("/System/", 0)) { if (dylib && file_exists(own)) return own; continue; }
            std::string c = expand(r, loader) + "/" + name.substr(7);
            if (file_exists(c)) return c;
        }
        /* other rpaths into Apple's system (Xcode toolchains) mean scion's own copy of the library too */
        return dylib && file_exists(own) ? own : "";
    }
    if (name[0] == '@') { std::string c = expand(name, loader); return file_exists(c) ? c : ""; }
    std::string base = name.substr(name.find_last_of('/') + 1);
    size_t dot = base.find(".dylib"); if (dot != std::string::npos) base = base.substr(0, dot);
    auto a = alias.find(base); if (a != alias.end()) base = a->second;
    std::string c = g_lib_dir + "/" + base + ".dylib";
    if (file_exists(c)) return c;
    if (name.size() > 2 && name[0] == '/' && isalpha((unsigned char)name[1]) && name[2] == '/') { /* /c/... */
        std::string w = std::string(1, (char)toupper(name[1])) + ":" + name.substr(2);
        if (file_exists(w)) return w;
    }
    return "";
}
Image *find_image(const char *suffix) {
    for (Image *i : g_images) if (i->path.size() >= strlen(suffix) && !_stricmp(i->path.c_str() + i->path.size() - strlen(suffix), suffix)) return i;
    return nullptr;
}
static Image *load_rec(const std::string &requested, uint32_t cpu) {
#ifdef SCION_WINDOWS_ARM64_NATIVE
    auto path = native_platform::resolve_bundle_link(requested);
#else
    auto &path = requested;
#endif
    for (Image *i : g_images) if (!_stricmp(i->path.c_str(), path.c_str())) return i;
    Image *im = map_image(path, cpu);
    if (!im) die((path + ": " + g_load_err).c_str());
    for (size_t k = 0; k < im->dep_names.size(); k++) {
        std::string f = locate(im->dep_names[k], im);
        Image *d = f.empty() ? nullptr : load_rec(f, cpu);
        if (!d && !im->dep_weak[k]) {
            TRACE("%s -> %s (not shipped: resolved in libSystem)\n", im->dep_names[k].c_str(), f.c_str());
            d = g_libsys ? g_libsys : load_rec(g_lib_dir + "/libSystem.B.dylib", cpu);
        }
        im->deps.push_back(d);
    }
    return im;
}
#ifdef SCION_WINDOWS_ARM64_NATIVE
static std::vector<Image *> foundation_extras;
#endif
Image *load_all(const std::string &main_path) {
    std::vector<uint8_t> probe;
    /* SCION_ARCH=arm64 (or x86_64) picks that slice of a universal program instead of the native x86_64 one */
    const char *arch = getenv("SCION_ARCH");
#if defined(__aarch64__) || defined(SCION_WINDOWS_ARM64_NATIVE)
    Image *main = map_image(main_path, arch && !strcmp(arch, "x86_64") ? CPU_X86_64 : CPU_ARM64);
    if (!main) die(mw_why_not(main_path, g_load_err + " (an ARM machine runs Apple Silicon programs, not Intel-only ones)").c_str());
    if (!main->arm) die("x86_64 programs need an x86_64 machine: this one runs arm64 (Apple Silicon) programs");
#else
    Image *main = map_image(main_path, arch && !strcmp(arch, "arm64") ? CPU_ARM64 : arch && !strcmp(arch, "x86_64") ? CPU_X86_64 : 0);
#endif
    if (!main) die(mw_why_not(main_path, g_load_err).c_str());
    g_main = main;
    uint32_t cpu = main->arm ? CPU_ARM64 : CPU_X86_64;
    g_libsys = load_rec(g_lib_dir + "/libSystem.B.dylib", cpu);
    if (!g_libsys) die("lib/libSystem.B.dylib is missing next to scion");
#ifdef SCION_WINDOWS_ARM64_NATIVE
    auto zone_path = g_lib_dir + "/libScionZones.dylib";
    auto port_path = g_lib_dir + "/libScionPorts.dylib";
    if (file_exists(port_path)) {
        Image *ports = load_rec(port_path, cpu);
        for (auto *symbol : {"_mach_port_allocate", "_mach_port_insert_right", "_mach_port_deallocate",
                            "_mach_msg", "_mach_msg_send", "_mach_msg_destroy", "_mach_msg_overwrite", "_mach_msg_receive",
                            "_semaphore_create", "_semaphore_destroy", "_semaphore_signal", "_semaphore_wait"}) {
            if (!ports->syms.count(symbol)) die("incompatible libScionPorts");
            g_libsys->syms[symbol] = ports->syms.at(symbol);
        }
        for (auto symbol : {"_mig_get_reply_port","_mig_put_reply_port","_mig_dealloc_reply_port","_mach_reply_port","_pid_for_task",
                            "_fileport_makeport","_fileport_makefd"}) {
            auto entry = ports->syms.find(symbol);
            if (entry != ports->syms.end()) g_libsys->syms[symbol] = entry->second;
        }
        for (auto suffix : {"create", "cancel"}) {
            std::string base = std::string("_dispatch_source_") + suffix;
            auto impl = ports->syms.find("_scion" + base);
            if (impl == ports->syms.end()) continue;
            if (!g_libsys->syms.count(base)) die("incompatible libSystem dispatch");
            g_libsys->syms[std::string("_scion_dispatch_original_") + suffix] = g_libsys->syms.at(base);
            g_libsys->syms[base] = impl->second;
        }
    }
    if (file_exists(zone_path)) {
        Image *zones = load_rec(zone_path, cpu);
        if (zones->syms.count("_scion_ioctl")) {
            g_libsys->syms["_scion_original_ioctl"] = g_libsys->syms.at("_ioctl");
            g_libsys->syms["_ioctl"] = zones->syms.at("_scion_ioctl");
        }
        if (zones->syms.count("_scion_fcntl")) {
            g_libsys->syms["_scion_original_fcntl"] = g_libsys->syms.at("_fcntl");
            g_libsys->syms["_fcntl"] = zones->syms.at("_scion_fcntl");
            g_libsys->syms["_flock"] = zones->syms.at("_scion_flock");
        }
        for (auto name : {"_posix_memalign", "_aligned_alloc", "_valloc"}) {
            auto replacement = zones->syms.find(std::string("_scion") + name);
            if (replacement != zones->syms.end()) g_libsys->syms[name] = replacement->second;
        }
        for (auto *symbol : {"_malloc_default_zone", "_malloc_zone_from_ptr", "_scion_zone_size", "_scion_zone_owner"}) {
            if (!zones->syms.count(symbol)) die("incompatible libScionZones");
            g_libsys->syms[symbol] = zones->syms.at(symbol);
        }
    }
#endif
    for (size_t k = 0; k < main->dep_names.size(); k++) {
        std::string f = locate(main->dep_names[k], main);
        Image *d = f.empty() ? nullptr : load_rec(f, cpu);
        if (!d && !main->dep_weak[k]) d = g_libsys;
        main->deps.push_back(d);
    }
    /* Apple's newer SDKs have the Swift side of Foundation, AppKit and CoreGraphics in the frameworks themselves: a Swift
     * program built with them does not name scion's libraries for it */
    auto loaded = [](const char *leaf) { for (Image *i : g_images) if (i->path.substr(i->path.find_last_of("\\/") + 1) == leaf) return true; return false; };
    if (loaded("libswiftCore.dylib"))
        for (const char *n : {"Foundation", "AppKit", "CoreGraphics"}) {
            std::string f = g_lib_dir + "/libswift" + n + ".dylib";
            if (!loaded((std::string(n == std::string("CoreGraphics") ? "AppKit" : n) + ".dylib").c_str()) || !file_exists(f)) continue;
            main->deps.push_back(load_rec(f, cpu)); main->dep_weak.push_back(false); main->dep_reexport.push_back(false);
        }
    /* SCION_PLUGINS=a.dylib|b.dylib: libraries loaded before the program, as if it linked them (their Objective-C
     * categories fill in what Scion lacks, docs/plugins.md). Appended after the real dependencies, so no binding changes. */
    if (const char *list = getenv("SCION_PLUGINS")) {
        std::string l = list;
        for (size_t a = 0; a < l.size();) {
            size_t b = l.find('|', a); if (b == std::string::npos) b = l.size();
            std::string p = l.substr(a, b - a); a = b + 1;
            if (p.empty()) continue;
            Image *d = load_rec(p, cpu);   /* stops with the loader's reason when the file is missing or has no slice for this CPU */
            main->deps.push_back(d); main->dep_weak.push_back(false); main->dep_reexport.push_back(false);
        }
    }
#ifdef SCION_WINDOWS_ARM64_NATIVE
    // The constant literal @{} uses a global object in newer SDKs.
    // Its layout is fixed by NSConstantDictionary in foundation/constlit.m.
    if (Image *foundation = find_image("/Foundation.dylib")) {
        for (auto name : {"libScionCF.dylib", "libScionBundle.dylib", "libScionRunLoop.dylib", "libScionTLS.dylib", "libScionFSEvents.dylib"}) {
            auto path = g_lib_dir + "/" + name;
            if (!file_exists(path)) continue;
            Image *extra = load_rec(path, cpu);
            foundation_extras.push_back(extra);
            // Prefer the guest CF implementations over the libSystem
            // placeholders intended for Go command-line tools.
            for (auto &[sym, value] : extra->syms) {
                if (!sym.rfind("_CF", 0)) foundation->syms.try_emplace(sym, value);
                // CoreServices is represented by the Foundation image here.
                // libuv requests FSEvents through that framework handle (not
                // RTLD_DEFAULT). Publish only the real stream API exported by
                // the known supplement; keep its existing path restrictions.
                if (std::string_view(name) == "libScionFSEvents.dylib" && !sym.rfind("_FSEventStream", 0))
                    foundation->syms.try_emplace(sym, value);
                if (sym == "_CFDataCreate" || sym == "_CFDataGetBytePtr" || sym == "_CFDataGetLength")
                    g_libsys->syms[sym] = value;
                if (!sym.rfind("_notify_", 0) || !sym.rfind("_FSEvent", 0)) g_libsys->syms[sym] = value;
                if (!sym.rfind("_TIS", 0) || !sym.rfind("_kTIS", 0) || !sym.rfind("_LMGetKbd", 0)
                        || sym == "_UCKeyTranslate") g_libsys->syms[sym] = value;
            }
        }
        static uint64_t empty_dict[5]{};
        auto cls = foundation->syms.find("_OBJC_CLASS_$_NSConstantDictionary");
        if (cls != foundation->syms.end()) {
            empty_dict[0] = cls->second;
            foundation->syms.try_emplace("___NSDictionary0__struct", (uint64_t)empty_dict);
        }
    }
#endif
    return main;
}

static uint64_t on_resolve(void *ctx, int32_t ord, const char *name, bool weak) { return resolve(*(Image *)ctx, ord, name, weak); }
/* a malformed image stops the program with the loader's reason */
void link_image(Image &im) {
    std::vector<uint64_t> segs;
    for (seg64 *s : im.segs) segs.push_back(s->vmaddr);
    ScionMachoLink l{};
    l.mem = im.base; l.size = im.size; l.slide = im.slide; l.mh_rt = im.mh_rt();
    l.segs = segs.data(); l.nsegs = segs.size();
    if (im.chained) { l.chained = im.mh + im.chained->off; l.chained_n = im.chained->size; }
    else if (const dyldinfo *d = im.di) {
        l.dyld_info = true;
        l.rebase = im.mh + d->rebase_off; l.rebase_n = d->rebase_size;
        l.bind = im.mh + d->bind_off; l.bind_n = d->bind_size;
        l.lazy = im.mh + d->lazy_off; l.lazy_n = d->lazy_size;
        /* weak-definition table: only rebind when libSystem provides a stronger definition */
    }
    l.ctx = &im; l.resolve = on_resolve;
    if (const char *err = scion_macho_link(&l)) die((im.path + ": " + err).c_str());
#ifdef SCION_WINDOWS_ARM64_NATIVE
    arm64_prepare_image(im);
#endif
}
/* After linking only the load commands are still read (sections, TLV, initializers): __TEXT holds a copy of them, so
 * point there and let the file go (on Windows it is a heap copy of the whole file). */
void release_image_file(Image &im) {
    if (!im.file) return;
    uint32_t cmds = ((mh64 *)im.mh)->sizeofcmds;
    for (seg64 *t : im.segs) {
        if (t->fileoff || !t->maxprot || t->filesize < sizeof(mh64) + cmds) continue;
        uint8_t *mem = (uint8_t *)im.vm(t->vmaddr);
        for (seg64 *&s : im.segs) s = (seg64 *)(mem + ((uint8_t *)s - im.mh));
        host_unmap_file(im.file, im.file_size);
        im.file = im.mh = nullptr; im.file_size = 0; im.di = nullptr; im.chained = im.exports = nullptr;
        return;
    }
}

/* Darwin x86_64 code may address TSD slots directly through %gs (Go: gs:0x30 holds g).
 * On Windows %gs is the TEB, so rewrite those displacements into TEB.TlsSlots[idx].
 * Pattern: 65 REX.W (8B|89|C7) modrm(mod=00,rm=100) SIB=25 disp32
 * ponytail: byte-pattern scan of __text; switch to a real decoder (Zydis is already linked) if false hits appear */
int patch_gs_tsd(Image &im, DWORD tls_idx) {
    if (im.arm) return 0;
    uint32_t newdisp = 0x1480 + 8 * tls_idx;
    int n = 0;
    for (seg64 *s : im.segs) {
        if (!s->maxprot) continue;   /* not mapped */
        sect64 *sc = (sect64 *)(s + 1);
        for (uint32_t i = 0; i < s->nsects; i++) {
            if (strncmp(sc[i].sectname, "__text", 16)) continue;
            if (sc[i].size < 9) continue;
            uint8_t *p = (uint8_t *)im.vm(sc[i].addr), *e = p + sc[i].size - 9;
            for (; p < e; p++)
                if (p[0] == 0x65 && (p[1] & 0xF8) == 0x48 && (p[2] == 0x8B || p[2] == 0x89 || p[2] == 0xC7) &&
                    (p[3] & 0xC7) == 0x04 && p[4] == 0x25 && *(uint32_t *)(p + 5) == 0x30) {
                    *(uint32_t *)(p + 5) = newdisp; n++; p += 8;
                }
        }
    }
    return n;
}


/* Mach-O thread-local variables: point every descriptor at libSystem's scion_tlv_get_addr with a per-image key */
static int g_tlv_images;
void setup_tlv(Image &im) {
    uint64_t lo = UINT64_MAX, hi = 0; std::vector<sect64 *> descs;
    for (seg64 *s : im.segs) {
        if (!s->maxprot) continue;   /* not mapped */
        sect64 *sc = (sect64 *)(s + 1);
        for (uint32_t i = 0; i < s->nsects; i++) {
            uint8_t type = sc[i].flags & 0xFF;
            if (type == 0x13) descs.push_back(&sc[i]);
            if (type == 0x11 || type == 0x12) { lo = std::min(lo, sc[i].addr); hi = std::max(hi, sc[i].addr + sc[i].size); }
        }
    }
    if (descs.empty()) return;
    if (g_tlv_images >= 32) die("too many images with thread-local variables");
    int key = 480 + g_tlv_images;
    uint64_t *tmpl = (uint64_t *)g_libsys->syms["_scion_tlv_tmpl"] + 2 * g_tlv_images++;
    tmpl[0] = lo == UINT64_MAX ? 0 : im.vm(lo); tmpl[1] = lo == UINT64_MAX ? 0 : hi - lo;
    uint64_t thunk = g_libsys->syms["_scion_tlv_get_addr"];
    for (sect64 *d : descs)
        for (uint64_t *p = (uint64_t *)im.vm(d->addr), *e = p + d->size / 8; p + 2 < e + 1; p += 3) p[0] = thunk, p[1] = key;
    TRACE("TLV: %zu sections, template %llu bytes, key %d\n", descs.size(), (unsigned long long)tmpl[1], key);
}


/* dependencies first; libobjc registers each image's classes before its initializers run (like dyld's objc notify) */
static void init_rec(Image *im, uint64_t *args4, uint64_t objc_hook) {
    if (im->inited) return;
    im->inited = true;
    for (Image *d : im->deps) if (d) init_rec(d, args4, objc_hook);
    bool has_objc = false;
    for (seg64 *s : im->segs) {
        if (!s->maxprot) continue;   /* not mapped */
        sect64 *sc = (sect64 *)(s + 1);
        for (uint32_t i = 0; i < s->nsects; i++) {
            if (!strncmp(sc[i].sectname, "__objc_imageinfo", 16)) has_objc = true;
#ifdef SCION_WINDOWS_ARM64_NATIVE
            // A category cannot attach to an absent class. Mark only that
            // category's target nil as for an unavailable weak-linked class.
            // Direct class references continue to report unsupported imports.
            if (!strncmp(sc[i].sectname, "__objc_catlist", 16) ||
                !strncmp(sc[i].sectname, "__objc_catlist2", 16) ||
                !strncmp(sc[i].sectname, "__objc_nlcatlist", 16)) {
                auto cats = (uint64_t *)im->vm(sc[i].addr);
                for (size_t j = 0; j < sc[i].size / 8; j++) {
                    auto off = cats[j] - (uint64_t)im->base;
                    if (im->size < 16 || off > im->size - 16 || off % 8) continue;
                    auto &cls = ((uint64_t *)cats[j])[1];
                    if (native_unavailable_class(cls)) {
                        TRACE("skipping category for unavailable class in %s\n", im->path.c_str());
                        cls = 0;
                    }
                }
            }
#endif
        }
    }
    if (has_objc) TRACE("objc: registering %s (hook=%llx)\n", im->path.c_str(), (unsigned long long)objc_hook);
    if (has_objc && objc_hook) { uint64_t a[2] = {im->mh_rt(), (uint64_t)im->slide}; call_guest(objc_hook, a, 2); }
    for (seg64 *s : im->segs) {
        if (!s->maxprot) continue;   /* not mapped */
        sect64 *sc = (sect64 *)(s + 1);
        for (uint32_t i = 0; i < s->nsects; i++) {
            uint8_t type = sc[i].flags & 0xFF;
            if (type == 0x9) /* S_MOD_INIT_FUNC_POINTERS */
                for (uint64_t *f = (uint64_t *)im->vm(sc[i].addr), *e = f + sc[i].size / 8; f < e; f++) call_guest(*f, args4, 4);
            else if (type == 0x16) /* S_INIT_FUNC_OFFSETS */
                for (uint32_t *f = (uint32_t *)im->vm(sc[i].addr), *e = f + sc[i].size / 4; f < e; f++) call_guest(im->mh_rt() + *f, args4, 4);
        }
    }
}
static uint64_t g_args4[4], g_objc_hook;
void init_all(Image *main, uint64_t *args4) {
    Image *objc = find_image("libobjc.A.dylib");
    g_objc_hook = objc ? find_export(objc, "__scion_objc_image") : 0;
    memcpy(g_args4, args4, sizeof g_args4);
#ifdef SCION_WINDOWS_ARM64_NATIVE
    for (Image *extra : foundation_extras) init_rec(extra, g_args4, g_objc_hook);
#endif
    init_rec(main, g_args4, g_objc_hook);
}
void init_image(Image *im) {
    if (!g_objc_hook) if (Image *objc = find_image("libobjc.A.dylib")) g_objc_hook = find_export(objc, "__scion_objc_image");
    init_rec(im, g_args4, g_objc_hook);
}
std::string locate_dl(const std::string &name) { return locate(name, g_main); }
Image *load_dl(const std::string &file) { return load_rec(file, g_main->arm ? CPU_ARM64 : CPU_X86_64); }
uint64_t dl_sym(Image *im, const std::string &name) { return find_export(im, name); }
