/* CPU-backed, single-plane BGRA storage. Headless by default. Pass --window
 * to verify two consecutive frames against Scion's own Win32 client bitmap. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/CAMetalLayer.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include "../../src/uibridge.h"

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
extern mach_port_t IOSurfaceCreateMachPort(IOSurfaceRef);
extern IOSurfaceRef IOSurfaceLookupFromMachPort(mach_port_t);
extern uint32_t IOSurfaceGetID(IOSurfaceRef);
extern NSString *const kCAGravityTopLeft;
extern void mw_render_view_into(NSView *, CGContextRef, CAMetalLayer *__unsafe_unretained *);
@interface CALayer (SurfaceTest)
- (void)setContentsChanged;
- (void)setAutoresizingMask:(unsigned)mask;
@end
@interface MWTestSurfaceView : NSView
@property int changes;
@end
@implementation MWTestSurfaceView
- (void)_mwLayerChanged { ++_changes; }
@end

static const uint32_t bgra = 0x42475241u;
static IOSurfaceRef makeSurface(size_t width, size_t height) {
    NSDictionary *properties = @{ kIOSurfaceWidth: @(width), kIOSurfaceHeight: @(height),
                                  kIOSurfaceBytesPerElement: @4, kIOSurfacePixelFormat: @(bgra) };
    return IOSurfaceCreate((__bridge CFDictionaryRef)properties);
}

/* A peer may send an unrelated or undersized memory entry. Validate that
 * no dimensions used for the eventual display remain peer-controlled. */
static int checkHeaders(void) {
    __typeof__(&mach_make_memory_entry_64) make = dlsym(RTLD_DEFAULT, "mach_make_memory_entry_64");
    __typeof__(&mach_vm_map) map = dlsym(RTLD_DEFAULT, "mach_vm_map");
    CHECK(make && map);
    mach_port_t task = mach_task_self(), port = MACH_PORT_NULL;
    memory_object_size_t size = 16384;
    mach_vm_address_t address = 0;
    vm_prot_t rw = VM_PROT_READ | VM_PROT_WRITE;
    CHECK(!make(task,&size,0,MAP_MEM_NAMED_CREATE|rw,&port,MACH_PORT_NULL));
    CHECK(!map(task,&address,size,0,VM_FLAGS_ANYWHERE,port,0,FALSE,rw,rw,VM_INHERIT_NONE));
    CHECK(!IOSurfaceLookupFromMachPort(port)); /* all zero */
    uint32_t *h = (uint32_t *)address;
    const uint32_t metadata[] = {0x53494f53, 1, 7, bgra, 3, 4, 4, 12, 4096, 0};
    memcpy(h, metadata, sizeof metadata);
    h[7] = 11;
    CHECK(!IOSurfaceLookupFromMachPort(port)); /* stride too small */
    h[7] = 12; h[8] = 32768;
    CHECK(!IOSurfaceLookupFromMachPort(port)); /* section too small */
    h[8] = 4096;
    IOSurfaceRef view = IOSurfaceLookupFromMachPort(port);
    CHECK(view);
    h[4] = h[5] = h[7] = h[8] = UINT32_MAX;
    CHECK(IOSurfaceGetWidth(view)==3 && IOSurfaceGetHeight(view)==4 &&
          IOSurfaceGetBytesPerRow(view)==12 && IOSurfaceGetAllocSize(view)==4096);
    CFRelease(view);
    CHECK(!mach_vm_deallocate(task,address,size) && !mach_port_deallocate(task,port));
    return 0;
}

/* Software display path used by Chromium, without opening a window. Verify
 * the view's final RGBA bitmap, including the transparent surrounding area. */
static int checkLayer(IOSurfaceRef producer, IOSurfaceRef consumer) {
    CHECK(!IOSurfaceLock(producer, 2, NULL));
    uint8_t *bytes = IOSurfaceGetBaseAddress(producer);
    size_t row = IOSurfaceGetBytesPerRow(producer);
    for (unsigned y = 0; y < 4; ++y) {
        for (unsigned x = 0; x < 3; ++x) {
            uint8_t *p = bytes + y * row + 4 * x;
            p[0] = 40 + x; p[1] = 80 + y; p[2] = 130 + x + 3 * y; p[3] = 255;
        }
    }
    CHECK(!IOSurfaceUnlock(producer, 2, NULL));
    MWTestSurfaceView *view = [[MWTestSurfaceView alloc] initWithFrame:NSMakeRect(0, 0, 6, 7)];
    view.wantsLayer = YES;
    CHECK(view.layer);
    CALayer *container = [NSClassFromString(@"CALayer") layer];
    container.anchorPoint = CGPointZero;
    container.geometryFlipped = YES;
    [container setAutoresizingMask:2 | 16];
    [view.layer addSublayer:container];
    CALayer *image = [NSClassFromString(@"CALayer") layer];
    image.contentsGravity = kCAGravityTopLeft;
    image.anchorPoint = CGPointZero;
    [container addSublayer:image];
    int changes = view.changes;
    image.contents = (__bridge id)consumer;
    CHECK(view.changes > changes);
    image.position = CGPointMake(1, 2);
    image.bounds = CGRectMake(0, 0, 3, 4);
    image.contentsScale = 1;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:6 pixelsHigh:7 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:24 bitsPerPixel:32];
    CHECK(bitmap && bitmap.bitmapData);
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    for (int y = 0; y < 7; ++y) {
        for (int x = 0; x < 6; ++x) {
            const uint8_t *p = bitmap.bitmapData + y * 24 + 4 * x;
            if (y >= 2 && y < 6 && x >= 1 && x < 4) {
                CHECK(p[0] == 130 + (x - 1) + 3 * (y - 2));
                CHECK(p[1] == 80 + y - 2 && p[2] == 40 + x - 1 && p[3] == 255);
            } else CHECK(!p[3]);
        }
    }
    CHECK(!IOSurfaceLock(producer, 2, NULL));
    bytes[2] = 211;
    CHECK(!IOSurfaceUnlock(producer, 2, NULL));
    changes = view.changes;
    [image setContentsChanged];
    CHECK(view.changes > changes);
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    CHECK(bitmap.bitmapData[2 * 24 + 4] == 211);
    /* Exercise the native-size BGRA compositor, including clipping and
     * premultiplied source-over. The first column is outside the clip. */
    CHECK(!IOSurfaceLock(producer, 2, NULL));
    const uint8_t half[] = {20, 30, 40, 128};
    memcpy(bytes + 4, half, 4);
    CHECK(!IOSurfaceUnlock(producer, 2, NULL));
    uint8_t bgraPixels[7 * 24];
    memset(bgraPixels, 100, sizeof bgraPixels);
    for (size_t i = 3; i < sizeof bgraPixels; i += 4) bgraPixels[i] = 255;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(bgraPixels,6,7,8,24,rgb,
        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    CHECK(cg);
    CGContextClipToRect(cg, CGRectMake(2, 0, 4, 7));
    mw_render_view_into(view, cg, NULL);
    CGContextRelease(cg);
    const uint8_t *rendered = bgraPixels + 2*24;
    CHECK(rendered[4] == 100 && rendered[8] == 70 && rendered[9] == 80 && rendered[10] == 90 && rendered[11] == 255);
    CHECK(rendered[12] == 42 && rendered[13] == 80 && rendered[14] == 132 && rendered[15] == 255);
    image.hidden = YES;
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    CHECK(!bitmap.bitmapData[2 * 24 + 4 + 3]);
    puts("SURFACE LAYER OK: nested flipped BGRA placement, redraw and visibility");
    return 0;
}

extern int64_t _scion_ui(int, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);
static int paintFrame(IOSurfaceRef source, uint32_t color) {
    CHECK(!IOSurfaceLock(source, 2, NULL));
    for (size_t y = 0; y < 4; ++y) {
        uint8_t *pixels = (uint8_t *)IOSurfaceGetBaseAddress(source) + y * IOSurfaceGetBytesPerRow(source);
        for (size_t x = 0; x < 3; ++x) memcpy(pixels + 4*x, &color, 4);
    }
    CHECK(!IOSurfaceUnlock(source, 2, NULL));
    return 0;
}
static int checkWindow(NSWindow *window, uint32_t expected) {
    MwImage frame = {0};
    CHECK(window.isVisible && _scion_ui(UI_WINDOW_HWND, window.windowNumber, 0, 0, 0, 0));
    CHECK(_scion_ui(UI_TEST, 3, window.windowNumber, (uintptr_t)&frame, 0, 0) == 1);
    CHECK(frame.w && frame.h && frame.pixels);
    uint32_t middle = ((uint32_t *)frame.pixels)[(frame.h / 2) * frame.w + frame.w / 2];
    _scion_ui(UI_FREE, (uintptr_t)frame.pixels, 0, 0, 0, 0);
    CHECK(middle == expected);
    return 0;
}
static int presentWindow(IOSurfaceRef source, IOSurfaceRef peer) {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(80, 80, 96, 128)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.title = @"Scion surface test";
    window.contentView.wantsLayer = YES;
    CALayer *container = [NSClassFromString(@"CALayer") layer];
    container.geometryFlipped = YES;
    container.anchorPoint = CGPointZero;
    [container setAutoresizingMask:2 | 16];
    [window.contentView.layer addSublayer:container];
    CALayer *layer = [NSClassFromString(@"CALayer") layer];
    layer.anchorPoint = CGPointZero;
    [container addSublayer:layer];
    CHECK(!paintFrame(source, 0xff337799));
    layer.contents = (__bridge id)peer;
    layer.bounds = window.contentView.bounds;
    [window orderFront:nil]; /* do not activate the test window */
    [NSTimer scheduledTimerWithTimeInterval:.25 repeats:NO block:^(NSTimer *t) {
        if (checkWindow(window, 0xff337799) || paintFrame(source, 0xff66aa88)) exit(2);
        [layer setContentsChanged];
        [NSTimer scheduledTimerWithTimeInterval:.25 repeats:NO block:^(NSTimer *t2) {
            if (checkWindow(window, 0xff66aa88)) exit(3);
            [window close];
            puts("SURFACE HWND OK: two Win32 client frames from a read-only surface");
            exit(0);
        }];
    }];
    [NSApp run];
    return 4;
}
int main(int argc, char **argv) {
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
        CHECK(!IOSurfaceLookupFromMachPort(MACH_PORT_NULL));
        CHECK(!IOSurfaceLookupFromMachPort(mach_task_self()));
        CHECK(!IOSurfaceCreateMachPort(NULL));
        mach_port_t port = IOSurfaceCreateMachPort(surface);
        if (dlsym(RTLD_DEFAULT, "mach_port_mod_refs")) {
            CHECK(!checkHeaders());
            CHECK(MACH_PORT_VALID(port));
            IOSurfaceRef imported = IOSurfaceLookupFromMachPort(port);
            CHECK(imported && IOSurfaceGetID(imported) == IOSurfaceGetID(surface));
            CHECK(IOSurfaceGetWidth(imported) == 3 && IOSurfaceGetHeight(imported) == 4);
            CHECK(IOSurfaceGetBytesPerRow(imported) == row && IOSurfaceGetPixelFormat(imported) == bgra);
            CHECK(IOSurfaceLock(imported, 0, NULL) == KERN_PROTECTION_FAILURE);
            CHECK(IOSurfaceLock(surface, 2, NULL) == 0);
            bytes[2 * row + 5] = 0xa5;
            CHECK(IOSurfaceLock(imported, readOnly, NULL) != 0);
            CHECK(IOSurfaceUnlock(surface, 2, &seed) == 0);
            CHECK(mach_port_deallocate(mach_task_self(), port) == 0);
            CHECK(!IOSurfaceLookupFromMachPort(port));
            uint32_t importedSeed;
            CHECK(IOSurfaceLock(imported, 3, &importedSeed) == 0 && importedSeed == seed);
            readback = IOSurfaceGetBaseAddress(imported);
            CHECK(readback && readback != bytes && readback[2 * row + 5] == 0xa5);
            CHECK(IOSurfaceUnlock(imported, 3, NULL) == 0);
            CHECK(!checkLayer(surface, imported));
            if (argc == 2 && !strcmp(argv[1], "--window")) return presentWindow(surface, imported);
            CFRelease(imported);
            puts("SURFACE PORT OK: shared read-only mapping and independent port lifetime");
        } else {
            CHECK(!port);
            CHECK(!checkLayer(surface, surface));
        }
        CFRelease(surface);

        CHECK(!makeSurface(0, 4) && !makeSurface(3, 0));
        // Overflow both width * bytesPerElement and bytesPerRow * height.
        CHECK(!makeSurface(SIZE_MAX / 4 + 2, 4));
        CHECK(!makeSurface(3, SIZE_MAX / 2 + 2));
        puts("SURFACE OK: BGRA geometry, padded rows, CPU round trip and invalid dimensions");
    }
    return 0;
}
