#pragma once
// Experimental native Windows ARM64 LPAC launch. This checks Windows
// enforcement only. It does not parse or apply a macOS sandbox profile.
#include <windows.h>
#include <sddl.h>
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace scion_lpac {
// Worker stderr can be a shared pipe. Format the entire bounded record
// before writing so another process cannot split a field between calls.
template<typename... Args>
inline void diagnostic(const char *format, Args... args) {
    DWORD last = GetLastError();
    char line[256];
    int length = std::snprintf(line,sizeof line,format,args...);
    HANDLE err = GetStdHandle(STD_ERROR_HANDLE);
    if (err && err != INVALID_HANDLE_VALUE && length > 0 && (size_t)length < sizeof line) {
        DWORD written;
        WriteFile(err,line,(DWORD)length,&written,nullptr);
    }
    SetLastError(last);
}

struct Handle {
    HANDLE value = nullptr;
    Handle() = default;
    Handle(const Handle &) = delete;
    ~Handle() { if (value) CloseHandle(value); }
};
struct Error { DWORD value; };
inline void check(bool success) {
    if (!success) {
        DWORD value=GetLastError();
        throw Error{value ? value : ERROR_ACCESS_DENIED};
    }
}
inline void enforce(bool allowed) {
    if (!allowed) throw Error{ERROR_ACCESS_DENIED};
}
inline bool package_sid(PSID sid) {
    const SID_IDENTIFIER_AUTHORITY authority=SECURITY_APP_PACKAGE_AUTHORITY;
    return sid && IsValidSid(sid) && *GetSidSubAuthorityCount(sid)==8 &&
           !std::memcmp(GetSidIdentifierAuthority(sid),&authority,sizeof(authority)) &&
           *GetSidSubAuthority(sid,0)==SECURITY_APP_PACKAGE_BASE_RID;
}
inline std::vector<BYTE> info(HANDLE token,TOKEN_INFORMATION_CLASS kind) {
    DWORD n=0;
    GetTokenInformation(token,kind,nullptr,0,&n);
    enforce(n && n<=65536);
    std::vector<BYTE> result(n);
    check(GetTokenInformation(token,kind,result.data(),n,&n));
    return result;
}
inline void verify_package(HANDLE token,PSID expected) {
    auto id=info(token,TokenAppContainerSid);
    PSID sid=reinterpret_cast<TOKEN_APPCONTAINER_INFORMATION *>(id.data())->TokenAppContainer;
    enforce(sid && IsValidSid(sid) && EqualSid(sid,expected));
    auto caps=info(token,TokenCapabilities);
    enforce(!reinterpret_cast<TOKEN_GROUPS *>(caps.data())->GroupCount);
}
inline bool token_allows(HANDLE token,PCWSTR principal) {
    // An AppContainer access check must satisfy both the user and package.
    // Test the same right on descriptors differing only by that second ACE.
    const std::wstring sddl=std::wstring(L"O:SYG:SYD:P(A;;FR;;;WD)(A;;FR;;;")+principal+L")";
    PSECURITY_DESCRIPTOR descriptor=nullptr;
    check(ConvertStringSecurityDescriptorToSecurityDescriptorW(
                sddl.c_str(),SDDL_REVISION_1,&descriptor,nullptr));
    GENERIC_MAPPING mapping{FILE_GENERIC_READ,FILE_GENERIC_WRITE,FILE_GENERIC_EXECUTE,FILE_ALL_ACCESS};
    PRIVILEGE_SET privileges{};
    DWORD size=sizeof(privileges),granted=0;
    BOOL access=FALSE;
    BOOL ok=AccessCheck(descriptor,token,FILE_READ_DATA,&mapping,&privileges,&size,&granted,&access);
    DWORD error=GetLastError();
    LocalFree(descriptor);
    if (!ok) throw Error{error};
    enforce(access ? (granted&FILE_READ_DATA)!=0 : granted==0);
    return access;
}
inline void verify_process(HANDLE process,PSID expected) {
    Handle token;
    check(OpenProcessToken(process,TOKEN_QUERY|TOKEN_DUPLICATE,&token.value));
    DWORD ac=0,lpac=0,size=0;
    check(GetTokenInformation(token.value,TokenIsAppContainer,&ac,sizeof(ac),&size));
    enforce(ac==1);
    verify_package(token.value,expected);
    // Some Windows builds reject information class 46 in user mode. Always
    // verify the effective policy, including a positive control. Any other
    // query failure or a negative answer is fatal.
    if (GetTokenInformation(token.value,TokenIsLessPrivilegedAppContainer,&lpac,sizeof(lpac),&size))
        enforce(lpac==1);
    else check(GetLastError()==ERROR_INVALID_PARAMETER);
    Handle duplicate;
    check(DuplicateToken(token.value,SecurityImpersonation,&duplicate.value));
    LPWSTR raw=nullptr;
    check(ConvertSidToStringSidW(expected,&raw));
    try {
        enforce(token_allows(duplicate.value,raw));
        enforce(!token_allows(duplicate.value,L"S-1-15-2-1"));
    } catch (...) {
        LocalFree(raw);
        throw;
    }
    LocalFree(raw);
    auto label=info(token.value,TokenIntegrityLevel);
    PSID integrity=reinterpret_cast<TOKEN_MANDATORY_LABEL *>(label.data())->Label.Sid;
    enforce(integrity && IsValidSid(integrity));
    auto n=*GetSidSubAuthorityCount(integrity);
    enforce(n && *GetSidSubAuthority(integrity,n-1)<=SECURITY_MANDATORY_LOW_RID);
    PROCESS_MITIGATION_CHILD_PROCESS_POLICY policy{};
    check(GetProcessMitigationPolicy(process,ProcessChildProcessPolicy,&policy,sizeof(policy)));
    enforce(policy.NoChildProcessCreation && !policy.AllowSecureProcessCreation);
}
struct Attributes {
    std::vector<BYTE> bytes;
    PPROC_THREAD_ATTRIBUTE_LIST list;
    explicit Attributes(DWORD count) {
        SIZE_T n=0;
        InitializeProcThreadAttributeList(nullptr,count,0,&n);
        check(n>0);
        bytes.resize(n);
        list=reinterpret_cast<PPROC_THREAD_ATTRIBUTE_LIST>(bytes.data());
        check(InitializeProcThreadAttributeList(list,count,0,&n));
    }
    Attributes(const Attributes &)=delete;
    ~Attributes() { DeleteProcThreadAttributeList(list); }
    void set(DWORD_PTR key,void *value,SIZE_T n) {
        check(UpdateProcThreadAttribute(list,0,key,value,n,nullptr,nullptr));
    }
};
} // namespace scion_lpac

// The caller supplies an absolute staged executable, a minimal Unicode
// environment and only the grants the worker may keep. An inherited handle
// retains its access rights even when its underlying object has a private ACL.
// The caller must finish setup, then resume once or terminate on failure.
inline bool scion_launch_isolated(PCWSTR app,PWSTR cmd,STARTUPINFOEXW &si,DWORD flags,
                                  void *env,PCWSTR cwd,PROCESS_INFORMATION *pi,PSID sid,
                                  const std::vector<HANDLE> &handles) noexcept {
    if (pi) *pi={};
    const DWORD permitted=CREATE_UNICODE_ENVIRONMENT|CREATE_SUSPENDED|DETACHED_PROCESS|
                           EXTENDED_STARTUPINFO_PRESENT|CREATE_NO_WINDOW;
    if (!pi || !app || !*app || !cmd || !env || !(flags&CREATE_UNICODE_ENVIRONMENT) ||
        (flags&~permitted) || !scion_lpac::package_sid(sid) || si.lpAttributeList ||
        si.StartupInfo.cbReserved2 || si.StartupInfo.lpReserved2) {
        SetLastError(ERROR_INVALID_PARAMETER);
        return false;
    }
    PROCESS_INFORMATION local{};
    DWORD error;
    try {
        using namespace scion_lpac;
        for (HANDLE h:handles) {
            DWORD state=0;
            enforce(h && h!=INVALID_HANDLE_VALUE);
            check(GetHandleInformation(h,&state));
            enforce(state&HANDLE_FLAG_INHERIT);
        }
        STARTUPINFOEXW launch=si;
        launch.StartupInfo.cb=sizeof(launch);
        if (launch.StartupInfo.dwFlags&STARTF_USESTDHANDLES)
            for (HANDLE h:{launch.StartupInfo.hStdInput,launch.StartupInfo.hStdOutput,launch.StartupInfo.hStdError})
                enforce(!h || std::find(handles.begin(),handles.end(),h)!=handles.end());
        // This kernelbase entry point is also used by Chromium's
        // base/win/access_token.cc. There is no documented Windows version
        // guarantee for an unregistered, profile-free AppContainer.
        using CreateToken = BOOL (WINAPI *)(HANDLE,PSECURITY_CAPABILITIES,PHANDLE);
        auto create=reinterpret_cast<CreateToken>(GetProcAddress(
            GetModuleHandleW(L"kernelbase.dll"),"CreateAppContainerToken"));
        check(create!=nullptr);
        Handle current,ac;
        check(OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY|TOKEN_DUPLICATE,&current.value));
        SECURITY_CAPABILITIES capabilities{};
        capabilities.AppContainerSid=sid;
        check(create(current.value,&capabilities,&ac.value));
        verify_package(ac.value,sid);

        Attributes attrs(handles.empty()?2:3);
        DWORD opt_out=PROCESS_CREATION_ALL_APPLICATION_PACKAGES_OPT_OUT;
        DWORD restrict_children=PROCESS_CREATION_CHILD_PROCESS_RESTRICTED;
        attrs.set(PROC_THREAD_ATTRIBUTE_ALL_APPLICATION_PACKAGES_POLICY,&opt_out,sizeof(opt_out));
        attrs.set(PROC_THREAD_ATTRIBUTE_CHILD_PROCESS_POLICY,&restrict_children,sizeof(restrict_children));
        if (!handles.empty()) attrs.set(PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
              const_cast<HANDLE *>(handles.data()),handles.size()*sizeof(HANDLE));
        launch.lpAttributeList=attrs.list;
        // A detached worker avoids console initialization in a profile-free
        // process. Nothing from the application executes until verification.
        flags=DETACHED_PROCESS|CREATE_SUSPENDED|EXTENDED_STARTUPINFO_PRESENT|CREATE_UNICODE_ENVIRONMENT;
        check(CreateProcessAsUserW(ac.value,app,cmd,nullptr,nullptr,!handles.empty(),flags,
                                   env,cwd,&launch.StartupInfo,&local));
        verify_process(local.hProcess,sid);
        *pi=local;
        return true;
    } catch (const scion_lpac::Error &e) {
        error=e.value ? e.value : ERROR_ACCESS_DENIED;
    } catch (...) {
        error=ERROR_NOT_ENOUGH_MEMORY;
    }
    if (local.hProcess) {
        TerminateProcess(local.hProcess,1);
        WaitForSingleObject(local.hProcess,3000);
        CloseHandle(local.hThread);
        CloseHandle(local.hProcess);
    }
    SetLastError(error);
    return false;
}
