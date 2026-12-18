/* CPU-backed, single-plane BGRA storage. No display or graphics device. */
#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stdio.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL surface %d: %s\n", __LINE__, #x); return 1; } } while (0)
typedef struct __IOSurface *IOSurfaceRef;
extern NSString *const kIOSurfaceWidth, *const kIOSurfaceHeight;
extern NSString *const kIOSurfaceBytesPerElement, *const kIOSurfacePixelFormat;
extern IOSurfaceRef IOSurfaceCreate(CFDictionaryRef properties);
extern size_t IOSurfaceGetWidth(IOSurfaceRef);
extern size_t IOSurfaceGetHeight(IOSurfaceRef);
extern size_t IOSurfaceGetBytesPerRow(IOSurfaceRef);
extern size_t IOSurfaceGetBytesPerElement(IOSurfaceRef);
extern size_t IOSurfaceGetAllocSize(IOSurfaceRef);
extern size_t IOSurfaceGetPlaneCount(IOSurfaceRef);
extern uint32_t IOSurfaceGetPixelFormat(IOSurfaceRef);
extern void *IOSurfaceGetBaseAddress(IOSurfaceRef);
extern int IOSurfaceLock(IOSurfaceRef, uint32_t options, uint32_t *seed);
extern int IOSurfaceUnlock(IOSurfaceRef, uint32_t options, uint32_t *seed);

static const uint32_t bgra = 0x42475241u;
static IOSurfaceRef makeSurface(size_t width, size_t height) {
    NSDictionary *properties = @{ kIOSurfaceWidth: @(width), kIOSurfaceHeight: @(height),
                                  kIOSurfaceBytesPerElement: @4, kIOSurfacePixelFormat: @(bgra) };
    return IOSurfaceCreate((__bridge CFDictionaryRef)properties);
}

int main(void) {
    @autoreleasepool {
        IOSurfaceRef surface = makeSurface(3, 4);
        CHECK(surface);
        CHECK(IOSurfaceGetWidth(surface) == 3 && IOSurfaceGetHeight(surface) == 4);
        CHECK(IOSurfaceGetBytesPerElement(surface) == 4 && IOSurfaceGetPixelFormat(surface) == bgra);
        CHECK(IOSurfaceGetPlaneCount(surface) == 0);
        size_t row = IOSurfaceGetBytesPerRow(surface);
        CHECK(row >= 12 && row <= SIZE_MAX / 4 && IOSurfaceGetAllocSize(surface) >= 4 * row);

        uint32_t seed = 0;
        CHECK(IOSurfaceLock(surface, 0, &seed) == 0);
        uint8_t *bytes = IOSurfaceGetBaseAddress(surface);
        CHECK(bytes);
        for (size_t y = 0; y < 4; ++y)
            for (size_t x = 0; x < 12; ++x)
                bytes[y * row + x] = (uint8_t)(1 + 12 * y + x);
        CHECK(IOSurfaceUnlock(surface, 0, &seed) == 0);

        const uint32_t readOnly = 1;
        CHECK(IOSurfaceLock(surface, readOnly, NULL) == 0);
        const uint8_t *readback = IOSurfaceGetBaseAddress(surface);
        CHECK(readback);
        for (size_t y = 0; y < 4; ++y)
            for (size_t x = 0; x < 12; ++x)
                CHECK(readback[y * row + x] == (uint8_t)(1 + 12 * y + x));
        CHECK(IOSurfaceUnlock(surface, readOnly, NULL) == 0);
        CFRelease(surface);

        CHECK(!makeSurface(0, 4) && !makeSurface(3, 0));
        // Overflow both width * bytesPerElement and bytesPerRow * height.
        CHECK(!makeSurface(SIZE_MAX / 4 + 2, 4));
        CHECK(!makeSurface(3, SIZE_MAX / 2 + 2));
        puts("SURFACE OK: BGRA geometry, padded rows, CPU round trip and invalid dimensions");
    }
    return 0;
}
