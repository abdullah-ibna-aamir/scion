/* arm64_native.cpp — Apple Silicon guests on native Windows ARM64.
 *
 * The guest and host reserve x18. Both ABIs pass non-variadic integer and
 * pointer arguments in x0..x7 and preserve x19..x29 and d8..d15. Scion's
 * hostcall table is deliberately restricted to six fixed 64-bit arguments.
 * Only that narrow interface and the fixed-arity entry points below cross ABIs.
 * Guest code handles its own Objective-C, variadics, Swift and struct returns.
 */
#include "scion.h"
#ifndef SCION_WINDOWS_ARM64_NATIVE
#error Build this backend only for native Windows ARM64 (not ARM64EC)
#endif
#include <winternl.h>
#include <stddef.h>

namespace {
constexpr size_t tls_offset = offsetof(TEB, TlsSlots);
static_assert(sizeof(void *) == 8 && tls_offset % 8 == 0 &&
              tls_offset / 8 + 63 < 4096, "TEB TLS array needs a scaled LDR offset");
constexpr uint32_t unsupported_svc = 0x00005343u; // UDF #0x5343

// Darwin passes the little-endian unsigned 128-bit operand in x0:x1.
// Spell it as two registers at the ABI boundary; LLVM supplies the conversion.
double uint128_as_double(uint64_t lo, uint64_t hi) {
    return (double)(((unsigned __int128)hi << 64) | lo);
}

// The distributed guest libSystem discards pthread_join's result argument.
// On the native backend the host-private field instead holds the worker's
// full-width return pointer once its thread trampoline returns.
int native_pthread_join(gthread *thread, void **result) {
    if (!thread || !thread->handle) return 3;  // Darwin ESRCH
    if (thread == cur_gthread()) return 11;    // Darwin EDEADLK
    if (WaitForSingleObject((HANDLE)thread->handle, INFINITE) != WAIT_OBJECT_0) return 3;
    if (result) *result = (void *)thread->host;
    return 0;
}
}

void arm64_init(const std::string &path) {
    // Check the actual TEB layout and the TLS indirection before rewriting any code.
    if (g_tls_self >= 64) die("native ARM64 needs a direct Windows TLS slot");
    void *saved = TlsGetValue(g_tls_self);
    int marker = 0;
    if (!TlsSetValue(g_tls_self, &marker) ||
        NtCurrentTeb()->TlsSlots[g_tls_self] != &marker ||
        !TlsSetValue(g_tls_self, saved))
        die("Windows TLS layout does not match the native ARM64 backend");
    g_libsys->syms.emplace("___floatuntidf", (uint64_t)&uint128_as_double);
    g_libsys->syms["_pthread_join"] = (uint64_t)&native_pthread_join;
    TRACE("native ARM64 direct execution: %s (Windows TLS slot %lu)\n", path.c_str(), g_tls_self);
}

/* Darwin reads its pthread/TSD pointer via MRS Xt, TPIDRRO_EL0. Use one
 * LDR Xt,[x18,#TEB.TlsSlots[index]] instead. No length, branch, register
 * allocation or flags change. Only in-memory copies of instruction sections
 * are edited. Includes images brought in later by dlopen.
 *
 * An Apple SVC is not a Windows system call. Trap unsupported direct syscalls
 * rather than issuing them to the host. Normal libSystem calls use g_hc.
 */
void arm64_prepare_image(Image &im) {
    if (!im.arm) die("native ARM64 cannot execute an Intel image");
    const uint32_t ldr = 0xf9400000u | ((uint32_t)(tls_offset / 8 + g_tls_self) << 10) | (18u << 5);
    size_t patched = 0, syscalls = 0;
    for (const seg64 *s : im.segs) {
        if (!(s->maxprot & 4)) continue;
        const sect64 *sections = (const sect64 *)(s + 1);
        for (uint32_t i = 0; i < s->nsects; ++i) {
            const sect64 &sec = sections[i];
            if (!(sec.flags & 0x80000400u) && strncmp(sec.sectname, "__text", 16)) continue;
            if (sec.size < 4) continue;
            uint64_t addr = im.vm(sec.addr);
            if (addr & 3) die("unaligned ARM64 instruction section");
            // scion_macho_commands checks that the section lies within its mapped segment.
            uint32_t *words = (uint32_t *)addr;
            for (size_t j = 0; j < sec.size / 4; ++j) {
                uint32_t insn = words[j];
                if ((insn & ~31u) == 0xd53bd060u) {
                    if ((insn & 31) == 18) die("guest code would overwrite the reserved x18 register");
                    words[j] = ldr | (insn & 31);
                    ++patched;
                } else if ((insn & 0xffe0001fu) == 0xd4000001u) {
                    words[j] = unsupported_svc;
                    ++syscalls;
                }
            }
        }
    }
    // Seal entire host pages of executable code after binding. Leave mixed
    // pages alone: Objective-C method lists in __TEXT can still be updated
    // by libobjc, including method_setImplementation and swizzling.
    for (const seg64 *seg : im.segs) {
        if (seg->initprot != 5 || !seg->vmsize || (seg->maxprot & 2)) continue;
        const auto *sections = (const sect64 *)(seg + 1);
        for (uint32_t i = 0; i < seg->nsects; ++i) {
            const auto &section = sections[i];
            if (strncmp(section.sectname,"__text",16)) continue;
            uint64_t base = im.vm(section.addr);
            uint64_t start = (base + 4095) & ~4095ull, end = (base + section.size) & ~4095ull;
            DWORD old;
            if (start < end && !VirtualProtect((void *)start,end-start,PAGE_EXECUTE_READ,&old))
                die("failed to protect executable image text");
        }
    }
    if (patched || syscalls)
        TRACE("%s: %zu native TSD loads, %zu unsupported SVC sites\n", im.path.c_str(), patched, syscalls);
    if (!FlushInstructionCache(GetCurrentProcess(), im.base, im.size))
        die("failed to publish ARM64 guest instructions");
}

/* The host has already entered the gthread on a fully committed Windows
 * thread stack. A fresh alternate stack would break nested guest callbacks
 * and make Windows stack limits wrong. Let BLR and RET manage x30 normally. */
uint64_t run_arm64(uint64_t pc, const uint64_t *args, int n, uint64_t, gthread *t) {
    if (!pc || (pc & 3) || !t || cur_gthread() != t || n < 0 || n > 8 || (n && !args))
        die("invalid native ARM64 entry or thread binding");
    uint64_t a[8]{};
    if (n) memcpy(a, args, (size_t)n * sizeof *a);
    using Entry = uint64_t (*)(uint64_t, uint64_t, uint64_t, uint64_t,
                               uint64_t, uint64_t, uint64_t, uint64_t);
    return ((Entry)pc)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
}

void arm64_invalidate(uint64_t addr, uint64_t n) {
    if (n) FlushInstructionCache(GetCurrentProcess(), (void *)addr, (SIZE_T)n);
}
void arm64_exit() {}
void arm64_thread_end() {}
void arm64_mem_changed() {}
uint64_t arm64_translate(uint64_t addr) { return addr; }
size_t arm64_alias_count() { return 0; }
void arm64_alias_set(uint64_t, uint64_t, uint64_t src) {
    if (src) die("native ARM64 does not support software memory aliases");
}

static void copy_regs(const CONTEXT &c, darm_state &r) {
    memcpy(r.x, c.X, sizeof r.x);
    r.fp = c.Fp; r.lr = c.Lr; r.sp = c.Sp; r.pc = c.Pc;
    r.cpsr = c.Cpsr; r.pad = 0;
}

bool arm64_thread_peek(gthread *t, darm_state *st, bool *hostcall, uint64_t *callbacks, uint64_t *code_reads) {
    if (!t || !t->handle || t->tid == GetCurrentThreadId()) return false;
    HANDLE h = (HANDLE)t->handle;
    CONTEXT c{};
    c.ContextFlags = CONTEXT_INTEGER | CONTEXT_CONTROL;
    if (SuspendThread(h) == (DWORD)-1) return false;
    BOOL ok = GetThreadContext(h, &c);
    ResumeThread(h);
    if (!ok) return false;
    copy_regs(c, *st);
    *hostcall = !guest_pc(c.Pc);
    *callbacks = *code_reads = 0;  // no JIT or slow-path memory accesses
    return true;
}

int arm64_thread_ctl(gthread *t, int op, int flavor, void *state) {
    if (!t || !t->handle || t->tid == GetCurrentThreadId()) return -1;
    HANDLE h = (HANDLE)t->handle;
    if (op == D_THREAD_SUSPEND) return SuspendThread(h) == (DWORD)-1 ? -1 : 0;
    if (op == D_THREAD_RESUME) return ResumeThread(h) == (DWORD)-1 ? -1 : 0;
    if (op != D_THREAD_GET_STATE || !state) return -4;
    if (flavor != D_ARM_THREAD_STATE64 && flavor != D_ARM_NEON_STATE64) return -4;
    CONTEXT c{};
    c.ContextFlags = CONTEXT_FULL;
    if (SuspendThread(h) == (DWORD)-1) return -1;
    BOOL ok = GetThreadContext(h, &c);
    ResumeThread(h);
    if (!ok) return -1;
    if (flavor == D_ARM_THREAD_STATE64) {
        copy_regs(c, *(darm_state *)state);
    } else {
        auto &r = *(darm_neon *)state;
        memcpy(r.v, c.V, sizeof r.v);
        r.fpsr = c.Fpsr; r.fpcr = c.Fpcr; r.pad = 0;
    }
    return 0;
}

// libSystem delivers self-signals directly. An async signal cannot be injected
// at an arbitrary host program counter. hc_tkill should report ENOTSUP.
void arm64_signal(gthread *, int sig) {
    TRACE("native ARM64: cross-thread signal %d unsupported\n", sig);
}

bool arm64_exception(PEXCEPTION_POINTERS ep) {
    const EXCEPTION_RECORD &ex = *ep->ExceptionRecord;
    CONTEXT &c = *ep->ContextRecord;
    if (!guest_pc(c.Pc)) return false;
    if (ex.ExceptionCode == EXCEPTION_ILLEGAL_INSTRUCTION && !(c.Pc & 3) &&
        *(const uint32_t *)c.Pc == unsupported_svc) {
        fprintf(stderr, "scion: unsupported direct Darwin syscall at pc=%llx\n", (unsigned long long)c.Pc);
    }
    return false;
}
