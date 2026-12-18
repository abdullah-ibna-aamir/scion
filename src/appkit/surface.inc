/* Single-plane CPU surfaces. Export only read-only Mach memory entries.
 * A local identifier, host handle or pointer is never a surface port. */
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <unistd.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>

enum { MWSurfaceHeaderSize = 4096, MWSurfaceLimit = 256u * 1024u * 1024u };
typedef struct {
    uint32_t magic, version, identifier, format;
    uint32_t width, height, element, stride, capacity;
    uint32_t sequence;  /* odd while the producer holds a write lock */
} MWSurfaceHeader;

/* Scion hosts without Mach section support can still allocate local surfaces.
 * A section without actual Mach right disposal is not a usable transport. */
static __typeof__(&mach_make_memory_entry_64) mwMemoryEntry;
static __typeof__(&mach_vm_map) mwMemoryMap;
static BOOL mwSurfaceTransport(void) {
    static int available;
    if (!__atomic_load_n(&available, __ATOMIC_ACQUIRE)) {
        @synchronized([NSObject class]) {
            if (!__atomic_load_n(&available, __ATOMIC_RELAXED)) {
                mwMemoryEntry = dlsym(RTLD_DEFAULT, "mach_make_memory_entry_64");
                mwMemoryMap = dlsym(RTLD_DEFAULT, "mach_vm_map");
                BOOL ok = mwMemoryEntry && mwMemoryMap && dlsym(RTLD_DEFAULT, "mach_port_mod_refs");
                __atomic_store_n(&available, ok ? 1 : -1, __ATOMIC_RELEASE);
            }
        }
    }
    return __atomic_load_n(&available, __ATOMIC_ACQUIRE) > 0;
}

static void *mwSurfaceMap(mach_port_t port, size_t length, vm_prot_t prot) {
    mach_vm_address_t address = 0;
    if (!MACH_PORT_VALID(port) || !mwSurfaceTransport() ||
        mwMemoryMap(mach_task_self(), &address, length, 0, VM_FLAGS_ANYWHERE,
                    port, 0, FALSE, prot, prot, VM_INHERIT_NONE)) return NULL;
    return (void *)address;
}

static MWSurfaceHeader *mwSurfaceAllocate(size_t length) {
    memory_object_size_t size = length;
    mach_port_t port = MACH_PORT_NULL;
    const vm_prot_t rw = VM_PROT_READ | VM_PROT_WRITE;
    if (!mwSurfaceTransport() || mwMemoryEntry(mach_task_self(), &size, 0,
        MAP_MEM_NAMED_CREATE | rw, &port, MACH_PORT_NULL)) return NULL;
    void *base = mwSurfaceMap(port, length, rw);
    mach_port_deallocate(mach_task_self(), port);
    return base;
}

#define MW_SURFACE_KEY(name) NSString *const kIOSurface##name = @"IOSurface" @#name
MW_SURFACE_KEY(Width);
MW_SURFACE_KEY(Height);
MW_SURFACE_KEY(BytesPerElement);
MW_SURFACE_KEY(BytesPerRow);
MW_SURFACE_KEY(AllocSize);
MW_SURFACE_KEY(PixelFormat);
MW_SURFACE_KEY(PlaneInfo);
MW_SURFACE_KEY(PlaneWidth);
MW_SURFACE_KEY(PlaneHeight);
MW_SURFACE_KEY(PlaneBytesPerElement);
MW_SURFACE_KEY(PlaneBytesPerRow);
MW_SURFACE_KEY(PlaneOffset);
MW_SURFACE_KEY(PlaneSize);
#undef MW_SURFACE_KEY

@interface MWCPUSurface : NSObject {
@public
    size_t width, height, element, stride, capacity;
    uint32_t format, identifier, seed, users, readers;
    BOOL writer, readOnly;
    MWSurfaceHeader *mapping;
    void *storage;
    void *bytes;
    NSMutableDictionary *attributes;
}
@end
@implementation MWCPUSurface
- (void)dealloc {
    [attributes release];
    if (mapping) mach_vm_deallocate(mach_task_self(), (uintptr_t)mapping, MWSurfaceHeaderSize + capacity);
    free(storage);
    [super dealloc];
}
@end

typedef MWCPUSurface *MWSurface;
/* Diagnostics describe only the rendering path and dimensions. Bound the
 * output even when a guest presents on every display callback. */
void mw_trace_surface(const char *event, id object, uint32_t window, unsigned depth, BOOL visible) {
    static uint32_t events;
    if (__atomic_load_n(&events, __ATOMIC_RELAXED) >= 64 || !getenv("SCION_TRACE") ||
        ![object isKindOfClass:[MWCPUSurface class]]) return;
    if (__atomic_fetch_add(&events, 1, __ATOMIC_RELAXED) >= 64) return;
    MWSurface s = object;
    fprintf(stderr, "[scion:surface] %s pid=%d id=%u size=%zux%zu format=%08x readonly=%d window=%u depth=%u visible=%d\n",
        event, getpid(), s->identifier, s->width, s->height, s->format, (int)s->readOnly, window, depth, (int)visible);
}
static size_t mwSurfaceNumber(NSDictionary *d, NSString *key, size_t fallback) {
    id number = [d objectForKey:key];
    if (!number) return fallback;
    if (![number isKindOfClass:[NSNumber class]]) return (size_t)-1;
    return [number unsignedLongLongValue];
}

size_t IOSurfaceAlignProperty(NSString *key, size_t value) {
    size_t mask = 0;
    if ([key isEqual:kIOSurfaceBytesPerRow] || [key isEqual:kIOSurfacePlaneBytesPerRow]) mask = 63;
    if ([key isEqual:kIOSurfaceAllocSize] || [key isEqual:kIOSurfacePlaneOffset] ||
        [key isEqual:kIOSurfacePlaneSize]) mask = 4095;
    return value > (size_t)-1 - mask ? 0 : (value + mask) & ~mask;
}

MWSurface IOSurfaceCreate(NSDictionary *properties) {
    if (!properties || [properties objectForKey:kIOSurfacePlaneInfo]) return nil;
    size_t width = mwSurfaceNumber(properties, kIOSurfaceWidth, 0);
    size_t height = mwSurfaceNumber(properties, kIOSurfaceHeight, 0);
    size_t element = mwSurfaceNumber(properties, kIOSurfaceBytesPerElement, 0);
    size_t format = mwSurfaceNumber(properties, kIOSurfacePixelFormat, 0);
    if (!width || !height || !element || width > 65536 || height > 65536 ||
        element > 64 || format > 0xffffffffu) return nil;
    size_t stride = mwSurfaceNumber(properties, kIOSurfaceBytesPerRow,
                                   IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * element));
    const size_t limit = MWSurfaceLimit;
    if (stride < width * element || stride > limit / height) return nil;
    size_t capacity = mwSurfaceNumber(properties, kIOSurfaceAllocSize,
                                     IOSurfaceAlignProperty(kIOSurfaceAllocSize, stride * height));
    if (capacity < stride * height || capacity > limit) return nil;
    MWSurface s = [MWCPUSurface new];
    if (!s) return nil;
    s->width = width;
    s->height = height;
    s->stride = stride;
    s->capacity = capacity;
    s->element = element;
    s->format = (uint32_t)format;
    static uint32_t nextID;
    s->identifier = __atomic_add_fetch(&nextID, 1, __ATOMIC_RELAXED);
    s->mapping = mwSurfaceAllocate(MWSurfaceHeaderSize + capacity);
    if (s->mapping) {
        *s->mapping = (MWSurfaceHeader){0x53494f53, 1, s->identifier, s->format,
            (uint32_t)width, (uint32_t)height, (uint32_t)element, (uint32_t)stride, (uint32_t)capacity, 0};
        s->bytes = (uint8_t *)s->mapping + MWSurfaceHeaderSize;
    } else {
        s->storage = calloc(1, capacity + 4095);
        if (!s->storage) { [s release]; return nil; }
        s->bytes = (void *)(((uintptr_t)s->storage + 4095) & ~(uintptr_t)4095);
    }
    return s;
}

size_t IOSurfaceGetWidth(MWSurface s) { return s ? s->width : 0; }
size_t IOSurfaceGetHeight(MWSurface s) { return s ? s->height : 0; }
size_t IOSurfaceGetBytesPerRow(MWSurface s) { return s ? s->stride : 0; }
size_t IOSurfaceGetBytesPerElement(MWSurface s) { return s ? s->element : 0; }
size_t IOSurfaceGetAllocSize(MWSurface s) { return s ? s->capacity : 0; }
uint32_t IOSurfaceGetPixelFormat(MWSurface s) { return s ? s->format : 0; }
uint32_t IOSurfaceGetID(MWSurface s) { return s ? s->identifier : 0; }
void *IOSurfaceGetBaseAddress(MWSurface s) { return s ? s->bytes : NULL; }
size_t IOSurfaceGetPlaneCount(MWSurface s) { return 0; }
size_t IOSurfaceGetWidthOfPlane(MWSurface s, size_t i) { return i ? 0 : IOSurfaceGetWidth(s); }
size_t IOSurfaceGetHeightOfPlane(MWSurface s, size_t i) { return i ? 0 : IOSurfaceGetHeight(s); }
size_t IOSurfaceGetBytesPerRowOfPlane(MWSurface s, size_t i) { return i ? 0 : IOSurfaceGetBytesPerRow(s); }
void *IOSurfaceGetBaseAddressOfPlane(MWSurface s, size_t i) { return i ? NULL : IOSurfaceGetBaseAddress(s); }

/* CPU-only, no outstanding GPU work to flush. Fail on conflicting locks. */
int IOSurfaceLock(MWSurface s, uint32_t options, uint32_t *seed) {
    if (!s || (options & ~3u)) return 4;
    @synchronized(s) {
        if (s->readOnly) {
            if (!(options & 1)) return KERN_PROTECTION_FAILURE;
            uint32_t n = __atomic_load_n(&s->mapping->sequence, __ATOMIC_ACQUIRE);
            if (n & 1) return KERN_FAILURE;
            s->seed = n >> 1;
        }
        if (s->writer || (!(options & 1) && s->readers) || s->readers == 0xffffffffu) return 5;
        if (options & 1) ++s->readers;
        else {
            s->writer = YES;
            if (s->mapping) __atomic_add_fetch(&s->mapping->sequence, 1, __ATOMIC_ACQ_REL);
        }
        if (seed) *seed = s->seed;
    }
    return 0;
}
int IOSurfaceUnlock(MWSurface s, uint32_t options, uint32_t *seed) {
    if (!s || (options & ~3u)) return 4;
    @synchronized(s) {
        if (options & 1) {
            if (!s->readers) return 4;
            --s->readers;
        } else {
            if (!s->writer) return 4;
            s->writer = NO;
            ++s->seed;
            if (s->mapping) __atomic_add_fetch(&s->mapping->sequence, 1, __ATOMIC_RELEASE);
        }
        if (seed) *seed = s->seed;
    }
    return 0;
}
void IOSurfaceIncrementUseCount(MWSurface s) {
    if (s) @synchronized(s) { if (s->users != 0xffffffffu) ++s->users; }
}
void IOSurfaceDecrementUseCount(MWSurface s) {
    if (s) @synchronized(s) { if (s->users) --s->users; }
}
_Bool IOSurfaceIsInUse(MWSurface s) {
    if (!s) return 0;
    @synchronized(s) { return s->users != 0; }
}
void IOSurfaceSetValue(MWSurface s, NSString *key, id value) {
    if (!s || !key || !value) return;
    @synchronized(s) {
        if (!s->attributes) s->attributes = [NSMutableDictionary new];
        [s->attributes setObject:value forKey:key];
    }
}
id IOSurfaceCopyValue(MWSurface s, NSString *key) {
    if (!s || !key) return nil;
    @synchronized(s) { return [[s->attributes objectForKey:key] retain]; }
}
uint32_t IOSurfaceCreateMachPort(MWSurface s) {
    if (!s || !s->mapping) return MACH_PORT_NULL;
    memory_object_size_t size = MWSurfaceHeaderSize + s->capacity;
    mach_port_t port = MACH_PORT_NULL;
    if (mwMemoryEntry(mach_task_self(), &size, (uintptr_t)s->mapping, VM_PROT_READ,
                      &port, MACH_PORT_NULL)) return MACH_PORT_NULL;
    mw_trace_surface("export", s, 0, 0, NO);
    return port;
}
MWSurface IOSurfaceLookupFromMachPort(uint32_t port) {
    /* Read one fixed prefix first. Shared memory is untrusted. Validate a
     * private copy and never use mutable header fields for bounds thereafter.
     * The second mapping must independently fit the entire claimed image. */
    MWSurfaceHeader *prefix = mwSurfaceMap(port, MWSurfaceHeaderSize, VM_PROT_READ);
    if (!prefix) return nil;
    MWSurfaceHeader h = *prefix;
    mach_vm_deallocate(mach_task_self(), (uintptr_t)prefix, MWSurfaceHeaderSize);
    if (h.magic != 0x53494f53 || h.version != 1 || !h.identifier ||
        !h.width || !h.height || !h.element || h.width > 65536 || h.height > 65536 ||
        h.element > 64 || h.stride < h.width * h.element || h.capacity > MWSurfaceLimit ||
        h.stride > h.capacity / h.height) return nil;
    MWSurface s = [MWCPUSurface new];
    if (!s) return nil;
    s->capacity = h.capacity;
    s->mapping = mwSurfaceMap(port, MWSurfaceHeaderSize + h.capacity, VM_PROT_READ);
    if (!s->mapping) { [s release]; return nil; }
    s->readOnly = YES;
    s->bytes = (uint8_t *)s->mapping + MWSurfaceHeaderSize;
    s->identifier = h.identifier;
    s->format = h.format;
    s->width = h.width; s->height = h.height;
    s->element = h.element; s->stride = h.stride;
    mw_trace_surface("lookup", s, 0, 0, NO);
    return s;
}
int IOSurfaceSetPurgeable(MWSurface s, uint32_t state, uint32_t *old) {
    return 46; /* KERN_NOT_SUPPORTED */
}

static void mwFreeSurfacePixels(void *info, const void *pixels, size_t length) {
    free((void *)pixels);
}

/* Window compositing never reads padding or consults mutable dimensions.
 * A read-only peer cannot reserve the producer's buffer. Take a bounded
 * snapshot and discard it if a write overlapped the copy. The sequence
 * controls frame consistency only, never allocation sizes or offsets. */
CGImageRef mw_copy_surface_image(id object) {
    if (![object isKindOfClass:[MWCPUSurface class]]) return NULL;
    MWSurface s = object;
    if (s->element != 4 || s->format != 0x42475241u) return NULL; /* BGRA */
    size_t row = s->width * 4, length = row * s->height;
    uint8_t *data = malloc(length);
    if (!data) return NULL;
    BOOL copied = NO;
    for (int attempt = 0; attempt < 2 && !copied; ++attempt) {
        uint32_t seed = 0;
        if (IOSurfaceLock(s, 1, &seed)) break;
        for (size_t y = 0; y < s->height; ++y)
            memcpy(data + y * row, (uint8_t *)s->bytes + y * s->stride, row);
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
        copied = !s->readOnly || __atomic_load_n(&s->mapping->sequence, __ATOMIC_RELAXED) == seed * 2;
        IOSurfaceUnlock(s, 1, NULL);
    }
    if (!copied) { free(data); return NULL; }
    /* A shown HWND can still be a blank startup frame. Classify only
     * visible variation, without recording colors, hashes, or pixels. */
    static unsigned traced;
    if (__atomic_load_n(&traced, __ATOMIC_RELAXED) < 16 && getenv("SCION_TRACE") &&
        __atomic_fetch_add(&traced, 1, __ATOMIC_RELAXED) < 16) {
        const uint32_t *pixels = (const uint32_t *)data;
        uint32_t first = pixels[0] >> 24 ? pixels[0] : 0;
        BOOL uniform = YES, transparent = !first;
        for (size_t i = 1; i < length / 4; ++i) {
            uint32_t p = pixels[i] >> 24 ? pixels[i] : 0;
            if (p) transparent = NO;
            if (p != first) { uniform = NO; break; }
        }
        fprintf(stderr, "[scion:surface] sample pid=%d id=%u size=%zux%zu uniform=%d transparent=%d\n",
            getpid(), s->identifier, s->width, s->height, (int)uniform, (int)transparent);
    }
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, data, length, mwFreeSurfacePixels);
    if (!provider) { free(data); return NULL; }
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(s->width, s->height, 8, 32, row, rgb,
        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
        provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(rgb);
    CGDataProviderRelease(provider);
    return image;
}
