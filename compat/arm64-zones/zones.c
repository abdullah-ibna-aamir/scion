/* Supplemental ARM64 guest library for Scion. The real allocations are made
 * by the guest's libSystem, never by the Windows heap. */
#include "zones.h"
extern void *malloc(size_t), *realloc(void *, size_t), *memset(void *, int, size_t);
extern void free(void *);
extern void *memcpy(void *, const void *, size_t);
extern size_t strlen(const char *);

enum { MAX_ZONES = 256, HASH_SIZE = 1024, PAGE_SIZE_ARM64 = 16384 };
typedef struct Owned {
    Zone zone;
    ZoneStats stats;
    char *label;
} Owned;
typedef struct Block {
    struct Block *next;
    Zone *owner;
    void *base, *addr;
    size_t length, reserved;
} Block;

static Owned normal, purgeable;
static Zone *registry[MAX_ZONES] = {&normal.zone, &purgeable.zone};
static Block *blocks[HASH_SIZE];
static unsigned held;
Zone **malloc_zones = registry;
unsigned malloc_num_zones = 2;
static void lock(void) {
    while (__atomic_exchange_n(&held, 1, __ATOMIC_ACQUIRE))
        while (__atomic_load_n(&held, __ATOMIC_RELAXED)) {}
}
static void unlock(void) { __atomic_store_n(&held, 0, __ATOMIC_RELEASE); }

static int add_zone(Zone *z) {
    if (!z) return 0;
    lock();
    for (unsigned i = 0; i < malloc_num_zones; i++)
        if (registry[i] == z) { unlock(); return 1; }
    if (malloc_num_zones == MAX_ZONES) { unlock(); return 0; }
    registry[malloc_num_zones++] = z;
    unlock();
    return 1;
}
void malloc_zone_register(Zone *z) { (void)add_zone(z); }
void malloc_zone_unregister(Zone *z) {
    lock();
    for (unsigned i = 0; i < malloc_num_zones; ++i) {
        if (registry[i] != z) continue;
        /* On Darwin the last registered zone fills the vacated slot.
         * Chromium relies on this when promoting its delegating zone. */
        unsigned last = --malloc_num_zones;
        registry[i] = registry[last];
        registry[last] = NULL;
        break;
    }
    unlock();
}
Zone *malloc_default_zone(void) {
    lock();
    Zone *z = malloc_num_zones ? registry[0] : &normal.zone;
    unlock();
    return z;
}
Zone *malloc_default_purgeable_zone(void) { return &purgeable.zone; }

int malloc_get_all_zones(uint32_t task, void *reader, uintptr_t **addresses, unsigned *count) {
    if (!addresses || !count) return 4; /* KERN_INVALID_ARGUMENT */
    *addresses = NULL;
    *count = 0;
    if (task != mach_task_self_ || reader) return 5; /* no remote task reader */
    static _Thread_local uintptr_t snapshot[MAX_ZONES];
    lock();
    for (unsigned i = 0; i < malloc_num_zones; ++i) snapshot[i] = (uintptr_t)registry[i];
    *addresses = snapshot;
    *count = malloc_num_zones;
    unlock();
    return 0;
}

/* These callbacks track allocations made through a zone. A size() probe
 * must never read bytes adjacent to an arbitrary, potentially foreign pointer. */
static Block **slot(const void *p) {
    uintptr_t h = (uintptr_t)p;
    Block **s = &blocks[((h >> 4) ^ (h >> 14)) & (HASH_SIZE - 1)];
    while (*s && (*s)->addr != p) s = &(*s)->next;
    return s;
}
static size_t z_size(Zone *z, const void *p) {
    lock();
    Block *b = *slot(p);
    size_t n = b && b->owner == z ? b->length : 0;
    unlock();
    return n;
}
/* Custom allocators can own blocks outside Scion's own heap. Query
 * registered callbacks without holding the registry lock across guest code. */
static size_t lookup(const void *p, Zone **owner) {
    if (!p) return 0;
    Zone *custom[MAX_ZONES];
    unsigned count = 0;
    lock();
    Block *b = *slot(p);
    if (b) {
        size_t n = b->length;
        if (owner) *owner = b->owner;
        unlock();
        return n;
    }
    for (unsigned i = 0; i < malloc_num_zones; ++i) {
        Zone *z = registry[i];
        if (z && z->size && z->size != z_size) custom[count++] = z;
    }
    unlock();
    for (unsigned i = 0; i < count; ++i) {
        Zone *z = custom[i];
        size_t n = z->size(z,p);
        if (n) {
            if (owner) *owner = z;
            return n;
        }
    }
    return 0;
}
size_t scion_zone_size(const void *p) { return lookup(p,NULL); }
Zone *scion_zone_owner(const void *p) {
    Zone *z = NULL;
    lookup(p,&z);
    return z;
}
Zone *malloc_zone_from_ptr(const void *p) {
    if (!p) return NULL;
    Zone *z = scion_zone_owner(p);
    /* Preserve Scion's default-zone convention for ordinary libSystem pointers. */
    return z ? z : &normal.zone;
}
static void *z_aligned(Zone *z, size_t alignment, size_t n) {
    if (alignment < sizeof(void *) || (alignment & (alignment - 1))) return NULL;
    if (!n) n = 1;
    if (n > (size_t)PTRDIFF_MAX || alignment > (size_t)PTRDIFF_MAX - n) return NULL;
    size_t extra = alignment <= 16 ? 0 : alignment - 1;
    Block *b = malloc(sizeof *b);
    if (!b) return NULL;
    void *base = malloc(n + extra);
    if (!base) { free(b); return NULL; }
    uintptr_t mask = alignment - 1;
    void *p = (void *)(((uintptr_t)base + mask) & ~mask);
    *b = (Block){NULL, z, base, p, n, n + extra + sizeof *b};
    lock();
    Block **s = slot(p);
    b->next = *s;
    *s = b;
    ZoneStats *st = &((Owned *)z)->stats;
    ++st->blocks;
    st->used += n;
    st->allocated += b->reserved;
    if (st->peak < st->used) st->peak = st->used;
    unlock();
    return p;
}
static void *z_alloc(Zone *z, size_t n) { return z_aligned(z, 16, n); }
#ifndef _WIN32
// Normal libSystem allocations are 16-byte aligned. For stronger
// alignment, retain the base in the same registry as malloc_zone_memalign.
// free, realloc and malloc_size then operate on the correct block.
extern int *__error(void);
int scion_posix_memalign(void **out, size_t alignment, size_t n) {
    if (!out || alignment < sizeof(void *) || (alignment & (alignment - 1))) return 22;
    if (n > (size_t)PTRDIFF_MAX) return 12;
    void *p = alignment <= 16 ? malloc(n ? n : 1) : z_aligned(&normal.zone, alignment, n);
    if (!p) return 12;
    *out = p;
    return 0;
}
void *scion_aligned_alloc(size_t alignment, size_t n) {
    void *p = NULL;
    int err = scion_posix_memalign(&p,alignment,n);
    if (err) *__error() = err;
    return p;
}
void *scion_valloc(size_t n) { return scion_aligned_alloc(PAGE_SIZE_ARM64, n); }
#endif
static void *z_valloc(Zone *z, size_t n) { return z_aligned(z, PAGE_SIZE_ARM64, n); }
static void *z_calloc(Zone *z, size_t count, size_t n) {
    if (count && n > SIZE_MAX/count) return NULL;
    void *p = z_alloc(z, count * n);
    if (p) memset(p, 0, count * n);
    return p;
}
static void z_free(Zone *z, void *p) {
    if (!p) return;
    lock();
    Block **s = slot(p), *b = *s;
    if (b && b->owner == z) {
        *s = b->next;
        ZoneStats *st = &((Owned *)z)->stats;
        --st->blocks;
        st->used -= b->length;
        st->allocated -= b->reserved;
        unlock();
        free(b->base);
        free(b);
    } else {
        unlock();
        if (!b && z == &normal.zone) free(p);
    }
}
static void *z_realloc(Zone *z, void *p, size_t n) {
    if (!p) return z_alloc(z, n);
    size_t old = z_size(z, p);
    if (!old) return z == &normal.zone ? realloc(p, n) : NULL;
    void *q = z_alloc(z, n);
    if (q) { memcpy(q, p, n < old ? n : old); z_free(z, p); }
    return q;
}
static void z_free_size(Zone *z, void *p, size_t n) { (void)n; z_free(z, p); }
static void stats(Zone *z, ZoneStats *s) { lock(); *s = ((Owned *)z)->stats; unlock(); }
static size_t good_size(Zone *z, size_t n) { (void)z; return n > SIZE_MAX - 15 ? n : (n + 15) & ~(size_t)15; }
static unsigned check(Zone *z) {
    lock();
    unsigned count = 0;
    size_t bytes = 0;
    for (unsigned i = 0; i < HASH_SIZE; ++i)
        for (Block *b = blocks[i]; b; b = b->next)
            if (b->owner == z) { ++count; bytes += b->length; }
    int ok = count == ((Owned *)z)->stats.blocks && bytes == ((Owned *)z)->stats.used;
    unlock();
    return ok;
}
static void force_lock(Zone *z) { (void)z; lock(); }
static void force_unlock(Zone *z) { (void)z; unlock(); }
static unsigned locked(Zone *z) { (void)z; return __atomic_load_n(&held, __ATOMIC_RELAXED); }
static ZoneIntrospection introspection = {
    .good_size = good_size, .check = check, .statistics = stats,
    .force_lock = force_lock, .force_unlock = force_unlock, .zone_locked = locked,
};
static void destroy(Zone *z) {
    if (z == &normal.zone || z == &purgeable.zone) return;
    malloc_zone_unregister(z);
    Block *unused = NULL;
    lock();
    for (unsigned i = 0; i < HASH_SIZE; ++i) {
        Block **s = &blocks[i];
        while (*s) {
            Block *b = *s;
            if (b->owner == z) { *s = b->next; b->next = unused; unused = b; }
            else s = &b->next;
        }
    }
    unlock();
    while (unused) { Block *b = unused; unused = b->next; free(b->base); free(b); }
    free(((Owned *)z)->label);
    free(z);
}
#define ZONE_INIT(label) { .size = z_size, .malloc = z_alloc, .calloc = z_calloc, \
    .valloc = z_valloc, .free = z_free, .realloc = z_realloc, .destroy = destroy, \
    .name = (label), .introspect = &introspection, .version = 6, .memalign = z_aligned, \
    .free_definite_size = z_free_size }
static Owned normal = {.zone = ZONE_INIT("DefaultMallocZone")};
static Owned purgeable = {.zone = ZONE_INIT("DefaultPurgeableMallocZone")};
Zone *malloc_create_zone(size_t start, unsigned flags) {
    /* No up-front reserve or alternate VM policy. */
    (void)flags;
    if (start > (size_t)PTRDIFF_MAX) return NULL;
    Owned *v = malloc(sizeof *v);
    if (!v) return NULL;
    *v = (Owned){.zone = ZONE_INIT(NULL)};
    if (!add_zone(&v->zone)) { free(v); return NULL; }
    return &v->zone;
}
void malloc_destroy_zone(Zone *z) {
    if (z && z != &normal.zone && z != &purgeable.zone) {
        malloc_zone_unregister(z);
        if (z->destroy) z->destroy(z);
    }
}
void malloc_set_zone_name(Zone *z, const char *name) {
    if (!z || z->name == name) return;
    if (z->destroy != destroy) { z->name = name; return; }
    char *copy = NULL;
    if (name) {
        size_t n = strlen(name) + 1;
        copy = malloc(n);
        if (!copy) return;
        memcpy(copy, name, n);
    }
    lock();
    char *old = ((Owned *)z)->label;
    ((Owned *)z)->label = copy;
    z->name = copy;
    unlock();
    free(old);
}
const char *malloc_get_zone_name(Zone *z) { return z ? z->name : NULL; }
void *malloc_zone_malloc(Zone *z, size_t n) { return z && z->malloc ? z->malloc(z, n) : NULL; }
void *malloc_zone_calloc(Zone *z, size_t a, size_t b) { return z && z->calloc ? z->calloc(z, a, b) : NULL; }
void *malloc_zone_valloc(Zone *z, size_t n) { return z && z->valloc ? z->valloc(z, n) : NULL; }
void *malloc_zone_memalign(Zone *z, size_t a, size_t n) {
    return z && z->version >= 5 && z->memalign ? z->memalign(z, a, n) : NULL;
}
void *malloc_zone_realloc(Zone *z, void *p, size_t n) { return z && z->realloc ? z->realloc(z, p, n) : NULL; }
void malloc_zone_free(Zone *z, void *p) { if (z && z->free && p) z->free(z, p); }
void malloc_zone_statistics(Zone *z, ZoneStats *s) {
    if (!s) return;
    *s = (ZoneStats){0};
    if (z && z->introspect && z->introspect->statistics) z->introspect->statistics(z, s);
}
