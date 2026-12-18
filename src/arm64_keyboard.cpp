/* Read-only snapshots of enabled input locales for the Carbon TIS bridge.
 * This enumerates already loaded layouts. It never loads or activates one,
 * reads a keyboard state, injects input, or changes the dead-key buffer. */
#include "scion.h"
#include "uibridge.h"
#include <algorithm>
#include <atomic>

namespace {
constexpr int MaxLayouts = 64;
std::atomic<HKL> lastAscii{nullptr};

bool maps(HKL layout, wchar_t character) {
    SHORT mapping = VkKeyScanExW(character, layout);
    if (mapping == -1) return false;
    UINT vk = LOBYTE(mapping), mods = HIBYTE(mapping);
    if (mods & ~7u) return false;
    UINT scan = MapVirtualKeyExW(vk, MAPVK_VK_TO_VSC, layout);
    if (!scan) return false;
    BYTE state[256] = {};
    if (mods & 1) state[VK_SHIFT] = 0x80;
    if (mods & 2) state[VK_CONTROL] = 0x80;
    if (mods & 4) state[VK_MENU] = state[VK_RMENU] = 0x80;
    wchar_t text[8] = {};
    // Bit 2 asks Windows to leave keyboard state unchanged.
    return ToUnicodeEx(vk, scan, state, text, 8, 4, layout) == 1 && text[0] == character;
}

bool asciiCapable(HKL layout) {
    // A practical text-entry test. Require the Latin alphabet, the decimal
    // digits (which may need Shift, e.g. AZERTY) and space. Do not assume
    // US punctuation positions, English locale names or US physical keys.
    if (!maps(layout, L' ')) return false;
    for (wchar_t c = L'0'; c <= L'9'; ++c) if (!maps(layout, c)) return false;
    for (wchar_t c = L'a'; c <= L'z'; ++c)
        if (!maps(layout, c) && !maps(layout, c - L'a' + L'A')) return false;
    return true;
}

bool describe(HKL layout, MwKeyLayout &out) {
    wchar_t locale[LOCALE_NAME_MAX_LENGTH] = {};
    if (!LCIDToLocaleName(MAKELCID(LOWORD((uintptr_t)layout), SORT_DEFAULT), locale,
                          LOCALE_NAME_MAX_LENGTH, LOCALE_ALLOW_NEUTRAL_NAMES)) return false;
    out = {};
    out.id_value = (uintptr_t)layout;
    if (!WideCharToMultiByte(CP_UTF8, 0, locale, -1, out.locale, sizeof(out.locale), nullptr, nullptr))
        return false;
    GetLocaleInfoEx(locale, LOCALE_SLOCALIZEDDISPLAYNAME, (wchar_t *)out.label, 128);
    return true;
}
} // namespace

// Returns the number of snapshots written, or -1 on an enumeration error.
// Prefer the active layout and then the most recent eligible layout seen by
// this process. No system-wide keyboard history is consulted.
int scion_list_keyboards(MwKeyLayout *out, unsigned capacity) {
    if (!out || !capacity) return -1;
    HKL layouts[MaxLayouts] = {};
    int n = GetKeyboardLayoutList(MaxLayouts, layouts);
    if (n <= 0) return -1;
    HWND focused = GetForegroundWindow();
    DWORD owner = 0;
    DWORD thread = focused ? GetWindowThreadProcessId(focused, &owner) : 0;
    HKL active = GetKeyboardLayout(owner == GetCurrentProcessId() ? thread : 0);
    auto prefer = [&](HKL candidate) {
        auto found = std::find(layouts, layouts + n, candidate);
        if (found != layouts + n) std::rotate(layouts, found, found + 1);
    };
    prefer(lastAscii.load(std::memory_order_relaxed));
    prefer(active);
    unsigned written = 0;
    for (int i = 0; i < n && written < capacity; ++i) {
        HKL layout = layouts[i];
        if (!layout || std::find(layouts, layouts + i, layout) != layouts + i ||
            !asciiCapable(layout) || !describe(layout, out[written])) continue;
        if (layout == active) lastAscii.store(layout, std::memory_order_relaxed);
        ++written;
    }
    return (int)written;
}
