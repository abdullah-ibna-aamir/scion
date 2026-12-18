/* Additional POSIX filesystem semantics for the native Windows host. */
#include "scion.h"
#include "arm64_platform.h"
#include <aclapi.h>
#include <winioctl.h>
#include <algorithm>

namespace native_platform {
static const TOKEN_USER *user_token() {
    static const auto data = [] {
        std::vector<unsigned char> bytes;
        HANDLE token;
        if (OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&token)) {
            DWORD n = 0;
            GetTokenInformation(token,TokenUser,nullptr,0,&n);
            bytes.resize(n);
            if (!GetTokenInformation(token,TokenUser,bytes.data(),n,&n)) bytes.clear();
            CloseHandle(token);
        }
        return bytes;
    }();
    return data.empty() ? nullptr : reinterpret_cast<const TOKEN_USER *>(data.data());
}

// Create mode 0700 directories with a protected, inheritable DACL allowing
// only the current user. Never claim this mode based on a pathname or cache.
bool private_directory(const wchar_t *path) {
    auto user = user_token();
    if (!user) { SetLastError(ERROR_ACCESS_DENIED); return false; }
    alignas(ACL) unsigned char buffer[sizeof(ACL) + sizeof(ACCESS_ALLOWED_ACE) + SECURITY_MAX_SID_SIZE]{};
    PACL acl = reinterpret_cast<PACL>(buffer);
    SECURITY_DESCRIPTOR sd;
    if (!InitializeAcl(acl,sizeof buffer,ACL_REVISION) ||
        !AddAccessAllowedAceEx(acl,ACL_REVISION,OBJECT_INHERIT_ACE | CONTAINER_INHERIT_ACE,
                               FILE_ALL_ACCESS,user->User.Sid) ||
        !InitializeSecurityDescriptor(&sd,SECURITY_DESCRIPTOR_REVISION) ||
        !SetSecurityDescriptorDacl(&sd,TRUE,acl,FALSE) ||
        !SetSecurityDescriptorControl(&sd,SE_DACL_PROTECTED,SE_DACL_PROTECTED)) return false;
    SECURITY_ATTRIBUTES sa{sizeof sa,&sd,FALSE};
    return CreateDirectoryW(path,&sa) != 0;
}
bool owner_only(const wchar_t *path) {
    auto user = user_token();
    if (!user) return false;
    PSECURITY_DESCRIPTOR sd = nullptr;
    PACL acl = nullptr;
    if (GetNamedSecurityInfoW((LPWSTR)path,SE_FILE_OBJECT,DACL_SECURITY_INFORMATION,
                              nullptr,nullptr,&acl,nullptr,&sd) != ERROR_SUCCESS) return false;
    void *p = nullptr;
    bool ok = acl && acl->AceCount == 1 && GetAce(acl,0,&p);
    if (ok) {
        auto a = static_cast<const ACCESS_ALLOWED_ACE *>(p);
        ok = a->Header.AceType == ACCESS_ALLOWED_ACE_TYPE && !(a->Header.AceFlags & INHERIT_ONLY_ACE)
             && (a->Mask & FILE_ALL_ACCESS) == FILE_ALL_ACCESS && EqualSid((PSID)&a->SidStart,user->User.Sid);
    }
    LocalFree(sd);
    return ok;
}

// Read the target itself, including dangling symlinks such as process locks.
// The Windows print name omits the NT object manager prefix.
struct LinkData {
    DWORD tag;
    WORD data_length, reserved, substitute_offset, substitute_bytes, print_offset, print_bytes;
    DWORD flags;
    wchar_t names[1];
};
static_assert(offsetof(LinkData,names) == 20);
int64_t link_target(const char *p, char *buffer, size_t cap) {
    if (!p || !buffer || !cap) return guest_error(D_EINVAL);
    auto path = darwin_to_win(p,-1);
    HANDLE h = CreateFileW(path.c_str(),0,FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           nullptr,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS,nullptr);
    if (h == INVALID_HANDLE_VALUE) {
        DWORD err = GetLastError();
        return guest_error(err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND ? D_ENOENT : D_EACCES);
    }
    alignas(LinkData) unsigned char bytes[MAXIMUM_REPARSE_DATA_BUFFER_SIZE];
    DWORD n = 0;
    BOOL ok = DeviceIoControl(h,FSCTL_GET_REPARSE_POINT,nullptr,0,bytes,sizeof bytes,&n,nullptr);
    CloseHandle(h);
    auto d = reinterpret_cast<const LinkData *>(bytes);
    if (!ok || n < offsetof(LinkData,names) || d->tag != IO_REPARSE_TAG_SYMLINK ||
        (d->print_bytes | d->print_offset) & 1 ||
        offsetof(LinkData,names) + d->print_offset + d->print_bytes > n) return guest_error(D_EINVAL);
    std::wstring w(d->names + d->print_offset/2, d->print_bytes/2);
    wchar_t tmp[MAX_PATH+1];
    DWORD len = GetTempPathW(MAX_PATH,tmp);
    if (len && len < MAX_PATH && !_wcsnicmp(w.c_str(),tmp,len)) w = L"/tmp/" + w.substr(len);
    int count = WideCharToMultiByte(CP_UTF8,0,w.data(),(int)w.size(),nullptr,0,nullptr,nullptr);
    if (!count) return guest_error(D_EINVAL);
    std::string s(count,0);
    WideCharToMultiByte(CP_UTF8,0,w.data(),(int)w.size(),s.data(),count,nullptr,nullptr);
    s = win_to_darwin(s);
    cap = std::min(cap,s.size());
    memcpy(buffer,s.data(),cap);
    return (int64_t)cap;
}
}
