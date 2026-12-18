/* Native ARM64 probe. Start Scion with an inheritable read-only handle to
 * this test executable. Probe native grandchildren without touching the
 * handle, logging its value or comparing only the potentially reused id. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

static int probe(const wchar_t *self, int expected) {
    const wchar_t *s = _wgetenv(L"SCION_TEST_SENTINEL");
    if (!s || !*s) return 41;
    HANDLE candidate = (HANDLE)(uintptr_t)wcstoull(s,NULL,10);
    BY_HANDLE_FILE_INFORMATION seen, reference;
    int open = GetFileInformationByHandle(candidate,&seen);
    HANDLE ref = CreateFileW(self, GENERIC_READ, FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
                             NULL, OPEN_EXISTING, 0, NULL);
    if (ref == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(ref,&reference)) return 42;
    CloseHandle(ref);
    int same = open && seen.dwVolumeSerialNumber == reference.dwVolumeSerialNumber &&
               seen.nFileIndexHigh == reference.nFileIndexHigh && seen.nFileIndexLow == reference.nFileIndexLow;
    return same == expected ? 0 : 43;
}
static int launch(const wchar_t *app, wchar_t *cmd) {
    STARTUPINFOW si = {0};
    si.cb = sizeof(si);
    // Preserve trace and stdout redirection for the Windows ARM64 suite.
    // Explicitly inherit the sentinel, unlike the host under test.
    si.dwFlags = STARTF_USESTDHANDLES;
    DWORD ids[] = {STD_INPUT_HANDLE,STD_OUTPUT_HANDLE,STD_ERROR_HANDLE};
    HANDLE *stds[] = {&si.hStdInput,&si.hStdOutput,&si.hStdError};
    for (int i=0; i<3; ++i) {
        HANDLE h = GetStdHandle(ids[i]);
        if (h && h != INVALID_HANDLE_VALUE)
            DuplicateHandle(GetCurrentProcess(),h,GetCurrentProcess(),stds[i],0,TRUE,DUPLICATE_SAME_ACCESS);
    }
    PROCESS_INFORMATION pi;
    int ok = CreateProcessW(app,cmd,NULL,NULL,TRUE,CREATE_NO_WINDOW,NULL,NULL,&si,&pi);
    for (int i=0; i<3; ++i) if (*stds[i]) CloseHandle(*stds[i]);
    if (!ok) return 44;
    CloseHandle(pi.hThread);
    DWORD code = 45;
    if (WaitForSingleObject(pi.hProcess,INFINITE) == WAIT_OBJECT_0)
        GetExitCodeProcess(pi.hProcess,&code);
    CloseHandle(pi.hProcess);
    return (int)code;
}
int wmain(int argc, wchar_t **argv) {
    wchar_t self[4096], cmd[16384], value[32];
    DWORD n = GetModuleFileNameW(NULL,self,4096);
    if (!n || n>=4096) return 46;
    if (argc == 2 && !wcscmp(argv[1],L"verify")) return probe(self,0);
    if (argc == 2 && !wcscmp(argv[1],L"baseline")) return probe(self,1);
    if (argc != 3) return 47;
    SECURITY_ATTRIBUTES sa = {sizeof(sa),NULL,TRUE};
    HANDLE sentinel = CreateFileW(self,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
                                  &sa,OPEN_EXISTING,0,NULL);
    if (sentinel == INVALID_HANDLE_VALUE) return 48;
    swprintf(value,32,L"%llu",(unsigned long long)(uintptr_t)sentinel);
    if (!SetEnvironmentVariableW(L"SCION_TEST_SENTINEL",value)) return 49;
    if (swprintf(cmd,16384,L"\"%ls\" baseline",self) < 0 || launch(self,cmd)) return 50;
    if (swprintf(cmd,16384,L"\"%ls\" \"%ls\" \"%ls\"",argv[1],argv[2],self) < 0) return 51;
    int rc = launch(argv[1],cmd);
    CloseHandle(sentinel);
    if (!rc) puts("INHERITANCE OK: sentinel visible in baseline, excluded from Scion grandchild");
    return rc;
}
