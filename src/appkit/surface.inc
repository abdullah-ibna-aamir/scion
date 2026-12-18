/* Process-local CPU surfaces. A pointer or local identifier is never a Mach
 * right. Reject multi-plane and cross-process requests until the transport
 * can back each surface with a verified shared region. */
#include <stdlib.h>
#include <stdint.h>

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
    BOOL writer;
    void *storage;
    void *bytes;
    NSMutableDictionary *attributes;
}
@end
@implementation MWCPUSurface
- (void)dealloc {
    [attributes release];
    free(storage);
    [super dealloc];
}
@end

typedef MWCPUSurface *MWSurface;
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
    const size_t limit = 256u * 1024u * 1024u;
    if (stride < width * element || stride > limit / height) return nil;
    size_t capacity = mwSurfaceNumber(properties, kIOSurfaceAllocSize,
                                     IOSurfaceAlignProperty(kIOSurfaceAllocSize, stride * height));
    if (capacity < stride * height || capacity > limit) return nil;
    MWSurface s = [MWCPUSurface new];
    if (!s) return nil;
    s->storage = calloc(1, capacity + 4095);
    if (!s->storage) { [s release]; return nil; }
    s->bytes = (void *)(((uintptr_t)s->storage + 4095) & ~(uintptr_t)4095);
    s->width = width;
    s->height = height;
    s->stride = stride;
    s->capacity = capacity;
    s->element = element;
    s->format = (uint32_t)format;
    static uint32_t nextID;
    s->identifier = __atomic_add_fetch(&nextID, 1, __ATOMIC_RELAXED);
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
        if (s->writer || (!(options & 1) && s->readers) || s->readers == 0xffffffffu) return 5;
        if (options & 1) ++s->readers;
        else s->writer = YES;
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
uint32_t IOSurfaceCreateMachPort(MWSurface s) { return 0; }
MWSurface IOSurfaceLookupFromMachPort(uint32_t port) { return nil; }
int IOSurfaceSetPurgeable(MWSurface s, uint32_t state, uint32_t *old) {
    return 46; /* KERN_NOT_SUPPORTED */
}
