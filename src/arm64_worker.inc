/* Opt-in native Windows worker restrictions for the offline probe. The
 * browser is trusted. No raw profile strings, paths or syscall grants come
 * from an application. Every accepted role gets the same restrictive set.
 * The kernel, not a manifest or a command-line flag, is the boundary. */
#include "arm64_container.h"
#include "../compat/arm64-zones/policy.h"

namespace worker {
static bool broker = false;
static bool restricted = false;
static unsigned role;
static DWORD parent;
static std::atomic<bool> applied{false};
static std::mutex manifest_lock;
static std::string prepared;
static std::string encode(const ScionPolicyRecord &record) {
    const uint8_t *bytes = (const uint8_t *)&record;
    static const char digits[] = "0123456789abcdef";
    std::string value;
    value.reserve(sizeof(record)*2);
    for (unsigned i=0; i<sizeof(record); ++i) {
        value += digits[bytes[i] >> 4];
        value += digits[bytes[i] & 15];
    }
    return value;
}

static DWORD real_parent() {
    PROCESS_BASIC_INFORMATION info{};
    ULONG n = 0;
    auto query = reinterpret_cast<decltype(&NtQueryInformationProcess)>(
        GetProcAddress(GetModuleHandleW(L"ntdll.dll"),"NtQueryInformationProcess"));
    if (!query || query(GetCurrentProcess(), ProcessBasicInformation, &info, sizeof info, &n) ||
        n != sizeof(info)) return 0;
    return (DWORD)info.InheritedFromUniqueProcessId;
}

static void initialize(int argc, wchar_t **argv) {
    const char *jobText = getenv("SCION_LPAC_JOB");
    const char *package = getenv("SCION_LPAC_SID");
    if (!jobText && !package) {
        const char *requested = getenv("SCION_PROBE_CONTAINER_SID");
        if (!requested || getenv("SCION_RAW_ARGS")) return;
        PSID sid = nullptr;
        if (!ConvertStringSidToSidA(requested,&sid) || !scion_lpac::package_sid(sid))
            die("invalid isolated probe identity");
        LocalFree(sid);
        broker = true;
        return;
    }
    if (!jobText || !package || !getenv("SCION_RAW_ARGS") || !getenv("SCION_SPAWN_FDS"))
        die("missing restricted worker context");
    char *end = nullptr;
    HANDLE job = (HANDLE)strtoull(jobText, &end, 10);
    BOOL inside = FALSE;
    JOBOBJECT_BASIC_UI_RESTRICTIONS desktop{};
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    if (!job || *end || !IsProcessInJob(GetCurrentProcess(),job,&inside) || !inside ||
        !QueryInformationJobObject(job,JobObjectExtendedLimitInformation,&limits,sizeof(limits),nullptr) ||
        !(limits.BasicLimitInformation.LimitFlags & JOB_OBJECT_LIMIT_ACTIVE_PROCESS) ||
        limits.BasicLimitInformation.ActiveProcessLimit != 1 ||
        !QueryInformationJobObject(job,JobObjectBasicUIRestrictions,&desktop,sizeof(desktop),nullptr) ||
        desktop.UIRestrictionsClass != JOB_OBJECT_UILIMIT_ALL)
        die("worker is outside the required single-process job");
    CloseHandle(job);
    PSID sid = nullptr;
    if (!ConvertStringSidToSidA(package,&sid) || !scion_lpac::package_sid(sid))
        die("invalid worker package");
    try { scion_lpac::verify_process(GetCurrentProcess(),sid); }
    catch (...) { die("worker failed AppContainer verification"); }
    LocalFree(sid);
    _putenv_s("SCION_LPAC_JOB","");
    parent = real_parent();
    if (!parent) die("no kernel worker parent");
    bool network = false, utility = false;
    unsigned kinds = 0, subtypes = 0;
    for (int i=3; i<argc; ++i) {
        if (!wcsncmp(argv[i],L"--type=",7)) ++kinds;
        if (!wcsncmp(argv[i],L"--utility-sub-type=",19)) ++subtypes;
        if (!wcscmp(argv[i],L"--type=renderer")) role = SCION_POLICY_RENDERER;
        if (!wcscmp(argv[i],L"--type=gpu-process")) role = SCION_POLICY_GPU;
        if (!wcscmp(argv[i],L"--type=utility")) utility = true;
        if (!wcscmp(argv[i],L"--utility-sub-type=network.mojom.NetworkService")) network = true;
    }
    if (utility && network) role = SCION_POLICY_NETWORK;
    if (kinds != 1 || subtypes != (utility ? 1u : 0u)) role = 0;
    if (const char *pin = getenv("SCION_LPAC_POLICY")) {
        if (role == SCION_POLICY_RENDERER && strlen(pin) == sizeof(ScionPolicyRecord)*2)
            prepared = pin;
        _putenv_s("SCION_LPAC_POLICY","");
    }
    restricted = true;
    scion_lpac::diagnostic("[scion:worker] pid=%lu parent=%lu role=%u lpac=1 job=1\n",
                           GetCurrentProcessId(),parent,role);
}

static bool copy_record(ScionPolicyRecord &record, const void *src, unsigned size) {
    SIZE_T n = 0;
    return src && size == sizeof(record) &&
           ReadProcessMemory(GetCurrentProcess(),src,&record,sizeof record,&n) &&
           n == sizeof record && scion_policy_record_valid(&record);
}
} // namespace worker

std::string scion_worker_manifest() {
    std::lock_guard<std::mutex> lock(worker::manifest_lock);
    return worker::prepared;
}

int scion_policy_prepare(const void *src, unsigned size) {
    ScionPolicyRecord record{};
    if (!worker::broker || worker::restricted || !worker::copy_record(record,src,size) ||
        record.role != SCION_POLICY_RENDERER || record.browser_pid != GetCurrentProcessId()) return -1;
    std::lock_guard<std::mutex> lock(worker::manifest_lock);
    worker::prepared = worker::encode(record);
    TRACE("Windows worker policy prepared pid=%lu role=%u\n",GetCurrentProcessId(),record.role);
    return 0;
}

int scion_policy_enforce(const void *src, unsigned size) {
    ScionPolicyRecord record{};
    if (!worker::restricted || !worker::role || !worker::copy_record(record,src,size) ||
        record.browser_pid != worker::parent || record.role != worker::role) return -1;
    if (record.role == SCION_POLICY_RENDERER && worker::prepared != worker::encode(record)) return -1;
    if (worker::applied.load()) return -1;
    // UI restrictions are set by the parent while the child is suspended.
    // Verify the transition only once. The extra host calls remain denied.
    if (worker::applied.exchange(true)) return -1;
    scion_lpac::diagnostic("[scion:worker] pid=%lu role=%u Windows lockdown active job_ui=all\n",
                           GetCurrentProcessId(),worker::role);
    return 0;
}
