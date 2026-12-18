/* Windows GUI entry point for the portable Hex Fiend package. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <string>
#include <vector>

using std::wstring;

static int fail(const wstring &message, DWORD code = 0) {
    wstring detail = message;
    if (code) detail += L"\n\nWindows error " + std::to_wstring(code);
    MessageBoxW(nullptr, detail.c_str(), L"Hex Fiend on Scion", MB_OK | MB_ICONERROR);
    return 1;
}

static bool fileExists(const wstring &path) {
    DWORD a = GetFileAttributesW(path.c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

static bool ensureDirectory(const wstring &path) {
    if (CreateDirectoryW(path.c_str(), nullptr)) return true;
    if (GetLastError() != ERROR_ALREADY_EXISTS) return false;
    DWORD a = GetFileAttributesW(path.c_str());
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}

// Resolve relative paths before switching to the private working directory.
static wstring fullPath(const wchar_t *path) {
    wstring value(32768, L'\0');
    DWORD n = GetFullPathNameW(path, (DWORD)value.size(), value.data(), nullptr);
    if (!n || n >= value.size()) return {};
    value.resize(n);
    return value;
}

// Only allow the diagnostic log and NUL input handle to reach the child.
static DWORD startHost(const wstring &host, wstring &cmd, wstring &env,
                       const wstring &profile, HANDLE (&handles)[2], PROCESS_INFORMATION &process) {
    STARTUPINFOEXW startup{};
    startup.StartupInfo.cb = sizeof startup;
    startup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    startup.StartupInfo.hStdInput = handles[0];
    startup.StartupInfo.hStdOutput = startup.StartupInfo.hStdError = handles[1];
    SIZE_T bytes = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &bytes);
    std::vector<unsigned char> storage(bytes);
    startup.lpAttributeList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
    if (!InitializeProcThreadAttributeList(startup.lpAttributeList, 1, 0, &bytes)) return GetLastError();
    bool started = UpdateProcThreadAttribute(startup.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                                            handles, sizeof handles, nullptr, nullptr) &&
        CreateProcessW(host.c_str(), cmd.data(), nullptr, nullptr, TRUE,
                       CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT | EXTENDED_STARTUPINFO_PRESENT,
                       env.data(), profile.c_str(), &startup.StartupInfo, &process);
    DWORD error = started ? 0 : GetLastError();
    DeleteProcThreadAttributeList(startup.lpAttributeList);
    return error;
}

static int launch(const wstring &dir, int argc, wchar_t **argv) {
    const wstring host = dir + L"\\scion.exe";
    const wstring app = dir + L"\\Hex Fiend.app";
    if (!fileExists(host) || !fileExists(app + L"\\Contents\\MacOS\\Hex Fiend") ||
        !fileExists(dir + L"\\lib\\AppKit.dylib"))
        return fail(L"Extract the entire Scion package before starting Hex Fiend.");

    wstring cmd = L"\"" + host + L"\" \"" + app + L"\"";
    // Existing local files cannot contain quotes or end in a path separator.
    int fileCount = argc > 1 ? argc - 1 : 1;
    for (int i = 0; i < fileCount; ++i) {
        wstring path = argc == 1 ? dir + L"\\Sample.bin" : fullPath(argv[i + 1]);
        if (path.size() < 3 || path[1] != L':' || path.find(L'"') != wstring::npos || !fileExists(path))
            return fail(L"Select an existing file on a local drive.\n\n" + path);
        cmd += L" \"" + path + L"\"";
    }

    PWSTR local = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local)))
        return fail(L"Could not locate the local application data directory.");
    wstring profile = wstring(local) + L"\\ScionHexFiend";
    CoTaskMemFree(local);
    wstring temp = profile + L"\\Temp";
    if (!ensureDirectory(profile) || !ensureDirectory(temp))
        return fail(L"Could not create a writable profile.\n\n" + profile, GetLastError());

    wchar_t windows[MAX_PATH];
    UINT n = GetWindowsDirectoryW(windows, MAX_PATH);
    if (!n || n >= MAX_PATH) return fail(L"Could not locate Windows.", GetLastError());
    wstring root(windows);
    // host.cpp builds the guest's HOME from USERPROFILE and TMPDIR from TEMP.
    // Never inherit credentials, tracing flags or the caller's PATH.
    wstring env;
    for (const wstring &entry : {
            L"APPDATA=" + profile, L"LOCALAPPDATA=" + profile,
            L"PATH=" + root + L"\\System32", wstring(L"SCION_ARCH=arm64"),
            wstring(L"SCION_QUIT_ON_LAST_WINDOW=1"), L"SystemRoot=" + root,
            L"TEMP=" + temp, L"TMP=" + temp, L"USERPROFILE=" + profile, L"windir=" + root}) {
        env += entry;
        env += L'\0';
    }
    // The terminating NUL of env.data() completes the double-NUL block.
    wstring log = profile + L"\\Scion-" + std::to_wstring(GetCurrentProcessId()) +
                  L"-" + std::to_wstring(GetTickCount64()) + L".log";
    SECURITY_ATTRIBUTES sa{sizeof sa, nullptr, TRUE};
    HANDLE handles[2];
    handles[0] = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                             &sa, OPEN_EXISTING, 0, nullptr);
    if (handles[0] == INVALID_HANDLE_VALUE) return fail(L"Could not open NUL.", GetLastError());
    handles[1] = CreateFileW(log.c_str(), GENERIC_WRITE, FILE_SHARE_READ, &sa,
                             CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    PROCESS_INFORMATION process{};
    DWORD error = handles[1] == INVALID_HANDLE_VALUE ? GetLastError() :
        startHost(host, cmd, env, profile, handles, process);
    for (HANDLE h : handles) if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
    if (error) {
        if (handles[1] != INVALID_HANDLE_VALUE) DeleteFileW(log.c_str());
        return fail(L"Could not start Scion in the private profile.\n\n" + profile, error);
    }
    CloseHandle(process.hThread);
    DWORD status = 1;
    if (WaitForSingleObject(process.hProcess, INFINITE) == WAIT_OBJECT_0)
        GetExitCodeProcess(process.hProcess, &status);
    CloseHandle(process.hProcess);
    if (status) {
        fail(L"Scion exited with code " + std::to_wstring(status) + L".\n\nDiagnostic log\n" + log);
        return (int)status;
    }
    DeleteFileW(log.c_str());
    return 0;
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    wstring path(32768, L'\0');
    DWORD n = GetModuleFileNameW(nullptr, path.data(), (DWORD)path.size());
    if (!n || n >= path.size()) return fail(L"Could not locate the launcher.", GetLastError());
    path.resize(n);
    int argc = 0;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv) return fail(L"Could not read the selected files.", GetLastError());
    int status = launch(path.substr(0, path.find_last_of(L'\\')), argc, argv);
    LocalFree(argv);
    return status;
}
