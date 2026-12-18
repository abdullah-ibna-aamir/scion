/* ARM64 macOS malloc zone ABI, public fields through version 10.
 * See the public malloc/malloc.h published by apple-oss-distributions/libmalloc.
 * No Apple SDK needed. All pointers below point into guest address space. */
#ifndef SCION_ARM64_ZONES_H
#define SCION_ARM64_ZONES_H
#include <stddef.h>
#include <stdint.h>

typedef struct Zone Zone;
typedef struct ZoneStats {
    unsigned blocks;
    size_t used, peak, allocated;
} ZoneStats;
typedef struct ZoneIntrospection {
    int (*enumerator)(uint32_t, void *, unsigned, uintptr_t, void *, void *);
    size_t (*good_size)(Zone *, size_t);
    unsigned (*check)(Zone *);
    void (*print)(Zone *, unsigned);
    void (*log)(Zone *, void *);
    void (*force_lock)(Zone *), (*force_unlock)(Zone *);
    void (*statistics)(Zone *, ZoneStats *);
    unsigned (*zone_locked)(Zone *);
    void *discharge[4];
    void (*reinit_lock)(Zone *);
} ZoneIntrospection;
struct Zone {
    void *reserved[2];
    size_t (*size)(Zone *, const void *);
    void *(*malloc)(Zone *, size_t);
    void *(*calloc)(Zone *, size_t, size_t);
    void *(*valloc)(Zone *, size_t);
    void (*free)(Zone *, void *);
    void *(*realloc)(Zone *, void *, size_t);
    void (*destroy)(Zone *);
    const char *name;
    unsigned (*batch_malloc)(Zone *, size_t, void **, unsigned);
    void (*batch_free)(Zone *, void **, unsigned);
    ZoneIntrospection *introspect;
    unsigned version;
    void *(*memalign)(Zone *, size_t, size_t);
    void (*free_definite_size)(Zone *, void *, size_t);
    size_t (*pressure_relief)(Zone *, size_t);
    unsigned (*claimed_address)(Zone *, void *);
};
_Static_assert(offsetof(Zone, size) == 0x10, "zone size callback");
_Static_assert(offsetof(Zone, name) == 0x48, "zone name");
_Static_assert(offsetof(Zone, version) == 0x68, "zone ABI version");
_Static_assert(offsetof(Zone, memalign) == 0x70, "zone memalign callback");
_Static_assert(offsetof(Zone, claimed_address) == 0x88, "zone address callback");

extern uint32_t mach_task_self_;
extern unsigned malloc_num_zones;
extern Zone **malloc_zones;
Zone *malloc_default_zone(void);
Zone *malloc_default_purgeable_zone(void);
Zone *malloc_zone_from_ptr(const void *);
size_t scion_zone_size(const void *);
Zone *scion_zone_owner(const void *);
int malloc_get_all_zones(uint32_t, void *, uintptr_t **, unsigned *);
void malloc_zone_register(Zone *);
void malloc_zone_unregister(Zone *);
Zone *malloc_create_zone(size_t, unsigned);
void malloc_destroy_zone(Zone *);
void malloc_set_zone_name(Zone *, const char *);
const char *malloc_get_zone_name(Zone *);
void *malloc_zone_malloc(Zone *, size_t);
void *malloc_zone_calloc(Zone *, size_t, size_t);
void *malloc_zone_valloc(Zone *, size_t);
void *malloc_zone_memalign(Zone *, size_t, size_t);
void *malloc_zone_realloc(Zone *, void *, size_t);
void malloc_zone_free(Zone *, void *);
void malloc_zone_statistics(Zone *, ZoneStats *);
#endif
