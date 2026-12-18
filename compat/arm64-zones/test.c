/* Build twice, once as native Windows ARM64 and once as a Darwin ARM64 guest. */
#include "zones.h"
extern int puts(const char *);
extern int strcmp(const char *, const char *);
extern void *malloc(size_t);
extern void free(void *);
#ifdef _WIN32
uint32_t mach_task_self_ = 0x203;
#else
extern void *realloc(void *, size_t);
extern size_t malloc_size(const void *);
extern int posix_memalign(void **,size_t,size_t);
extern void *aligned_alloc(size_t,size_t), *valloc(size_t);
#endif
#define CHECK(expr) do { if (!(expr)) { puts("FAIL " #expr); return __LINE__; } } while (0)

/* A one-block allocator deliberately reports a smaller logical size than
 * the backing storage so a raw heap size lookup cannot pass by accident. */
enum { CAPACITY = 512 };
static Zone custom;
static void *block;
static size_t used;
static unsigned probes, resizes, releases;

static void *custom_alloc(Zone *z, size_t n) {
    if (z != &custom || block || !n || n > CAPACITY) return NULL;
    block = malloc(CAPACITY);
    if (block) used = n;
    return block;
}

static size_t custom_size(Zone *z, const void *p) {
    if (z != &custom || !block || block != p) return 0;
    ++probes;
    /* The callback must be allowed to reenter the zone registry. */
    return malloc_default_zone() ? used : 0;
}

static void *custom_resize(Zone *z, void *p, size_t n) {
    if (z != &custom || !block || block != p) return NULL;
    ++resizes;
    if (!n || n > CAPACITY) return NULL;
    used = n;
    return p;
}

static void custom_free(Zone *z, void *p) {
    if (z != &custom || !block || block != p) return;
    ++releases;
    block = NULL;
    used = 0;
    free(p); /* The backing allocation now belongs to the ordinary heap. */
}

static int check_registered_zone(Zone *system) {
    custom = (Zone){.name = "Callback test", .malloc = custom_alloc,
                    .size = custom_size, .realloc = custom_resize, .free = custom_free};
    malloc_zone_register(&custom);
    unsigned char *p = malloc_zone_malloc(&custom, 37);
    CHECK(p && block == p);
    p[36] = 0xab;
    CHECK(scion_zone_size(NULL) == 0 && scion_zone_owner(NULL) == NULL);
    CHECK(!scion_zone_size(p + 1) && !scion_zone_owner(p + 1));
    CHECK(scion_zone_size(p) == 37 && scion_zone_owner(p) == &custom);
    CHECK(malloc_zone_from_ptr(p) == &custom && probes >= 3);
    malloc_zone_unregister(&custom);
    CHECK(scion_zone_size(p) == 0 && !scion_zone_owner(p));
    CHECK(malloc_zone_from_ptr(p) == system);
#ifndef _WIN32
    CHECK(malloc_size(p) == CAPACITY);
#endif
    malloc_zone_register(&custom);
#ifdef _WIN32
    CHECK(!malloc_zone_realloc(&custom, p, CAPACITY + 1));
    CHECK(resizes == 1 && used == 37 && p[36] == 0xab);
    p = malloc_zone_realloc(&custom, p, 129);
#else
    /* These are libSystem imports. The ARM64 host must route them back to
     * the registered owner, including its failing realloc implementation. */
    CHECK(malloc_size(p) == 37);
    CHECK(!realloc(p, CAPACITY + 1));
    CHECK(resizes == 1 && malloc_size(p) == 37 && p[36] == 0xab);
    p = realloc(p, 129);
#endif
    CHECK(p && resizes == 2 && p[36] == 0xab);
    CHECK(scion_zone_owner(p) == &custom && scion_zone_size(p) == 129);
#ifdef _WIN32
    malloc_zone_free(&custom, p);
#else
    CHECK(malloc_size(p) == 129);
    free(p);
#endif
    CHECK(releases == 1 && !block && !used);
    malloc_zone_unregister(&custom);
    return 0;
}

int main(void) {
#ifndef _WIN32
    void *aligned = (void *)1;
    CHECK(posix_memalign(&aligned, 23, 128) == 22 && aligned == (void *)1);
    for (size_t a = 32; a <= 65536; a *= 2) {
        CHECK(!posix_memalign(&aligned, a, 97));
        CHECK(aligned && !((uintptr_t)aligned & (a - 1)) && malloc_size(aligned) == 97);
        ((unsigned char *)aligned)[96] = 0x6b;
        aligned = realloc(aligned, 4096);
        CHECK(aligned && ((unsigned char *)aligned)[96] == 0x6b);
        free(aligned);
        aligned = aligned_alloc(a, a);
        CHECK(aligned && !((uintptr_t)aligned & (a - 1)));
        free(aligned);
    }
    aligned = valloc(37);
    CHECK(aligned && !((uintptr_t)aligned & 16383));
    free(aligned);
#endif
    Zone *system = malloc_default_zone();
    Zone *purge = malloc_default_purgeable_zone();
    uintptr_t *list = NULL;
    unsigned count = 0;
    CHECK(system && system != purge && system->size && system->name && purge);
    CHECK(malloc_get_all_zones(mach_task_self_, NULL, &list, &count) == 0);
    CHECK(count == 2 && (Zone *)list[0] == system && (Zone *)list[1] == purge);
    CHECK(malloc_get_all_zones(mach_task_self_ + 1, NULL, &list, &count) != 0);
    CHECK(!list && count == 0);
    /* Same slot promotion as Chromium's delegating zone initialization. */
    Zone delegate = {.name = "Temporary delegate"};
    malloc_zone_register(&delegate);
    malloc_zone_register(&delegate);
    malloc_zone_unregister(system);
    malloc_zone_register(system);
    malloc_zone_unregister(purge);
    malloc_zone_register(purge);
    CHECK(malloc_get_all_zones(mach_task_self_, NULL, &list, &count) == 0);
    CHECK(count == 3 && (Zone *)list[0] == &delegate && (Zone *)list[1] == system);
    CHECK(malloc_default_zone() == &delegate);
    malloc_zone_unregister(&delegate);
    malloc_zone_unregister(purge);
    malloc_zone_register(purge);
    CHECK(malloc_default_zone() == system);
    int status = check_registered_zone(system);
    if (status) return status;

    Zone *test = malloc_create_zone(4096, 0);
    CHECK(test != NULL);
    char name[] = "Private test zone";
    malloc_set_zone_name(test, name);
    name[0] = 'X';
    CHECK(strcmp(malloc_get_zone_name(test), "Private test zone") == 0);
    unsigned char *a = malloc_zone_calloc(test, 4, 31);
    CHECK(a && a[0] == 0 && a[123] == 0 && test->size(test, a) == 124);
    CHECK(test->size(test, (void *)(uintptr_t)17) == 0);
    CHECK(system->size(system, a) == 0);
    CHECK(malloc_zone_from_ptr(a) == test);
    a[123] = 51;
    a = malloc_zone_realloc(test, a, 4097);
    CHECK(a && a[123] == 51);
    CHECK(!malloc_zone_memalign(test, 3, 15));
    CHECK(!malloc_zone_calloc(test, SIZE_MAX, 2));
    void *b = malloc_zone_memalign(test, 512, 5);
    void *c = malloc_zone_valloc(test, 6);
    CHECK(b && ((uintptr_t)b & 511) == 0);
    CHECK(c && ((uintptr_t)c & 16383) == 0);
    ZoneStats st;
    malloc_zone_statistics(test, &st);
    CHECK(st.blocks == 3 && st.used == 4108 && test->introspect->check(test));
    malloc_zone_free(test, b);
    malloc_zone_free(test, c);
    malloc_zone_free(test, a);
    malloc_zone_statistics(test, &st);
    /* realloc had both the old and new allocations alive during the copy. */
    CHECK(!st.blocks && !st.used && !st.allocated && st.peak == 4097 + 124);
#ifndef _WIN32
    /* Plain libSystem realloc/free must also update tracked zone records. */
    unsigned char *tracked = malloc_zone_memalign(test, 256, 23);
    CHECK(tracked && malloc_size(tracked) == 23 && scion_zone_owner(tracked) == test);
    tracked[22] = 42;
    tracked = realloc(tracked, 91);
    CHECK(tracked && tracked[22] == 42 && malloc_size(tracked) == 91);
    CHECK(scion_zone_owner(tracked) == test && malloc_zone_from_ptr(tracked) == test);
    malloc_zone_statistics(test, &st);
    CHECK(st.blocks == 1 && st.used == 91);
    free(tracked);
    malloc_zone_statistics(test, &st);
    CHECK(!st.blocks && !st.used && !st.allocated && test->introspect->check(test));
    puts("PASS ARM64 guest malloc_size, realloc and free owner dispatch");
#endif
    CHECK(malloc_zone_malloc(test, 33));
    malloc_destroy_zone(test);
    CHECK(malloc_get_all_zones(mach_task_self_, NULL, &list, &count) == 0 && count == 2);
    puts("PASS ARM64 malloc zones: registry, slot promotion, callbacks, statistics, cleanup");
    return 0;
}
