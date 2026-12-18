// Standalone Windows ARM64 capability test. Only this binary is run.
// No package registration or changes to existing ACLs. The second run
// explicitly grants only a write handle to a test pipe.
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <bcrypt.h>
#include <sddl.h>
#include <userenv.h>
#include "../../src/arm64_container.h"
#include <cstdio>
#include <string>
#include <vector>

#ifndef _M_ARM64
#error This probe requires native Windows ARM64.
#endif

using std::wstring;
using Bytes = std::vector<unsigned char>;

struct Handle {
    HANDLE value = nullptr;
    Handle() = default;
    explicit Handle(HANDLE h) : value(h) {}
    Handle(const Handle &) = delete;
    ~Handle() { if (value && value != INVALID_HANDLE_VALUE) CloseHandle(value); }
};

struct Failure { unsigned step; DWORD error; };
static void require(bool ok, unsigned step, DWORD error) {
    if (!ok) throw Failure{step, error};
}
static void require(bool ok, unsigned step) {
    if (!ok) throw Failure{step, GetLastError()};
}

static wstring exe_path() {
    wchar_t path[32768];
    DWORD n=GetModuleFileNameW(nullptr,path,_countof(path));
    require(n && n<_countof(path),1);
    return wstring(path,n);
}
static wstring directory(const wstring &path) {
    auto p=path.rfind(L'\\');
    require(p!=wstring::npos,2,ERROR_INVALID_NAME);
    return path.substr(0,p);
}
static wstring sid_text(PSID sid) {
    LPWSTR raw=nullptr;
    require(ConvertSidToStringSidW(sid,&raw),3);
    wstring text(raw);
    LocalFree(raw);
    return text;
}

static Bytes query(HANDLE token, TOKEN_INFORMATION_CLASS info, unsigned step) {
    DWORD size=0;
    GetTokenInformation(token,info,nullptr,0,&size);
    require(size && size<=65536,step);
    Bytes data(size);
    require(GetTokenInformation(token,info,data.data(),size,&size),step);
    return data;
}
// The named TokenIsLessPrivilegedAppContainer information class returns
// ERROR_INVALID_PARAMETER on some current Windows builds. Check the actual
// access decision in both directions, even when the query succeeds.
static bool token_allows(HANDLE token,const wstring &principal) {
    const wstring sddl=L"O:SYG:SYD:P(A;;FR;;;WD)(A;;FR;;;"+principal+L")";
    PSECURITY_DESCRIPTOR descriptor=nullptr;
    require(ConvertStringSecurityDescriptorToSecurityDescriptorW(
                sddl.c_str(),SDDL_REVISION_1,&descriptor,nullptr),23);
    GENERIC_MAPPING mapping{FILE_GENERIC_READ,FILE_GENERIC_WRITE,FILE_GENERIC_EXECUTE,FILE_ALL_ACCESS};
    PRIVILEGE_SET privileges{};
    DWORD size=sizeof(privileges),granted=0;
    BOOL access=FALSE;
    BOOL ok=AccessCheck(descriptor,token,FILE_READ_DATA,&mapping,&privileges,&size,&granted,&access);
    DWORD error=GetLastError();
    LocalFree(descriptor);
    require(ok,24,error);
    return access && (granted&FILE_READ_DATA);
}
static void check_token(HANDLE process, const wstring &expected) {
    Handle token;
    require(OpenProcessToken(process,TOKEN_QUERY|TOKEN_DUPLICATE,&token.value),10);
    DWORD ac=0,lpac=0,size=0;
    require(GetTokenInformation(token.value,TokenIsAppContainer,&ac,sizeof(ac),&size),11);
    require(ac==1,12,ac);
    if (GetTokenInformation(token.value,TokenIsLessPrivilegedAppContainer,&lpac,sizeof(lpac),&size))
        require(lpac==1,14,lpac);
    else require(GetLastError()==ERROR_INVALID_PARAMETER,13);
    Handle check;
    require(DuplicateToken(token.value,SecurityImpersonation,&check.value),25);
    require(token_allows(check.value,expected),26,ERROR_ACCESS_DENIED);
    require(!token_allows(check.value,L"S-1-15-2-1"),27,ERROR_ACCESS_DENIED);
    auto id=query(token.value,TokenAppContainerSid,15);
    auto sid=reinterpret_cast<TOKEN_APPCONTAINER_INFORMATION *>(id.data())->TokenAppContainer;
    require(sid && IsValidSid(sid) && sid_text(sid)==expected,16,ERROR_INVALID_SID);
    auto caps=query(token.value,TokenCapabilities,17);
    DWORD count=reinterpret_cast<TOKEN_GROUPS *>(caps.data())->GroupCount;
    require(!count,18,count);
    auto label=query(token.value,TokenIntegrityLevel,19);
    auto integrity=reinterpret_cast<TOKEN_MANDATORY_LABEL *>(label.data())->Label.Sid;
    auto n=*GetSidSubAuthorityCount(integrity);
    require(n && *GetSidSubAuthority(integrity,n-1)<=SECURITY_MANDATORY_LOW_RID,20,ERROR_ACCESS_DENIED);
    PROCESS_MITIGATION_CHILD_PROCESS_POLICY policy{};
    require(GetProcessMitigationPolicy(process,ProcessChildProcessPolicy,&policy,sizeof(policy)),21);
    require(policy.NoChildProcessCreation && !policy.AllowSecureProcessCreation,22,policy.Flags);
}

static constexpr char marker[]="Scion LPAC test";
struct Report {
    char bytes[sizeof(marker)];
    int startup,outbound,inbound;
};
struct Winsock {
    WSADATA data{};
    int status=WSAStartup(MAKEWORD(2,2),&data);
    ~Winsock() { if (!status) WSACleanup(); }
};
struct TcpSocket {
    SOCKET value;
    TcpSocket() : value(socket(AF_INET,SOCK_STREAM,IPPROTO_TCP)) {}
    explicit TcpSocket(SOCKET s) : value(s) {}
    TcpSocket(const TcpSocket &)=delete;
    ~TcpSocket() { if (value!=INVALID_SOCKET) closesocket(value); }
};
static sockaddr_in loopback(unsigned short port) {
    sockaddr_in addr{};
    addr.sin_family=AF_INET;
    addr.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    addr.sin_port=htons(port);
    return addr;
}
// The broker verifies both directions itself before attempting to use
// the same local listener from a restricted child. No DNS or external IO.
static unsigned short start_server(SOCKET listener) {
    require(listener!=INVALID_SOCKET,91,WSAGetLastError());
    auto addr=loopback(0);
    int n=sizeof(addr);
    require(!bind(listener,reinterpret_cast<sockaddr *>(&addr),n),92,WSAGetLastError());
    require(!listen(listener,1),93,WSAGetLastError());
    require(!getsockname(listener,reinterpret_cast<sockaddr *>(&addr),&n),94,WSAGetLastError());
    require(addr.sin_port && addr.sin_addr.s_addr==htonl(INADDR_LOOPBACK),95,ERROR_INVALID_ADDRESS);
    TcpSocket control;
    require(control.value!=INVALID_SOCKET,96,WSAGetLastError());
    require(!connect(control.value,reinterpret_cast<sockaddr *>(&addr),n),97,WSAGetLastError());
    TcpSocket accepted(accept(listener,nullptr,nullptr));
    require(accepted.value!=INVALID_SOCKET,98,WSAGetLastError());
    return ntohs(addr.sin_port);
}
static int test_tcp(bool outbound,unsigned short port) {
    TcpSocket s;
    if (s.value==INVALID_SOCKET) return WSAGetLastError();
    auto addr=loopback(outbound ? port : 0);
    auto p=reinterpret_cast<sockaddr *>(&addr);
    int r=outbound ? connect(s.value,p,sizeof(addr)) : bind(s.value,p,sizeof(addr));
    if (r==SOCKET_ERROR) return WSAGetLastError();
    if (!outbound && listen(s.value,1)==SOCKET_ERROR) return WSAGetLastError();
    return 0;
}
static void can_read(const wstring &path, bool image) {
    Handle f(CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_DELETE,
                         nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
    require(f.value!=INVALID_HANDLE_VALUE,image?30:31);
    char bytes[sizeof(marker)]{};
    DWORD got=0;
    require(ReadFile(f.value,bytes,sizeof(bytes),&got,nullptr),32);
    require(got==sizeof(bytes) && !memcmp(bytes,image?"MZ":marker,image?2:sizeof(marker)),33,ERROR_INVALID_DATA);
}
static void must_deny(const wstring &path,DWORD access,unsigned step) {
    Handle f(CreateFileW(path.c_str(),access,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
                         nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
    DWORD result=f.value==INVALID_HANDLE_VALUE ? GetLastError() : ERROR_SUCCESS;
    // Missing files and sharing violations must never count as denials.
    require(result==ERROR_ACCESS_DENIED,step,result);
}
static void child(const wstring &expected,unsigned short port) {
    check_token(GetCurrentProcess(),expected);
    const auto exe=exe_path(), root=directory(exe), outer=directory(root);
    can_read(exe,true);
    can_read(root+L"\\allowed.bin",false);
    must_deny(root+L"\\allowed.bin",GENERIC_WRITE,34);
    must_deny(root+L"\\all-packages.bin",GENERIC_READ,35);
    must_deny(outer+L"\\private.bin",GENERIC_READ,36);
    must_deny(outer+L"\\private.bin",GENERIC_WRITE,37);
    // Attempt only this same test image, suspended, so even an unexpected
    // permission grant cannot run a grandchild's code.
    STARTUPINFOW si{};
    si.cb=sizeof(si);
    PROCESS_INFORMATION pi{};
    wstring cmd=L"\""+exe+L"\" --blocked";
    if (CreateProcessW(exe.c_str(),cmd.data(),nullptr,nullptr,FALSE,CREATE_SUSPENDED|CREATE_NO_WINDOW,
                       nullptr,root.c_str(),&si,&pi)) {
        TerminateProcess(pi.hProcess,1);
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
        throw Failure{38,ERROR_SUCCESS};
    }
    DWORD error=GetLastError();
    require(error==ERROR_CHILD_PROCESS_BLOCKED || error==ERROR_ACCESS_DENIED,39,error);
    if (port) {
        Winsock network;
        Report report{};
        memcpy(report.bytes,marker,sizeof(marker));
        report.startup=network.status;
        report.outbound=test_tcp(true,port);
        report.inbound=test_tcp(false,port);
        DWORD written=0;
        require(WriteFile(GetStdHandle(STD_OUTPUT_HANDLE),&report,sizeof(report),&written,nullptr),74);
        require(written==sizeof(report),75,ERROR_WRITE_FAULT);
    }
}

struct Security {
    SECURITY_ATTRIBUTES sa{sizeof(SECURITY_ATTRIBUTES),nullptr,FALSE};
    Security(const wstring &user, const wstring &extra) {
        const wstring dacl=L"D:P(A;;FA;;;"+user+L")"+extra;
        require(ConvertStringSecurityDescriptorToSecurityDescriptorW(
            dacl.c_str(),SDDL_REVISION_1,&sa.lpSecurityDescriptor,nullptr),41);
    }
    ~Security() { LocalFree(sa.lpSecurityDescriptor); }
};
static void create_file(const wstring &path,Security &security,const void *data,DWORD n) {
    Handle h(CreateFileW(path.c_str(),GENERIC_WRITE,0,&security.sa,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr));
    require(h.value!=INVALID_HANDLE_VALUE,42);
    DWORD written=0;
    require(WriteFile(h.value,data,n,&written,nullptr) && written==n,43);
}
static void copy_image(const wstring &source,const wstring &destination,Security &security) {
    Handle in(CreateFileW(source.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_DELETE,
                          nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
    require(in.value!=INVALID_HANDLE_VALUE,44);
    LARGE_INTEGER size{};
    require(GetFileSizeEx(in.value,&size) && size.QuadPart>0 && size.QuadPart<16*1024*1024,45);
    Bytes bytes((size_t)size.QuadPart);
    DWORD got=0;
    require(ReadFile(in.value,bytes.data(),(DWORD)bytes.size(),&got,nullptr) && got==bytes.size(),46);
    create_file(destination,security,bytes.data(),got);
}

struct Identity {
    PSID sid=nullptr;
    wstring name=L"Scion.Probe.";
    Identity() {
        BYTE random[16];
        require(BCryptGenRandom(nullptr,random,sizeof(random),BCRYPT_USE_SYSTEM_PREFERRED_RNG)==0,52);
        for (BYTE b : random) {
            name+=L"0123456789abcdef"[b>>4];
            name+=L"0123456789abcdef"[b&15];
        }
        const auto hr=DeriveAppContainerSidFromAppContainerName(name.c_str(),&sid);
        require(hr==S_OK && sid,53,(DWORD)hr);
    }
    ~Identity() { FreeSid(sid); }
};

static bool inherited(HANDLE process,HANDLE original) {
    Handle copy;
    if (!DuplicateHandle(process,original,GetCurrentProcess(),&copy.value,0,FALSE,DUPLICATE_SAME_ACCESS)) {
        require(GetLastError()==ERROR_INVALID_HANDLE,76);
        return false;
    }
    auto compare=reinterpret_cast<decltype(&CompareObjectHandles)>(GetProcAddress(
        GetModuleHandleW(L"kernelbase.dll"),"CompareObjectHandles"));
    require(compare!=nullptr,88);
    return compare(copy.value,original);
}
static void exercise(const wstring &root,PSID package,unsigned short port) {
    const auto sid=sid_text(package),exe=root+L"\\test.exe";
    STARTUPINFOEXW si{};
    si.StartupInfo.cb=sizeof(si);
    PROCESS_INFORMATION pi{};
    wstring cmd=L"\""+exe+L"\" --child "+sid;
    wchar_t win[MAX_PATH];
    auto n=GetSystemWindowsDirectoryW(win,_countof(win));
    require(n && n<_countof(win),61);
    wstring env=L"SystemRoot="+wstring(win);
    env.push_back(0); // std::wstring supplies the second NUL.
    DWORD flags=CREATE_NO_WINDOW|EXTENDED_STARTUPINFO_PRESENT|CREATE_UNICODE_ENVIRONMENT;
    Handle reader,writer;
    std::vector<HANDLE> grants;
    auto launch=[&](DWORD options,PSID expected) {
        return scion_launch_isolated(exe.c_str(),cmd.data(),si,options,env.data(),root.c_str(),&pi,expected,grants);
    };
    auto reject=[&](DWORD options,PSID expected,unsigned step) {
        if (launch(options,expected)) {
            TerminateProcess(pi.hProcess,1);
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
            throw Failure{step,ERROR_SUCCESS};
        }
        require(!pi.hProcess && !pi.hThread && GetLastError()!=ERROR_SUCCESS,step);
    };
    reject(flags,nullptr,77);
    reject(flags|CREATE_NEW_CONSOLE,package,78);
    if (port) {
        require(CreatePipe(&reader.value,&writer.value,nullptr,0),79);
        grants.push_back(writer.value);
        reject(flags,package,80); // Non-inheritable handle.
        require(SetHandleInformation(reader.value,HANDLE_FLAG_INHERIT,HANDLE_FLAG_INHERIT),81);
        require(SetHandleInformation(writer.value,HANDLE_FLAG_INHERIT,HANDLE_FLAG_INHERIT),82);
        si.StartupInfo.dwFlags=STARTF_USESTDHANDLES;
        si.StartupInfo.hStdOutput=reader.value;
        reject(flags,package,83); // Standard handle absent from the grant list.
        si.StartupInfo.hStdOutput=writer.value;
        cmd+=L" --pipe "+std::to_wstring(port);
    }
    require(launch(flags,package),62);
    Handle process(pi.hProcess),thread(pi.hThread);
    DWORD code=0;
    try {
        check_token(pi.hProcess,sid);
        if (port) {
            require(inherited(pi.hProcess,writer.value),84,ERROR_INVALID_HANDLE);
            require(!inherited(pi.hProcess,reader.value),85,ERROR_ACCESS_DENIED);
        }
        require(ResumeThread(pi.hThread)==1,63);
        DWORD wait=WaitForSingleObject(pi.hProcess,10000);
        require(wait==WAIT_OBJECT_0,64,wait);
        require(GetExitCodeProcess(pi.hProcess,&code),65);
    } catch (...) {
        TerminateProcess(pi.hProcess,1);
        WaitForSingleObject(pi.hProcess,3000);
        throw;
    }
    if (code) {
        if ((code>>24)==0x7e) throw Failure{(code>>16)&255,code&0xffff};
        throw Failure{66,code};
    }
    if (port) {
        Report report{};
        DWORD got=0;
        require(PeekNamedPipe(reader.value,&report,sizeof(report),&got,nullptr,nullptr),86);
        require(got==sizeof(report) && !memcmp(report.bytes,marker,sizeof(marker)),87,ERROR_INVALID_DATA);
        // A provider initialization failure is not evidence that a firewall
        // rule matched. Report this case separately. Never accept connection
        // refusal, missing listeners, or generic timeouts as policy denials.
        if (report.startup==WSASYSCALLFAILURE) {
            require(report.outbound==WSANOTINITIALISED,99,report.outbound);
            require(report.inbound==WSANOTINITIALISED,100,report.inbound);
            puts("LPAC TCP unavailable: WSAStartup 10107, both socket calls 10093. Firewall behavior unverified.");
        } else {
            require(!report.startup,101,report.startup);
            require(report.outbound==WSAEACCES,102,report.outbound);
            require(report.inbound==WSAEACCES,103,report.inbound);
            puts("LPAC TCP denied: WSAEACCES for both outbound and inbound loopback tests");
        }
    }
}

static void parent() {
    Handle current;
    require(OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&current.value),54);
    auto user=query(current.value,TokenUser,55);
    const auto owner=sid_text(reinterpret_cast<TOKEN_USER *>(user.data())->User.Sid);
    Identity identity;
    const auto sid=sid_text(identity.sid);
    const auto self=exe_path(),outer=directory(self)+L"\\"+identity.name;
    const auto root=outer+L"\\payload",exe=root+L"\\test.exe";
    Security private_access(owner,L"");
    Security rx(owner,L"(A;;FRFX;;;"+sid+L")");
    Security ro(owner,L"(A;;FR;;;"+sid+L")");
    // Negative control for ALL APPLICATION PACKAGES opt-out.
    Security all_packages(owner,L"(A;;FR;;;S-1-15-2-1)");
    require(CreateDirectoryW(outer.c_str(),&private_access.sa),56);
    require(CreateDirectoryW(root.c_str(),&rx.sa),57);
    copy_image(self,exe,rx);
    create_file(root+L"\\allowed.bin",ro,marker,sizeof(marker));
    create_file(root+L"\\all-packages.bin",all_packages,marker,sizeof(marker));
    create_file(outer+L"\\private.bin",private_access,marker,sizeof(marker));
    can_read(exe,true);
    for (auto &path : {root+L"\\allowed.bin",root+L"\\all-packages.bin",outer+L"\\private.bin"})
        can_read(path,false);

    exercise(root,identity.sid,0);
    Winsock network;
    require(!network.status,90,network.status);
    TcpSocket listener;
    exercise(root,identity.sid,start_server(listener.value));
    puts("LPAC OK: ARM64, exact package SID, no capabilities, low integrity, child creation restricted");
    puts("LPAC OK: binary and allowed file readable, all-packages and private files denied");
    puts("LPAC OK: allowed and private writes denied, grandchild blocked");
    puts("LPAC OK: explicit output pipe inherited, unlisted inheritable read end excluded");
}

int wmain(int argc,wchar_t **argv) {
    SetErrorMode(SEM_FAILCRITICALERRORS|SEM_NOGPFAULTERRORBOX);
    bool worker=(argc==3 || (argc==5 && !wcscmp(argv[3],L"--pipe"))) && !wcscmp(argv[1],L"--child");
    try {
        if (worker) child(argv[2],argc==5 ? (unsigned short)_wtoi(argv[4]) : 0);
        else if (argc==1) parent();
        else return 2;
        return 0;
    } catch (const Failure &e) {
        if (worker) return int(0x7e000000u|(e.step<<16)|(e.error&0xffffu));
        fprintf(stderr,"LPAC failed at step %u, error %lu (0x%08lx)\n",e.step,e.error,e.error);
        return 1;
    }
}
