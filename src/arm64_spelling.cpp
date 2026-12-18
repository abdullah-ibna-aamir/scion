/* Read-only Darwin spelling bridge to the installed Windows spell checkers.
 * UTF-16 offsets pass through unchanged. Never add, ignore or replace words. */
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <objbase.h>
#include <spellcheck.h>
#include <wrl/client.h>
#include <climits>
#include <cstdint>
#include <cstring>
#include <memory>
#include <string>

namespace {
using Microsoft::WRL::ComPtr;
static_assert(sizeof(wchar_t) == 2);

// A guest thread may already belong to an STA. Use that apartment as-is.
struct Apartment {
    HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    ~Apartment() { if (SUCCEEDED(hr)) CoUninitialize(); }
};

int list_strings(IEnumString *items, wchar_t *out, unsigned cap) {
    if (!items) return -1;
    std::wstring list;
    for (;;) {
        wchar_t *item = nullptr;
        ULONG fetched = 0;
        HRESULT hr = items->Next(1, &item, &fetched);
        std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> value(item, CoTaskMemFree);
        if (hr == S_FALSE) break;
        if (hr != S_OK || fetched != 1 || !item) return -1;
        if (!*item || wcspbrk(item, L"\r\n")) continue;
        if (!list.empty()) list += L'\n';
        list += item;
        if (list.size() > INT_MAX || (out && list.size() >= cap)) return -1;
    }
    if (out) memcpy(out, list.c_str(), (list.size() + 1) * sizeof(wchar_t));
    return static_cast<int>(list.size());
}

int first_error(ISpellChecker *checker, const std::wstring &input, wchar_t *out) {
    ComPtr<IEnumSpellingError> errors;
    if (checker->Check(input.c_str(), errors.GetAddressOf()) != S_OK || !errors) return -1;
    for (;;) {
        ComPtr<ISpellingError> error;
        HRESULT hr = errors->Next(error.GetAddressOf());
        if (hr == S_FALSE) return 0;
        if (hr != S_OK || !error) return -1;
        CORRECTIVE_ACTION action;
        if (error->get_CorrectiveAction(&action) != S_OK) return -1;
        if (action == CORRECTIVE_ACTION_NONE) continue;
        ULONG start, count;
        if (error->get_StartIndex(&start) != S_OK || error->get_Length(&count) != S_OK ||
            !count || start >= input.size() || count > input.size() - start) return -1;
        const uint32_t range[] = {start, count};
        memcpy(out, range, sizeof(range)); // guest buffer may only be 2-byte aligned
        return 1;
    }
}
} // namespace

// op 0: supported languages; op 1: first error range; op 2: suggestions.
// List calls accept null output with zero capacity for a length query.
// Capacity counts wchar_t units including the terminating zero.
int scion_spelling(int op, const wchar_t *language, const wchar_t *text,
                   unsigned length, wchar_t *output, unsigned capacity) {
    if (op < 0 || op > 2 || (!output && capacity) || (output && !capacity)) return -1;
    if (op == 1) {
        if (!output || capacity < 4) return -1;
        memset(output, 0, 2 * sizeof(uint32_t));
    } else if (output) output[0] = 0;
    if (op && ((!text && length) || length > INT_MAX)) return -1;
    try {
        Apartment apartment;
        if (FAILED(apartment.hr) && apartment.hr != RPC_E_CHANGED_MODE) return -1;
        ComPtr<ISpellCheckerFactory> factory;
        if (FAILED(CoCreateInstance(__uuidof(SpellCheckerFactory), nullptr, CLSCTX_INPROC_SERVER,
                                    IID_PPV_ARGS(factory.GetAddressOf()))) || !factory) return -1;
        ComPtr<IEnumString> items;
        if (op == 0) {
            if (factory->get_SupportedLanguages(items.GetAddressOf()) != S_OK) return -1;
            return list_strings(items.Get(), output, capacity);
        }

        wchar_t tag[LOCALE_NAME_MAX_LENGTH]{};
        if (language && *language) {
            for (unsigned i = 0; language[i]; ++i) {
                if (i + 1 >= LOCALE_NAME_MAX_LENGTH) return -1;
                tag[i] = language[i] == L'_' ? L'-' : language[i];
            }
        } else if (!GetUserDefaultLocaleName(tag, LOCALE_NAME_MAX_LENGTH)) return -1;
        BOOL supported = FALSE;
        if (factory->IsSupported(tag, &supported) != S_OK || !supported) return -1;
        if (!length) return 0;
        ComPtr<ISpellChecker> checker;
        if (factory->CreateSpellChecker(tag, checker.GetAddressOf()) != S_OK || !checker) return -1;
        std::wstring input(text, length);
        if (input.find(L'\0') != std::wstring::npos) return -1; // never silently truncate a range
        if (op == 1) return first_error(checker.Get(), input, output);
        HRESULT hr = checker->Suggest(input.c_str(), items.GetAddressOf());
        if (hr == S_FALSE) return 0;
        if (hr != S_OK) return -1;
        return list_strings(items.Get(), output, capacity);
    } catch (...) {
        // Never unwind through a guest hostcall.
        return -1;
    }
}
