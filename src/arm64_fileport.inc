// Parent-originated package data or an unlinked private scratch file.
// Never grant an arbitrary file nominated by
// another process. Use the final path of the open file, not the guest path.
namespace native_platform {
namespace fileports {
constexpr unsigned limit=512;
struct Entry {
    HANDLE file=nullptr;
    uint32_t name=0,refs=0,queued=0;
    bool local=false;
    bool writable=false;
    void release() {
        if (file && !refs && !queued) { CloseHandle(file); *this=Entry{}; }
    }
};
static std::mutex guard;
static Entry table[limit];
static unsigned next=0x70000000;
static Entry *get(unsigned name) {
    auto &s=table[name%limit];
    return name && s.name==name && s.file ? &s : nullptr;
}
static Entry *reserve() {
    for (unsigned i=0;i<limit && next<0x80000000u;++i) {
        unsigned name=next++;
        auto &s=table[name%limit];
        if (!s.name) { s.name=name; return &s; }
    }
    return nullptr;
}
static bool resource(HANDLE h) {
    if (worker::restricted || !g_main || GetFileType(h)!=FILE_TYPE_DISK) return false;
    BY_HANDLE_FILE_INFORMATION info{};
    if (!GetFileInformationByHandle(h,&info) || info.nNumberOfLinks!=1 ||
        (info.dwFileAttributes&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_DEVICE)) ||
        info.nFileSizeHigh || info.nFileSizeLow>512u*1024*1024) return false;
    wchar_t image[4096],path[4096];
    HANDLE exe=CreateFileW(widen(g_main->path).c_str(),FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,0,nullptr);
    if (exe==INVALID_HANDLE_VALUE) return false;
    auto length=GetFinalPathNameByHandleW(exe,image,4096,0);
    CloseHandle(exe);
    auto n=GetFinalPathNameByHandleW(h,path,4096,0);
    if (!length || length>=4096 || !n || n>=4096 || wcsncmp(image,L"\\\\?\\",4) ||
        image[5]!=L':' || GetDriveTypeW((std::wstring(image+4,3)).c_str())!=DRIVE_FIXED) return false;
    // Compare case-sensitively. Reject streams and files resolved outside
    // the verified package (including via junctions or NTFS symlinks).
    const wchar_t *mark=wcsstr(image,L".app\\Contents\\MacOS\\");
    if (!mark) return false;
    unsigned root=(unsigned)(mark-image)+wcslen(L".app\\Contents\\");
    if (n<=root || wcsncmp(image,path,root) || wcschr(path+root,L':')) return false;
    const wchar_t *rel=path+root;
    if (wcsncmp(rel,L"Resources\\",10) &&
        (wcsncmp(rel,L"Frameworks\\",11) || !wcsstr(rel,L"\\Resources\\"))) return false;
    const wchar_t *ext=wcsrchr(rel,L'.');
    return ext && (!wcscmp(ext,L".pak") || !wcscmp(ext,L".dat") || !wcscmp(ext,L".bin") ||
                   !wcscmp(ext,L".asar"));
}
static bool anonymous_scratch(const Fd &f) {
    if (worker::restricted || !f.fresh_temp || f.write_only ||
        GetFileType(f.h)!=FILE_TYPE_DISK) return false;
    FILE_STANDARD_INFO info{};
    return GetFileInformationByHandleEx(f.h,FileStandardInfo,&info,sizeof(info)) &&
           !info.Directory && info.NumberOfLinks==0 && info.DeletePending &&
           info.EndOfFile.QuadPart>=0 && info.EndOfFile.QuadPart<=(512ll<<20);
}
static int make(int fd) {
    std::lock_guard<std::mutex> guardFd(g_fdmu);
    if (fd<0 || fd>=(int)g_fds.size() || g_fds[fd].kind==FD_FREE) return -9;
    const Fd &src=g_fds[fd];
    bool scratch=src.kind==FD_FILE && anonymous_scratch(src);
    if (src.kind!=FD_FILE || src.borrowed || src.dev || (!scratch && (!src.read_only || !resource(src.h)))) {
        if (getenv("SCION_CHILD_DIAGNOSTICS")) {
            BY_HANDLE_FILE_INFORMATION info{};
            FILE_STANDARD_INFO standard{};
            if (src.kind==FD_FILE) {
                GetFileInformationByHandle(src.h,&info);
                GetFileInformationByHandleEx(src.h,FileStandardInfo,&standard,sizeof(standard));
            }
            TRACE("fileport rejected fd=%d kind=%d read=%d write=%d pending=%d size=%lu links=%lu temporary=%d\n",
                  fd,(int)src.kind,src.read_only,src.write_only,standard.DeletePending,info.nFileSizeLow,
                  info.nNumberOfLinks,src.path.starts_with(darwin_to_win("/tmp/",-1)));
        }
        return -45;
    }
    auto *s=reserve();
    if (!s) return -24;
    s->writable=scratch && !src.read_only;
    DWORD access=FILE_GENERIC_READ | (s->writable ? FILE_WRITE_DATA : 0);
    if (!DuplicateHandle(GetCurrentProcess(),src.h,GetCurrentProcess(),&s->file,access,FALSE,0)) {
        *s=Entry{};
        return -13;
    }
    s->refs=1;
    s->local=true;
    return (int)s->name;
}
static int duplicate(const Entry &s) {
    Fd f;
    f.kind=FD_FILE;
    f.close_on_exec=true;
    f.read_only=!s.writable;
    f.file_lock=std::make_shared<char>();
    if (!DuplicateHandle(GetCurrentProcess(),s.file,GetCurrentProcess(),&f.h,0,FALSE,DUPLICATE_SAME_ACCESS))
        return -24;
    try { return fd_alloc(std::move(f)); }
    catch (...) { CloseHandle(f.h); return -12; }
}
} // fileports
int fileport_queue(unsigned action,const uint32_t *names,uint64_t moves,unsigned n) {
    using namespace fileports;
    if (action>2 || !n || n>64) return 4;
    std::lock_guard<std::mutex> l(guard);
    Entry *items[64]{};
    unsigned count[64]{}, moved[64]{}, used=0;
    for(unsigned i=0;i<n;++i) {
        auto *s=get(names[i]);
        if (!s) return 15;
        unsigned k=0;
        while(k<used && items[k]!=s) ++k;
        if (k==used) items[used++]=s;
        ++count[k];
        if (!action && s->refs<=moved[k]) return 17;
        moved[k]+=(moves>>i)&1;
        if (action && count[k]>s->queued) return 17;
        if (action==1 && s->refs>65535-count[k]) return 19;
        if (!action && s->queued>65535-count[k]) return 19;
    }
    for(unsigned i=0;i<used;++i) {
        auto *s=items[i];
        if (!action) { s->refs-=moved[i]; s->queued+=count[i]; }
        else {
            s->queued-=count[i];
            if (action==1) s->refs+=count[i];
            s->release();
        }
    }
    return 0;
}
int export_fileports(HANDLE child,unsigned n,const uint32_t *names,const unsigned *required,
                     const unsigned *moves,HANDLE *files,unsigned *rights,volatile LONG *issued) {
    using namespace fileports;
    if (!n || n>64 || worker::restricted) return -45;
    std::lock_guard<std::mutex> l(guard);
    Entry *items[64]{};
    for(unsigned i=0;i<n;++i) {
        auto *s=get(names[i]);
        if (!s || !s->local || !required[i] || s->refs<required[i] || moves[i]>required[i]) return -22;
        for(unsigned j=0;j<i;++j) if (items[j]==s) return -22;
        items[i]=s;
    }
    for(unsigned i=0;i<n;++i) {
        rights[i]=items[i]->writable ? 3 : 1;
        if (!DuplicateHandle(GetCurrentProcess(),items[i]->file,child,files+i,0,FALSE,DUPLICATE_SAME_ACCESS))
            return -12;
        __atomic_store_n(issued,(LONG)i+1,__ATOMIC_RELEASE);
    }
    for(unsigned i=0;i<n;++i) {
        items[i]->refs-=moves[i];
        items[i]->release();
    }
    return 0;
}
bool import_fileports(unsigned n,const HANDLE *files,const unsigned *aliases,uint32_t *names,const unsigned *rights) {
    using namespace fileports;
    if (!n || n>64) return false;
    std::lock_guard<std::mutex> l(guard);
    Entry *items[64]{};
    for(unsigned i=0;i<n;++i) {
        DWORD flags=0;
        if (!aliases[i] || aliases[i]>64 || !GetHandleInformation(files[i],&flags) ||
            (flags&HANDLE_FLAG_INHERIT) || GetFileType(files[i])!=FILE_TYPE_DISK) return false;
        for (unsigned j=0;j<i;++j) if (files[j]==files[i]) return false;
    }
    for(unsigned i=0;i<n;++i) {
        if (!(items[i]=reserve())) {
            for(unsigned j=0;j<i;++j) *items[j]=Entry{};
            return false;
        }
    }
    for(unsigned i=0;i<n;++i) {
        names[i]=items[i]->name;
        items[i]->file=files[i];
        items[i]->writable=rights[i]==3;
        items[i]->queued=aliases[i];
    }
    return true;
}
} // native_platform

extern "C" int scion_fileport(int op,unsigned name,int fd) {
    using namespace native_platform::fileports;
    std::lock_guard<std::mutex> l(guard);
    try {
        if (op==0) {
            int rc=make(fd);
            TRACE("fileport_makeport fd=%d rc=%d\n",fd,rc);
            return rc;
        }
        auto *s=get(name);
        if (!s || !s->refs) return -22;
        if (op==1) return duplicate(*s);
        if (op==2) {
            int64_t count=(int64_t)s->refs+fd;
            if (count<0) return -22;
            if (count>65535) return -34;
            s->refs=(unsigned)count;
            s->release();
            return 0;
        }
        if (op==3) return (int)s->refs;
        return -45;
    } catch (...) { return -12; }
}
