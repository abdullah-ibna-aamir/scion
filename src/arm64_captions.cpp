// ClosedCaptionProperties is read-only. Keep WinRT interface pointers on the
// calling thread and return only a fixed-size appearance record to AppKit.
#include <windows.h>
#include <roapi.h>
#include <winstring.h>
#include <windows.media.closedcaptioning.h>
#include <cstdint>

int scion_caption_settings(int32_t *out, unsigned count) {
    if (!out || count != 9) return 0;
    using namespace ABI::Windows::Media::ClosedCaptioning;
    HRESULT hr = RoInitialize(RO_INIT_MULTITHREADED);
    bool release = SUCCEEDED(hr);
    if (!release && hr != RPC_E_CHANGED_MODE) return 0;
    static constexpr wchar_t id[] = L"Windows.Media.ClosedCaptioning.ClosedCaptionProperties";
    HSTRING name = nullptr;
    IClosedCaptionPropertiesStatics *prefs = nullptr;
    if (SUCCEEDED(WindowsCreateString(id,ARRAYSIZE(id)-1,&name))) {
        hr = RoGetActivationFactory(name,__uuidof(IClosedCaptionPropertiesStatics),(void **)&prefs);
        WindowsDeleteString(name);
    }
    if (prefs) {
        ClosedCaptionColor fg{}, bg{}, region{};
        ClosedCaptionOpacity opacity{}, background{}, window{};
        ClosedCaptionSize size{};
        ClosedCaptionStyle style{};
        ClosedCaptionEdgeEffect edge{};
        prefs->get_FontColor(&fg);
        prefs->get_BackgroundColor(&bg);
        prefs->get_RegionColor(&region);
        prefs->get_FontOpacity(&opacity);
        prefs->get_BackgroundOpacity(&background);
        prefs->get_RegionOpacity(&window);
        prefs->get_FontSize(&size);
        prefs->get_FontStyle(&style);
        prefs->get_FontEffect(&edge);
        const int32_t record[] = {fg,bg,region,opacity,background,window,size,style,edge};
        memcpy(out, record, sizeof(record));
        prefs->Release();
    }
    if (release) RoUninitialize();
    return prefs != nullptr;
}
