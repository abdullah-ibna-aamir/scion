/* collections.m — scion Foundation: NSArray, NSDictionary, NSSet, NSEnumerator, NSNull, NSValue/NSNumber, NSData. MRC. */
#import "internal.h"
#include "arraysorted.h"
#include "arrayselect.h"
#include "datasearch.h"
#include "datacontent.h"
#include "orderedmove.h"

static void range_check(NSUInteger i, NSUInteger n, const char *what) {
    if (i >= n) { char b[160]; snprintf(b, sizeof b, "*** %s: index %lu beyond bounds [0 .. %ld]", what, (unsigned long)i, (long)n - 1); mw_raise("NSRangeException", b); }
}

static void mw_array_batch_range(NSRange r, NSUInteger n) {
    if (r.location > n || r.length > n - r.location)
        mw_raise("NSRangeException", "array range out of bounds");
}

/* ================================================================ enumerators */
@interface __NSArrayEnumerator : NSEnumerator { NSArray *_a; NSUInteger _i; BOOL _rev; } - (id)initWithArray:(NSArray *)a reverse:(BOOL)r; @end
@implementation NSEnumerator
- (id)nextObject { return nil; }
- (NSArray *)allObjects { NSMutableArray *a = [NSMutableArray array]; id o; while ((o = [self nextObject])) [a addObject:o]; return a; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n {
    s->mutationsPtr = &s->extra[0];
    id o = [self nextObject]; if (!o) return 0;
    b[0] = o; s->itemsPtr = b; return 1;
}
@end
@implementation __NSArrayEnumerator
- (id)initWithArray:(NSArray *)a reverse:(BOOL)r { _a = [a retain]; _rev = r; _i = r ? [a count] : 0; return self; }
- (void)dealloc { [_a release]; [super dealloc]; }
- (id)nextObject { if (_rev) return _i ? [_a objectAtIndex:--_i] : nil; return _i < [_a count] ? [_a objectAtIndex:_i++] : nil; }
@end

/* ================================================================ NSArray (concrete, immutable) */
@implementation NSArray { @protected id *_o; NSUInteger _n, _cap; unsigned long _mut; }
+ (instancetype)array { return [[[self alloc] initWithObjects:0 count:0] autorelease]; }
+ (instancetype)arrayWithObject:(id)o { return [[[self alloc] initWithObjects:&o count:1] autorelease]; }
+ (instancetype)arrayWithObjects:(const id [])objs count:(NSUInteger)n { return [[[self alloc] initWithObjects:objs count:n] autorelease]; }
+ (instancetype)arrayWithArray:(NSArray *)a { return [[[self alloc] initWithArray:a] autorelease]; }
+ (instancetype)arrayWithObjects:(id)first, ... {
    va_list ap; va_start(ap, first); NSUInteger n = 0, cap = 8; id *v = malloc(cap * sizeof(id));
    for (id o = first; o; o = va_arg(ap, id)) { if (n == cap) v = realloc(v, (cap *= 2) * sizeof(id)); v[n++] = o; }
    va_end(ap);
    id r = [[[self alloc] initWithObjects:v count:n] autorelease]; free(v); return r;
}
- (instancetype)initWithObjects:(id)first, ... {
    va_list ap; va_start(ap, first); NSUInteger n = 0, cap = 8; id *v = malloc(cap * sizeof(id));
    for (id o = first; o; o = va_arg(ap, id)) { if (n == cap) v = realloc(v, (cap *= 2) * sizeof(id)); v[n++] = o; }
    va_end(ap);
    id r = [self initWithObjects:v count:n]; free(v); return r;
}
- (instancetype)init { return [self initWithObjects:0 count:0]; }
- (instancetype)initWithObjects:(const id [])objs count:(NSUInteger)n {
    _cap = n ? n : 4; _o = malloc(_cap * sizeof(id)); _n = n;
    for (NSUInteger i = 0; i < n; i++) {
        if (!objs[i]) { char b[96]; snprintf(b, sizeof b, "*** -[NSArray initWithObjects:count:]: attempt to insert nil object from objects[%lu]", (unsigned long)i); mw_raise("NSInvalidArgumentException", b); }
        _o[i] = [objs[i] retain];
    }
    return self;
}
- (instancetype)initWithArray:(NSArray *)a { NSUInteger n = [a count]; id *v = malloc((n + 1) * sizeof(id)); for (NSUInteger i = 0; i < n; i++) v[i] = [a objectAtIndex:i]; id r = [self initWithObjects:v count:n]; free(v); return r; }
- (instancetype)initWithArray:(NSArray *)a copyItems:(BOOL)c {
    if (!c) return [self initWithArray:a];
    NSUInteger n = [a count];
    NSMutableArray *copies = [NSMutableArray arrayWithCapacity:n];
    for (NSUInteger i = 0; i < n; ++i) {
        // Copy each position once, including repeated references. The
        // designated initializer retains each result and preserves self's class.
        id object = [a objectAtIndex:i];
        [copies addObject:[[object copyWithZone:0] autorelease]];
    }
    return [self initWithArray:copies];
}
- (void)dealloc { for (NSUInteger i = 0; i < _n; i++) [_o[i] release]; free(_o); [super dealloc]; }
- (NSUInteger)count { return _n; }
- (id)objectAtIndex:(NSUInteger)i { range_check(i, _n, "-[NSArray objectAtIndex:]"); return _o[i]; }
- (id)objectAtIndexedSubscript:(NSUInteger)i { return [self objectAtIndex:i]; }
/* everything below count and objectAtIndex: works through them: subclasses (Swift's bridged arrays) override only those */
#define N [self count]
#define AT(i) [self objectAtIndex:(i)]
- (id)firstObject { return N ? AT(0) : nil; }
- (id)lastObject { NSUInteger n = N; return n ? AT(n - 1) : nil; }
- (NSUInteger)indexOfObject:(id)o { NSUInteger n = N; for (NSUInteger i = 0; i < n; i++) { id e = AT(i); if (e == o || [e isEqual:o]) return i; } return NSNotFound; }
- (NSUInteger)indexOfObjectIdenticalTo:(id)o { NSUInteger n = N; for (NSUInteger i = 0; i < n; i++) if (AT(i) == o) return i; return NSNotFound; }
- (NSUInteger)indexOfObjectIdenticalTo:(id)o inRange:(NSRange)r {
    mw_array_batch_range(r, [self count]);
    for (NSUInteger j = 0; j < r.length; ++j)
        if ([self objectAtIndex:r.location+j] == o) return r.location+j;
    return NSNotFound;
}
- (BOOL)containsObject:(id)o { return [self indexOfObject:o] != NSNotFound; }
- (id)firstObjectCommonWithArray:(NSArray *)otherArray {
    NSUInteger n = [self count], m = [otherArray count];
    for (NSUInteger i = 0; i < n; ++i) {
        id candidate = [self objectAtIndex:i];
        for (NSUInteger j = 0; j < m; ++j) {
            id other = [otherArray objectAtIndex:j];
            // Return the receiver's actual object in receiver ordering.
            if (candidate == other || [candidate isEqual:other]) return candidate;
        }
    }
    return nil;
}
- (NSArray *)objectsAtIndexes:(NSIndexSet *)indexes {
    if (!indexes)
        mw_raise("NSRangeException", "objectsAtIndexes: nil index set");
    NSUInteger selected = [indexes count], n = [self count];
    if (selected && [indexes lastIndex] >= n)
        mw_raise("NSRangeException", "objectsAtIndexes: index outside array bounds");
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:selected];
    for (NSUInteger i = [indexes firstIndex]; i != NSNotFound;
         i = [indexes indexGreaterThanIndex:i])
        [result addObject:[self objectAtIndex:i]];
    return [NSArray arrayWithArray:result];
}
- (NSUInteger)indexOfObject:(id)anObject inRange:(NSRange)range {
    NSUInteger n = [self count];
    if (range.location > n || range.length > n - range.location)
        mw_raise("NSRangeException", "indexOfObject:inRange: range out of bounds");
    NSUInteger end = range.location + range.length;
    for (NSUInteger i = range.location; i < end; ++i) {
        id element = [self objectAtIndex:i];
        // The public contract compares by messaging the search object.
        if (anObject == element || [anObject isEqual:element]) return i;
    }
    return NSNotFound;
}
typedef struct { NSArray *array; id key; NSComparator cmp; } MWSortedArray;
static int array_compare_at(const void *context, size_t i) {
    const MWSortedArray *s = context;
    NSComparisonResult order = s->cmp([s->array objectAtIndex:i], s->key);
    return (order > 0) - (order < 0);
}
- (NSUInteger)indexOfObject:(id)obj inSortedRange:(NSRange)r options:(NSBinarySearchingOptions)opts usingComparator:(NSComparator)cmp {
    if (!obj || !cmp || ((opts & NSBinarySearchingFirstEqual) && (opts & NSBinarySearchingLastEqual))) {
        mw_raise("NSInvalidArgumentException", "NSArray binary search requires an object, comparator and compatible options");
        return NSNotFound;
    }
    NSUInteger n = [self count];
    if (r.location > n || r.length > n - r.location) {
        mw_raise("NSRangeException", "NSArray binary search range out of bounds");
        return NSNotFound;
    }
    MWSortedArray source = {self, obj, cmp};
    size_t result = mw_array_sorted_search(&source, array_compare_at, r.location, r.length,
        (opts & NSBinarySearchingLastEqual) != 0, (opts & NSBinarySearchingInsertionIndex) != 0);
    return result == MW_ARRAY_NO_INDEX ? NSNotFound : result;
}
- (NSArray *)pathsMatchingExtensions:(NSArray *)filterTypes {
    NSMutableArray *result = [NSMutableArray array];
    for (NSUInteger i = 0, n = [self count]; i < n; ++i) {
        NSString *path = [self objectAtIndex:i];
        if (![path isKindOfClass:[NSString class]]) {
            mw_raise("NSInvalidArgumentException", "pathsMatchingExtensions: requires pathname strings");
            return nil;
        }
        NSString *extension = [path pathExtension];
        if ([extension length] && [filterTypes containsObject:extension]) [result addObject:path];
    }
    return [NSArray arrayWithArray:result];
}
- (NSArray *)arrayByAddingObject:(id)o { NSMutableArray *m = [[self mutableCopy] autorelease]; [m addObject:o]; return [NSArray arrayWithArray:m]; }
- (NSArray *)arrayByAddingObjectsFromArray:(NSArray *)a { NSMutableArray *m = [[self mutableCopy] autorelease]; [m addObjectsFromArray:a]; return [NSArray arrayWithArray:m]; }
- (NSString *)componentsJoinedByString:(NSString *)sep {
    NSMutableString *s = [NSMutableString string];
    NSUInteger n = N; for (NSUInteger i = 0; i < n; i++) { if (i) [s appendString:sep]; [s appendString:[AT(i) description]]; }
    return [NSString stringWithString:s];
}
- (NSArray *)subarrayWithRange:(NSRange)r {
    if (NSMaxRange(r) > N) mw_raise("NSRangeException", "subarrayWithRange: range out of bounds");
    id *v = malloc((r.length + 1) * sizeof(id)); [self getObjects:v range:r]; NSArray *a = [NSArray arrayWithObjects:v count:r.length]; free(v); return a;
}
- (void)getObjects:(id *)b range:(NSRange)r { if ([self class] == [NSArray class] || [self class] == [NSMutableArray class]) memcpy(b, _o + r.location, r.length * sizeof(id)); else for (NSUInteger i = 0; i < r.length; i++) b[i] = AT(r.location + i); }
typedef struct {
    NSArray *array; NSIndexSet *indexes;
    BOOL (^predicate)(id, NSUInteger, BOOL *);
    NSMutableIndexSet *matches;
} MWArraySelection;
static size_t array_selection_pick(void *context, size_t candidate, bool reverse) {
    MWArraySelection *s = context;
    NSUInteger i = reverse ? [s->indexes indexLessThanOrEqualToIndex:candidate]
                           : [s->indexes indexGreaterThanOrEqualToIndex:candidate];
    return i == NSNotFound ? MW_ARRAY_SELECT_DONE : i;
}
static MWArrayDecision array_selection_evaluate(void *context, size_t i) {
    MWArraySelection *s = context;
    BOOL stop = NO;
    BOOL match = s->predicate([s->array objectAtIndex:i], i, &stop);
    return (MWArrayDecision){match != NO, stop != NO};
}
static void array_selection_collect(void *context, size_t i) {
    MWArraySelection *s = context;
    [s->matches addIndex:i];
}
static NSUInteger array_select(NSArray *array, NSIndexSet *indexes, BOOL requireIndexes,
                               NSEnumerationOptions options, BOOL (^predicate)(id, NSUInteger, BOOL *),
                               NSMutableIndexSet *matches, BOOL firstOnly) {
    if (!predicate || (requireIndexes && !indexes)) {
        mw_raise("NSInvalidArgumentException", "NSArray indexed enumeration requires a block and index set");
        return NSNotFound;
    }
    NSUInteger n = [array count];
    if (indexes) {
        NSUInteger last = [indexes lastIndex];
        if (last != NSNotFound && last >= n) {
            mw_raise("NSRangeException", "NSArray indexed enumeration index out of bounds");
            return NSNotFound;
        }
    }
    MWArraySelection context = {array, indexes, predicate, matches};
    /* Concurrent enumeration is an advisory performance hint. This
     * implementation invokes blocks synchronously, preserving stop semantics. */
    size_t result = mw_array_select(&context, n, (options & NSEnumerationReverse) != 0,
        firstOnly, indexes ? array_selection_pick : NULL, array_selection_evaluate,
        matches ? array_selection_collect : NULL);
    return result == MW_ARRAY_SELECT_DONE ? NSNotFound : result;
}
static void array_enumerate(NSArray *array, NSIndexSet *indexes, BOOL requireIndexes,
                            NSEnumerationOptions options, void (^block)(id, NSUInteger, BOOL *)) {
    if (!block) {
        mw_raise("NSInvalidArgumentException", "NSArray enumeration requires a block");
        return;
    }
    array_select(array, indexes, requireIndexes, options, ^BOOL(id obj, NSUInteger i, BOOL *stop) {
        block(obj, i, stop); return NO;
    }, nil, NO);
}
- (void)enumerateObjectsUsingBlock:(void (^)(id, NSUInteger, BOOL *))b {
    array_enumerate(self, nil, NO, 0, b);
}
- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)opt usingBlock:(void (^)(id, NSUInteger, BOOL *))b {
    array_enumerate(self, nil, NO, opt, b);
}
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)opt usingBlock:(void (^)(id, NSUInteger, BOOL *))b {
    array_enumerate(self, indexes, YES, opt, b);
}
- (NSUInteger)indexOfObjectPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))t {
    return array_select(self, nil, NO, 0, t, nil, YES);
}
- (NSUInteger)indexOfObjectWithOptions:(NSEnumerationOptions)opt passingTest:(BOOL (^)(id, NSUInteger, BOOL *))t {
    return array_select(self, nil, NO, opt, t, nil, YES);
}
- (NSUInteger)indexOfObjectAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)opt passingTest:(BOOL (^)(id, NSUInteger, BOOL *))t {
    return array_select(self, indexes, YES, opt, t, nil, YES);
}
static NSIndexSet *array_select_indexes(NSArray *a, NSIndexSet *indexes, BOOL requireIndexes,
                                        NSEnumerationOptions opt, BOOL (^t)(id, NSUInteger, BOOL *)) {
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    array_select(a, indexes, requireIndexes, opt, t, result, NO);
    return [[result copy] autorelease];
}
- (NSIndexSet *)indexesOfObjectsPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))t {
    return array_select_indexes(self, nil, NO, 0, t);
}
- (NSIndexSet *)indexesOfObjectsWithOptions:(NSEnumerationOptions)opt passingTest:(BOOL (^)(id, NSUInteger, BOOL *))t {
    return array_select_indexes(self, nil, NO, opt, t);
}
- (NSIndexSet *)indexesOfObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)opt passingTest:(BOOL (^)(id, NSUInteger, BOOL *))t {
    return array_select_indexes(self, indexes, YES, opt, t);
}
static void merge_sort(id *v, NSUInteger n, NSComparisonResult (^cmp)(id, id)) { /* stable */
    if (n < 2) return;
    NSUInteger h = n / 2; merge_sort(v, h, cmp); merge_sort(v + h, n - h, cmp);
    id *t = malloc(n * sizeof(id)); NSUInteger i = 0, j = h, k = 0;
    while (i < h && j < n) t[k++] = cmp(v[j], v[i]) == NSOrderedAscending ? v[j++] : v[i++];
    while (i < h) t[k++] = v[i++];
    while (j < n) t[k++] = v[j++];
    memcpy(v, t, n * sizeof(id)); free(t);
}
- (NSArray *)sortedArrayUsingComparator:(NSComparator)c { NSMutableArray *m = [[self mutableCopy] autorelease]; [m sortUsingComparator:c]; return [NSArray arrayWithArray:m]; }
- (NSArray *)sortedArrayUsingSelector:(SEL)s { return [self sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { return ((NSComparisonResult (*)(id, SEL, id))objc_msgSend)(a, s, b); }]; }
- (NSArray *)sortedArrayUsingFunction:(NSInteger (*)(id, id, void *))f context:(void *)ctx { return [self sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { return (NSComparisonResult)f(a, b, ctx); }]; }
- (NSEnumerator *)objectEnumerator { return [[[__NSArrayEnumerator alloc] initWithArray:self reverse:NO] autorelease]; }
- (NSEnumerator *)reverseObjectEnumerator { return [[[__NSArrayEnumerator alloc] initWithArray:self reverse:YES] autorelease]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n {
    if ([self class] != [NSArray class] && [self class] != [NSMutableArray class]) { /* a subclass: through objectAtIndex: */
        NSUInteger total = N, k = 0; s->mutationsPtr = &s->extra[0]; s->itemsPtr = b;
        while (s->state < total && k < n) b[k++] = AT(s->state++);
        return k;
    }
    if (s->state) return 0;
    s->state = 1; s->itemsPtr = _o; s->mutationsPtr = &_mut;
    return _n;
}
- (BOOL)isEqualToArray:(NSArray *)a {
    NSUInteger n = N; if ([a count] != n) return NO;
    for (NSUInteger i = 0; i < n; i++) if (![AT(i) isEqual:[a objectAtIndex:i]]) return NO;
    return YES;
}
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSArray class]] && [self isEqualToArray:o]); }
- (NSUInteger)hash { return N; }
- (void)makeObjectsPerformSelector:(SEL)s { for (id o in [[self copy] autorelease]) objc_msgSend(o, s); }
- (void)makeObjectsPerformSelector:(SEL)s withObject:(id)a { for (id o in [[self copy] autorelease]) ((id (*)(id, SEL, id))objc_msgSend)(o, s, a); }
- (id)valueForKey:(NSString *)k { NSMutableArray *r = [NSMutableArray array]; for (id o in self) { id v = [o valueForKey:k]; [r addObject:v ? v : [NSNull null]]; } return r; }
- (NSArray *)filteredArrayUsingBlock:(BOOL (^)(id))f { NSMutableArray *r = [NSMutableArray array]; for (id o in self) if (f(o)) [r addObject:o]; return r; }
- (id)copyWithZone:(NSZone *)z { return [self isMemberOfClass:[NSArray class]] ? [self retain] : [[NSArray alloc] initWithArray:self]; }
- (id)mutableCopyWithZone:(NSZone *)z { return [[NSMutableArray alloc] initWithArray:self]; }
- (NSString *)descriptionWithIndent:(int)ind {
    NSMutableString *s = [NSMutableString stringWithString:@"(\n"];
    NSUInteger n = N;
    for (NSUInteger i = 0; i < n; i++) {
        for (int k = 0; k <= ind; k++) [s appendString:@"    "];
        id o = AT(i);
        [s appendString:[o respondsToSelector:@selector(descriptionWithIndent:)] ? [(id)o descriptionWithIndent:ind + 1] : [o description]];
        [s appendString:i + 1 < n ? @",\n" : @"\n"];
    }
    for (int k = 0; k < ind; k++) [s appendString:@"    "];
    [s appendString:@")"];
    return s;
}
- (NSString *)description { return [self descriptionWithIndent:0]; }
#undef N
#undef AT
@end

@implementation NSMutableArray
+ (instancetype)arrayWithCapacity:(NSUInteger)n { return [[[self alloc] initWithCapacity:n] autorelease]; }
- (instancetype)initWithCapacity:(NSUInteger)n { return [self initWithObjects:0 count:0]; }
- (void)_grow { if (_n == _cap) { _cap = _cap * 2 + 4; _o = realloc(_o, _cap * sizeof(id)); } }
- (void)insertObject:(id)o atIndex:(NSUInteger)i {
    if (!o) mw_raise("NSInvalidArgumentException", "*** -[NSMutableArray insertObject:atIndex:]: object cannot be nil");
    if (i > _n) range_check(i, _n + 1, "-[NSMutableArray insertObject:atIndex:]");
    [self _grow]; memmove(_o + i + 1, _o + i, (_n - i) * sizeof(id)); _o[i] = [o retain]; _n++; _mut++;
}
- (void)addObject:(id)o { [self insertObject:o atIndex:_n]; }
- (void)addObjectsFromArray:(NSArray *)a { for (id o in a) [self addObject:o]; }
- (void)removeObjectAtIndex:(NSUInteger)i { range_check(i, _n, "-[NSMutableArray removeObjectAtIndex:]"); id o = _o[i]; memmove(_o + i, _o + i + 1, (_n - i - 1) * sizeof(id)); _n--; _mut++; [o release]; }
- (void)removeLastObject { if (_n) [self removeObjectAtIndex:_n - 1]; }
- (void)removeAllObjects { while (_n) [self removeObjectAtIndex:_n - 1]; }
- (void)removeObjectsInRange:(NSRange)r { for (NSUInteger k = 0; k < r.length; k++) [self removeObjectAtIndex:r.location]; }
- (void)replaceObjectsInRange:(NSRange)r withObjectsFromArray:(NSArray *)a {
    a = [[a copy] autorelease]; /* a may be self */
    [self removeObjectsInRange:r];
    NSUInteger i = r.location; for (id o in a) [self insertObject:o atIndex:i++];
}
/* Batch position arguments refer to the post-insertion array at each step.
   Snapshot both sources and prevalidate before the first primitive mutation. */
- (void)insertObjects:(NSArray *)objects atIndexes:(NSIndexSet *)indexes {
    if (!objects || !indexes || [objects count] != [indexes count])
        mw_raise("NSInvalidArgumentException", "insertObjects:atIndexes: count mismatch or nil");
    NSArray *values = [NSArray arrayWithArray:objects];
    NSIndexSet *positions = [[indexes copy] autorelease];
    NSUInteger running = [self count];
    for (NSUInteger i = [positions firstIndex]; i != NSNotFound;
         i = [positions indexGreaterThanIndex:i]) {
        if (i > running || running == NSUIntegerMax)
            mw_raise("NSRangeException", "insertObjects:atIndexes: index outside insertion bounds");
        ++running;
    }
    NSUInteger j = 0;
    for (NSUInteger i = [positions firstIndex]; i != NSNotFound;
         i = [positions indexGreaterThanIndex:i])
        [self insertObject:[values objectAtIndex:j++] atIndex:i];
}
- (void)replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray *)objects {
    if (!indexes || !objects || [indexes count] != [objects count])
        mw_raise("NSInvalidArgumentException", "replaceObjectsAtIndexes:withObjects: count mismatch or nil");
    NSArray *values = [NSArray arrayWithArray:objects];
    NSIndexSet *positions = [[indexes copy] autorelease];
    if ([positions count] && [positions lastIndex] >= [self count])
        mw_raise("NSRangeException", "replaceObjectsAtIndexes:withObjects: index outside array bounds");
    NSUInteger j = 0;
    for (NSUInteger i = [positions firstIndex]; i != NSNotFound;
         i = [positions indexGreaterThanIndex:i])
        [self replaceObjectAtIndex:i withObject:[values objectAtIndex:j++]];
}
- (void)replaceObjectsInRange:(NSRange)r withObjectsFromArray:(NSArray *)source range:(NSRange)sr {
    if (!source) mw_raise("NSInvalidArgumentException", "replaceObjectsInRange: nil source");
    mw_array_batch_range(r, [self count]);
    mw_array_batch_range(sr, [source count]);
    NSArray *pieces = [source subarrayWithRange:sr];
    [self replaceObjectsInRange:r withObjectsFromArray:pieces];
}
- (void)removeObject:(id)o inRange:(NSRange)r {
    mw_array_batch_range(r, [self count]);
    id target = [[o retain] autorelease];
    for (NSUInteger j = r.length; j > 0; --j) {
        NSUInteger i = r.location+j-1;
        id item = [self objectAtIndex:i];
        if (item == target || [target isEqual:item]) [self removeObjectAtIndex:i];
    }
}
- (void)removeObjectIdenticalTo:(id)o inRange:(NSRange)r {
    mw_array_batch_range(r, [self count]);
    id target = [[o retain] autorelease];
    for (NSUInteger j = r.length; j > 0; --j) {
        NSUInteger i = r.location+j-1;
        if ([self objectAtIndex:i] == target) [self removeObjectAtIndex:i];
    }
}
- (void)removeObject:(id)o { for (NSUInteger i = _n; i--;) if (_o[i] == o || [_o[i] isEqual:o]) [self removeObjectAtIndex:i]; }
- (void)removeObjectIdenticalTo:(id)o { for (NSUInteger i = _n; i--;) if (_o[i] == o) [self removeObjectAtIndex:i]; }
- (void)removeObjectsInArray:(NSArray *)a { for (id o in a) [self removeObject:o]; }
- (void)replaceObjectAtIndex:(NSUInteger)i withObject:(id)o { range_check(i, _n, "-[NSMutableArray replaceObjectAtIndex:withObject:]"); [o retain]; [_o[i] release]; _o[i] = o; _mut++; }
- (void)setObject:(id)o atIndexedSubscript:(NSUInteger)i { if (i == _n) [self addObject:o]; else [self replaceObjectAtIndex:i withObject:o]; }
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b { range_check(a, _n, "exchange"); range_check(b, _n, "exchange"); id t = _o[a]; _o[a] = _o[b]; _o[b] = t; _mut++; }
- (void)sortUsingComparator:(NSComparator)c { merge_sort(_o, _n, c); _mut++; }
- (void)sortUsingSelector:(SEL)s { [self sortUsingComparator:^NSComparisonResult(id a, id b) { return ((NSComparisonResult (*)(id, SEL, id))objc_msgSend)(a, s, b); }]; }
- (void)setArray:(NSArray *)a { [self removeAllObjects]; [self addObjectsFromArray:a]; }
- (id)copyWithZone:(NSZone *)z { return [[NSArray alloc] initWithArray:self]; }
@end

/* ================================================================ hash table shared by NSDictionary and NSSet */
struct htab { id *k, *v; NSUInteger cap, n; };
static NSUInteger hslot(struct htab *t, id k) {
    NSUInteger h = [k hash] * 0x9E3779B97F4A7C15ull, m = t->cap - 1;
    for (NSUInteger i = h & m;; i = (i + 1) & m) if (!t->k[i] || t->k[i] == k || [t->k[i] isEqual:k]) return i;
}
static void hgrow(struct htab *t) {
    struct htab n = {calloc(t->cap ? t->cap * 2 : 8, sizeof(id)), calloc(t->cap ? t->cap * 2 : 8, sizeof(id)), t->cap ? t->cap * 2 : 8, t->n};
    for (NSUInteger i = 0; i < t->cap; i++) if (t->k[i]) { NSUInteger j = hslot(&n, t->k[i]); n.k[j] = t->k[i]; n.v[j] = t->v[i]; }
    free(t->k); free(t->v); *t = n;
}
static id hget(struct htab *t, id k) { if (!t->n || !k) return nil; NSUInteger i = hslot(t, k); return t->k[i] ? t->v[i] : nil; }
static void hput(struct htab *t, id k, id v) { /* takes ownership of retained k and v */
    if ((t->n + 1) * 2 > t->cap) hgrow(t);
    NSUInteger i = hslot(t, k);
    if (t->k[i]) { [t->k[i] release]; [t->v[i] release]; } else t->n++;
    t->k[i] = k; t->v[i] = v;
}
static void hdel(struct htab *t, id k) {
    if (!t->n || !k) return;
    NSUInteger i = hslot(t, k), m = t->cap - 1;
    if (!t->k[i]) return;
    [t->k[i] release]; [t->v[i] release]; t->k[i] = t->v[i] = nil; t->n--;
    for (NSUInteger j = (i + 1) & m; t->k[j]; j = (j + 1) & m) { /* re-insert the rest of the cluster */
        id kk = t->k[j], vv = t->v[j]; t->k[j] = t->v[j] = nil;
        NSUInteger s = hslot(t, kk); t->k[s] = kk; t->v[s] = vv;
    }
}
static void hfree(struct htab *t) { for (NSUInteger i = 0; i < t->cap; i++) if (t->k[i]) { [t->k[i] release]; [t->v[i] release]; } free(t->k); free(t->v); }

@interface __NSKeyEnumerator : NSEnumerator { id _d; id *_items; NSUInteger _n, _i; } - (id)initWithOwner:(id)d items:(id *)it count:(NSUInteger)n; @end
@implementation __NSKeyEnumerator
- (id)initWithOwner:(id)d items:(id *)it count:(NSUInteger)n { _d = [d retain]; _items = malloc((n + 1) * sizeof(id)); memcpy(_items, it, n * sizeof(id)); _n = n; return self; }
- (void)dealloc { [_d release]; free(_items); [super dealloc]; }
- (id)nextObject { return _i < _n ? _items[_i++] : nil; }
@end

/* ================================================================ NSDictionary */
@implementation NSDictionary { @protected struct htab _t; unsigned long _mut; }
+ (instancetype)dictionary { return [[[self alloc] init] autorelease]; }
+ (instancetype)dictionaryWithObject:(id)o forKey:(id)k { return [[[self alloc] initWithObjects:&o forKeys:&k count:1] autorelease]; }
+ (instancetype)dictionaryWithObjects:(const id [])o forKeys:(const id [])k count:(NSUInteger)n { return [[[self alloc] initWithObjects:o forKeys:k count:n] autorelease]; }
+ (instancetype)dictionaryWithDictionary:(NSDictionary *)d { return [[[self alloc] initWithDictionary:d] autorelease]; }
+ (instancetype)dictionaryWithObjects:(NSArray *)o forKeys:(NSArray *)k {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < [k count]; i++) [d setObject:[o objectAtIndex:i] forKey:[k objectAtIndex:i]];
    return [[[self alloc] initWithDictionary:d] autorelease];
}
+ (instancetype)dictionaryWithObjectsAndKeys:(id)first, ... {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    va_list ap; va_start(ap, first);
    for (id v = first; v; v = va_arg(ap, id)) { id k = va_arg(ap, id); [d setObject:v forKey:k]; }
    va_end(ap);
    return [[[self alloc] initWithDictionary:d] autorelease];
}
- (instancetype)init { return self; }
- (instancetype)initWithObjects:(const id [])o forKeys:(const id [])k count:(NSUInteger)n {
    for (NSUInteger i = 0; i < n; i++) {
        if (!o[i] || !k[i]) { char b[128]; snprintf(b, sizeof b, "*** -[NSDictionary initWithObjects:forKeys:count:]: attempt to insert nil %s from %s[%lu]", o[i] ? "key" : "object", o[i] ? "keys" : "objects", (unsigned long)i); mw_raise("NSInvalidArgumentException", b); }
        hput(&_t, [k[i] copyWithZone:0], [o[i] retain]);
    }
    return self;
}
- (instancetype)initWithObjects:(NSArray *)objects forKeys:(NSArray *)keys {
    NSUInteger n = [objects count];
    if (!objects || !keys || n != [keys count])
        mw_raise("NSInvalidArgumentException", "initWithObjects:forKeys: count mismatch or nil array");
    if (!n) return [self initWithObjects:NULL forKeys:NULL count:0];
    if (n > NSUIntegerMax / sizeof(id)) {
        mw_raise("NSMallocException", "dictionary pair buffers too large");
        return nil;
    }
    id *ov = malloc(n*sizeof(id)), *kv = malloc(n*sizeof(id));
    if (!ov || !kv) {
        free(ov); free(kv);
        mw_raise("NSMallocException", "dictionary pair buffers allocation failed");
        return nil;
    }
    @try {
        for (NSUInteger i = 0; i < n; ++i) {
            ov[i] = [objects objectAtIndex:i];
            kv[i] = [keys objectAtIndex:i];
        }
        // Use the existing designated initializer, preserving actual receiver type and key/value ownership.
        return [self initWithObjects:ov forKeys:kv count:n];
    } @finally {
        free(ov); free(kv);
    }
}
- (instancetype)initWithDictionary:(NSDictionary *)d { for (id k in d) hput(&_t, [k copyWithZone:0], [[d objectForKey:k] retain]); return self; }
- (instancetype)initWithDictionary:(NSDictionary *)d copyItems:(BOOL)c {
    if (!c) return [self initWithDictionary:d];
    // Dictionary keys retain their usual copy-on-insertion semantics.
    // Values are individually copied (not recursively deep-copied).
    NSArray *keys = [d allKeys];
    NSMutableArray *copies = [NSMutableArray arrayWithCapacity:[keys count]];
    for (NSUInteger i = 0, n = [keys count]; i < n; ++i) {
        id object = [d objectForKey:[keys objectAtIndex:i]];
        [copies addObject:[[object copyWithZone:0] autorelease]];
    }
    return [self initWithObjects:copies forKeys:keys];
}
- (void)dealloc { hfree(&_t); [super dealloc]; }
- (NSUInteger)count { return _t.n; }
- (id)objectForKey:(id)k { return hget(&_t, k); }
/* beyond count, objectForKey: and enumeration everything goes through them (Swift's bridged dictionaries subclass NSDictionary) */
- (id)objectForKeyedSubscript:(id)k { return [self objectForKey:k]; }
- (id)valueForKey:(NSString *)k { return [self objectForKey:k]; }
- (NSArray *)allKeys { NSMutableArray *a = [NSMutableArray array]; for (id k in self) [a addObject:k]; return a; }
- (NSArray *)allValues { NSMutableArray *a = [NSMutableArray array]; for (id k in self) [a addObject:[self objectForKey:k]]; return a; }
- (NSArray *)keysSortedByValueUsingComparator:(NSComparator)c {
    return [[self allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { return c([self objectForKey:a], [self objectForKey:b]); }];
}
- (NSArray *)allKeysForObject:(id)o { NSMutableArray *a = [NSMutableArray array]; for (id k in self) if ([[self objectForKey:k] isEqual:o]) [a addObject:k]; return a; }
- (NSArray *)objectsForKeys:(NSArray *)keys notFoundMarker:(id)marker {
    NSUInteger n = [keys count];
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:n];
    for (NSUInteger i = 0; i < n; ++i) {
        id value = [self objectForKey:[keys objectAtIndex:i]];
        // NSNull is a real value; only absent values use the marker.
        [result addObject:value ?: marker];
    }
    return [NSArray arrayWithArray:result];
}
- (NSEnumerator *)keyEnumerator { NSArray *k = [self allKeys]; id *v = malloc(([k count] + 1) * sizeof(id)); [k getObjects:v range:NSMakeRange(0, [k count])]; id e = [[[__NSKeyEnumerator alloc] initWithOwner:k items:v count:[k count]] autorelease]; free(v); return e; }
- (NSEnumerator *)objectEnumerator { return [[self allValues] objectEnumerator]; }
- (void)enumerateKeysAndObjectsUsingBlock:(void (^)(id, id, BOOL *))b {
    if(!b){mw_raise("NSInvalidArgumentException","enumerateKeysAndObjectsUsingBlock: nil block");return;}
    NSArray *keys=[self allKeys];BOOL stop=NO;
    for(NSUInteger i=0;i<[keys count]&&!stop;i++) {
        id k=[keys objectAtIndex:i];
        b(k,[self objectForKey:k],&stop);
    }
}
- (void)enumerateKeysAndObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (NS_NOESCAPE ^)(id,id,BOOL *))block {
    if(!block){mw_raise("NSInvalidArgumentException","enumerateKeysAndObjectsWithOptions: nil block");return;}
    // NSDictionary has no defined key order; concurrent is an advisory hint.
    (void)options;
    [self enumerateKeysAndObjectsUsingBlock:block];
}
- (NSSet *)keysOfEntriesPassingTest:(BOOL (NS_NOESCAPE ^)(id,id,BOOL *))predicate {
    return [self keysOfEntriesWithOptions:0 passingTest:predicate];
}
- (NSSet *)keysOfEntriesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(id,id,BOOL *))predicate {
    if(!predicate){mw_raise("NSInvalidArgumentException","keysOfEntriesWithOptions: nil predicate");return nil;}
    NSMutableSet *result=[NSMutableSet set];
    [self enumerateKeysAndObjectsWithOptions:options usingBlock:^(id key,id value,BOOL *stop) {
        if(predicate(key,value,stop))[result addObject:key];
    }];
    return [NSSet setWithSet:result];
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n {
    if ([self class] != [NSDictionary class] && [self class] != [NSMutableDictionary class]) { /* a subclass: through keyEnumerator */
        if (!s->state) { s->state = 1; s->extra[1] = (unsigned long)[[self keyEnumerator] retain]; }
        NSEnumerator *e = (NSEnumerator *)s->extra[1]; NSUInteger k = 0; id o = nil;
        s->mutationsPtr = &s->extra[0]; s->itemsPtr = b;
        while (k < n && (o = [e nextObject])) b[k++] = o;
        if (!o && k < n) { [e autorelease]; s->extra[1] = 0; } /* ponytail: leaks the enumerator if the loop breaks early */
        return k;
    }
    NSUInteger k = 0;
    s->mutationsPtr = &_mut; s->itemsPtr = b;
    while (s->state < _t.cap && k < n) { if (_t.k[s->state]) b[k++] = _t.k[s->state]; s->state++; }
    return k;
}
- (BOOL)isEqualToDictionary:(NSDictionary *)d {
    if ([d count] != [self count]) return NO;
    for (id k in self) if (![[self objectForKey:k] isEqual:[d objectForKey:k]]) return NO;
    return YES;
}
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSDictionary class]] && [self isEqualToDictionary:o]); }
- (NSUInteger)hash { return [self count]; }
- (id)copyWithZone:(NSZone *)z { return [self isMemberOfClass:[NSDictionary class]] ? [self retain] : [[NSDictionary alloc] initWithDictionary:self]; }
- (id)mutableCopyWithZone:(NSZone *)z { return [[NSMutableDictionary alloc] initWithDictionary:self]; }
- (NSString *)descriptionWithIndent:(int)ind {
    NSMutableString *s = [NSMutableString stringWithString:@"{\n"];
    NSArray *keys = [[self allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { return [[a description] compare:[b description]]; }];
    for (id k in keys) {
        for (int q = 0; q <= ind; q++) [s appendString:@"    "];
        id v = [self objectForKey:k];
        [s appendFormat:@"%@ = %@;\n", k, [v respondsToSelector:@selector(descriptionWithIndent:)] ? [(id)v descriptionWithIndent:ind + 1] : [v description]];
    }
    for (int q = 0; q < ind; q++) [s appendString:@"    "];
    [s appendString:@"}"];
    return s;
}
- (NSString *)description { return [self descriptionWithIndent:0]; }
@end

@implementation NSMutableDictionary { BOOL _mwRetainKeys; }
/* CF-created dictionaries can retain arbitrary object keys. Foundation's
 * ordinary NSMutableDictionary still requires NSCopying and copies its keys. */
- (void)_mwUseRetainedKeys { _mwRetainKeys = YES; }
+ (instancetype)dictionaryWithCapacity:(NSUInteger)n { return [[[self alloc] init] autorelease]; }
- (instancetype)initWithCapacity:(NSUInteger)n { return [self init]; }
- (void)setObject:(id)o forKey:(id)k {
    if (!k) mw_raise("NSInvalidArgumentException", "*** -[NSMutableDictionary setObject:forKey:]: key cannot be nil");
    if (!o) mw_raise("NSInvalidArgumentException", "*** -[NSMutableDictionary setObject:forKey:]: object cannot be nil");
    hput(&_t, _mwRetainKeys ? [k retain] : [k copyWithZone:0], [o retain]); _mut++;
}
- (void)setObject:(id)o forKeyedSubscript:(id)k { if (o) [self setObject:o forKey:k]; else [self removeObjectForKey:k]; }
- (void)setValue:(id)v forKey:(NSString *)k { [self setObject:v forKeyedSubscript:k]; }
- (void)removeObjectForKey:(id)k { hdel(&_t, k); _mut++; }
- (void)removeObjectsForKeys:(NSArray *)ks { for (id k in ks) [self removeObjectForKey:k]; }
- (void)removeAllObjects { hfree(&_t); memset(&_t, 0, sizeof _t); _mut++; }
- (void)addEntriesFromDictionary:(NSDictionary *)d { for (id k in d) [self setObject:[d objectForKey:k] forKey:k]; }
- (void)setDictionary:(NSDictionary *)d { [self removeAllObjects]; [self addEntriesFromDictionary:d]; }
- (id)copyWithZone:(NSZone *)z { return [[NSDictionary alloc] initWithDictionary:self]; }
@end

/* ================================================================ NSSet */
@implementation NSSet { @protected struct htab _t; unsigned long _mut; }
+ (instancetype)set { return [[[self alloc] init] autorelease]; }
+ (instancetype)setWithArray:(NSArray *)a { return [[[self alloc] initWithArray:a] autorelease]; }
+ (instancetype)setWithObject:(id)o { return [self setWithArray:[NSArray arrayWithObject:o]]; }
+ (instancetype)setWithObjects:(id)first, ... {
    NSMutableArray *a = [NSMutableArray array]; va_list ap; va_start(ap, first);
    for (id o = first; o; o = va_arg(ap, id)) [a addObject:o];
    va_end(ap); return [self setWithArray:a];
}
+ (instancetype)setWithObjects:(const id [])objects count:(NSUInteger)count {
    return [[[self alloc] initWithObjects:objects count:count] autorelease];
}
+ (instancetype)setWithSet:(NSSet *)s { return [self setWithArray:[s allObjects]]; }
- (instancetype)init { return self; }
- (instancetype)initWithArray:(NSArray *)a { for (id o in a) hput(&_t, [o retain], [o retain]); return self; }
- (instancetype)initWithSet:(NSSet *)set copyItems:(BOOL)copyItems {
    NSArray *members = [set allObjects];
    if (!copyItems) return [self initWithArray:members];
    NSMutableArray *copies = [NSMutableArray arrayWithCapacity:[members count]];
    for (NSUInteger i = 0, n = [members count]; i < n; ++i) {
        // Copy each existing unique member once using its own NSCopying behavior.
        id object = [members objectAtIndex:i];
        [copies addObject:[[object copyWithZone:0] autorelease]];
    }
    return [self initWithArray:copies];
}
- (void)dealloc { hfree(&_t); [super dealloc]; }
- (NSUInteger)count { return _t.n; }
- (id)member:(id)o { return hget(&_t, o); }
- (BOOL)containsObject:(id)o { return [self member:o] != nil; }
- (NSArray *)allObjects { NSMutableArray *a = [NSMutableArray array]; for (id o in self) [a addObject:o]; return a; }
- (id)anyObject { for (id o in self) return o; return nil; }
- (NSEnumerator *)objectEnumerator { return [[self allObjects] objectEnumerator]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n {
    if ([self class] != [NSSet class] && [self class] != [NSMutableSet class]) { /* a subclass: through objectEnumerator */
        if (!s->state) { s->state = 1; s->extra[1] = (unsigned long)[[self objectEnumerator] retain]; }
        NSEnumerator *e = (NSEnumerator *)s->extra[1]; NSUInteger k = 0; id o = nil;
        s->mutationsPtr = &s->extra[0]; s->itemsPtr = b;
        while (k < n && (o = [e nextObject])) b[k++] = o;
        if (!o && k < n) { [e autorelease]; s->extra[1] = 0; }
        return k;
    }
    NSUInteger k = 0; s->mutationsPtr = &_mut; s->itemsPtr = b;
    while (s->state < _t.cap && k < n) { if (_t.k[s->state]) b[k++] = _t.k[s->state]; s->state++; }
    return k;
}
- (void)enumerateObjectsUsingBlock:(void (^)(id, BOOL *))b { BOOL stop = NO; for (id o in [self allObjects]) { b(o, &stop); if (stop) break; } }
- (BOOL)isSubsetOfSet:(NSSet *)s { for (id o in self) if (![s containsObject:o]) return NO; return YES; }
- (BOOL)intersectsSet:(NSSet *)s { for (id o in self) if ([s containsObject:o]) return YES; return NO; }
- (BOOL)isEqualToSet:(NSSet *)s { return [s count] == [self count] && [self isSubsetOfSet:s]; }
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSSet class]] && [self isEqualToSet:o]); }
- (NSUInteger)hash { return _t.n; }
- (NSSet *)setByAddingObject:(id)o { NSMutableSet *m = [[self mutableCopy] autorelease]; [m addObject:o]; return [NSSet setWithSet:m]; }
- (NSSet *)setByAddingObjectsFromSet:(NSSet *)other {
    if (!other) { mw_raise("NSInvalidArgumentException", "setByAddingObjectsFromSet: nil set"); return nil; }
    NSMutableSet *result = [[self mutableCopy] autorelease];
    [result unionSet:other];
    return [NSSet setWithSet:result];
}
- (NSSet *)setByAddingObjectsFromArray:(NSArray *)other {
    if (!other) { mw_raise("NSInvalidArgumentException", "setByAddingObjectsFromArray: nil array"); return nil; }
    NSMutableSet *result = [[self mutableCopy] autorelease];
    [result addObjectsFromArray:other];
    return [NSSet setWithSet:result];
}
- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (NS_NOESCAPE ^)(id, BOOL *))block {
    if (!block) { mw_raise("NSInvalidArgumentException", "enumerateObjectsWithOptions: nil block"); return; }
    // NSSet is unordered; concurrent enumeration is only a hint.
    // Reuse the ordinary serial snapshot traversal and its stop flag.
    (void)options;
    [self enumerateObjectsUsingBlock:block];
}
- (NSSet *)objectsPassingTest:(BOOL (NS_NOESCAPE ^)(id, BOOL *))predicate {
    return [self objectsWithOptions:0 passingTest:predicate];
}
- (NSSet *)objectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(id, BOOL *))predicate {
    if (!predicate) { mw_raise("NSInvalidArgumentException", "objectsWithOptions: nil predicate"); return nil; }
    NSMutableSet *result = [NSMutableSet set];
    [self enumerateObjectsWithOptions:options usingBlock:^(id object, BOOL *stop) {
        if (predicate(object, stop)) [result addObject:object];
    }];
    return [NSSet setWithSet:result];
}
- (id)copyWithZone:(NSZone *)z { return [self isMemberOfClass:[NSSet class]] ? [self retain] : [[NSSet alloc] initWithArray:[self allObjects]]; }
- (id)mutableCopyWithZone:(NSZone *)z { return [[NSMutableSet alloc] initWithArray:[self allObjects]]; }
- (NSString *)description { return [NSString stringWithFormat:@"{(%@)}", [[self allObjects] componentsJoinedByString:@", "]]; }
@end
@implementation NSMutableSet
+ (instancetype)setWithCapacity:(NSUInteger)n { return [[[self alloc] init] autorelease]; }
- (instancetype)initWithCapacity:(NSUInteger)n { return [self init]; }
- (void)addObject:(id)o { if (!o) mw_raise("NSInvalidArgumentException", "*** -[NSMutableSet addObject:]: object cannot be nil"); if (!hget(&_t, o)) { hput(&_t, [o retain], [o retain]); _mut++; } }
- (void)removeObject:(id)o { hdel(&_t, o); _mut++; }
- (void)removeAllObjects { hfree(&_t); memset(&_t, 0, sizeof _t); _mut++; }
- (void)addObjectsFromArray:(NSArray *)a { for (id o in a) [self addObject:o]; }
- (void)unionSet:(NSSet *)s { for (id o in [s allObjects]) [self addObject:o]; }
- (void)setSet:(NSSet *)other {
    if (!other) { mw_raise("NSInvalidArgumentException", "setSet: nil set"); return; }
    if (other == self) return;
    NSArray *members = [NSArray arrayWithArray:[other allObjects]];
    [self removeAllObjects];
    [self addObjectsFromArray:members];
}
- (void)minusSet:(NSSet *)s { for (id o in [s allObjects]) [self removeObject:o]; }
- (void)intersectSet:(NSSet *)s { for (id o in [self allObjects]) if (![s containsObject:o]) [self removeObject:o]; }
- (id)copyWithZone:(NSZone *)z { return [[NSSet alloc] initWithArray:[self allObjects]]; }
@end

/* ================================================================ NSNull */
@implementation NSNull
static NSNull *the_null;
+ (NSNull *)null { if (!the_null) the_null = [[NSNull alloc] init]; return the_null; }
- (id)retain { return self; }
- (oneway void)release { }
- (id)autorelease { return self; }
- (id)copyWithZone:(NSZone *)z { return self; }
- (NSString *)description { return @"<null>"; }
@end

/* ================================================================ NSValue / NSNumber */
@implementation NSValue { @protected char _type; union { long long i; unsigned long long u; double d; NSRange r; void *p; NSRect rect; } _v; }
static NSValue *mkval(char t, const void *v, size_t n) { NSValue *x = [[NSValue alloc] init]; x->_type = t; memcpy(&x->_v, v, n); return [x autorelease]; }
/* any type: up to the union's size inline ('X'), larger on the heap ('Y'); the encoding is kept beside the object */
const char *NSGetSizeAndAlignment(const char *t, NSUInteger *size, NSUInteger *align);
+ (NSValue *)valueWithBytes:(const void *)b objCType:(const char *)t { return [[[self alloc] initWithBytes:b objCType:t] autorelease]; }
+ (NSValue *)value:(const void *)b withObjCType:(const char *)t { return [self valueWithBytes:b objCType:t]; }
- (instancetype)initWithBytes:(const void *)b objCType:(const char *)t {
    NSUInteger n = 0; NSGetSizeAndAlignment(t, &n, NULL);
    if (n <= sizeof _v) { _type = 'X'; memcpy(&_v, b, n); }
    else { _type = 'Y'; _v.p = malloc(n); memcpy(_v.p, b, n); }
    objc_setAssociatedObject(self, "mw_enc", [NSString stringWithUTF8String:t], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}
- (void)getValue:(void *)out size:(NSUInteger)n {
    NSString *e = objc_getAssociatedObject(self, "mw_enc");
    NSUInteger have = sizeof _v;
    if (e) NSGetSizeAndAlignment([e UTF8String], &have, NULL);
    memcpy(out, _type == 'Y' ? _v.p : (void *)&_v, n < have ? n : have);
}
- (void)dealloc { if (_type == 'Y') free(_v.p); [super dealloc]; }
- (const char *)objCType {
    NSString *e = objc_getAssociatedObject(self, "mw_enc");
    if (e) return [e UTF8String];
    return _type == 'R' ? @encode(NSRange) : _type == 'P' ? @encode(NSPoint) : _type == 'S' ? @encode(NSSize) : _type == 'Q' ? @encode(NSRect) : "^v";
}
- (void)getValue:(void *)out { NSString *e = objc_getAssociatedObject(self, "mw_enc"); NSUInteger n = sizeof _v; if (e) NSGetSizeAndAlignment([e UTF8String], &n, NULL); [self getValue:out size:n]; }
+ (NSValue *)valueWithRange:(NSRange)r { return mkval('R', &r, sizeof r); }
+ (NSValue *)valueWithPointer:(const void *)p { return mkval('^', &p, sizeof p); }
+ (NSValue *)valueWithNonretainedObject:(id)o { return mkval('^', &o, sizeof o); }
+ (NSValue *)valueWithPoint:(NSPoint)p { NSRect r = {p, {0, 0}}; return mkval('P', &r, sizeof r); }
+ (NSValue *)valueWithSize:(NSSize)s { NSRect r = {{0, 0}, s}; return mkval('S', &r, sizeof r); }
+ (NSValue *)valueWithRect:(NSRect)r { return mkval('Q', &r, sizeof r); }
- (NSRange)rangeValue { return _v.r; }
- (void *)pointerValue { return _v.p; }
- (id)nonretainedObjectValue { return (id)_v.p; }
- (NSPoint)pointValue { return _v.rect.origin; }
- (NSSize)sizeValue { return _v.rect.size; }
- (NSRect)rectValue { return _v.rect; }
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSValue class]] && !memcmp(&_v, &((NSValue *)o)->_v, sizeof _v)); }
- (NSUInteger)hash { return (NSUInteger)_v.u; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSString *)description {
    if (_type == 'R') return [NSString stringWithFormat:@"NSRange: {%lu, %lu}", (unsigned long)_v.r.location, (unsigned long)_v.r.length];
    return [NSString stringWithFormat:@"<%p>", _v.p];
}
@end

/* type tags: c=char/BOOL q=signed u=unsigned d=double f=float B=bool */
@implementation NSNumber
static NSNumber *mknum(char t, long long i, unsigned long long u, double d) {
    NSNumber *n = [[NSNumber alloc] init]; n->_type = t;
    if (t == 'd' || t == 'f') n->_v.d = d; else if (t == 'u') n->_v.u = u; else n->_v.i = i;
    return [n autorelease];
}
+ (NSNumber *)numberWithBool:(BOOL)v { /* two shared objects, like CFBoolean */
    static NSNumber *yes, *no;
    if (kCFBooleanTrue) return v ? (NSNumber *)kCFBooleanTrue : (NSNumber *)kCFBooleanFalse;   /* swift.m: the static ones */
    if (!yes) { NSNumber *y = [mknum('B', 1, 0, 0) retain], *n = [mknum('B', 0, 0, 0) retain]; no = n; yes = y; }
    return v ? yes : no;
}
/* what CFBoolean is on Apple: numbers made with numberWithBool: (property lists and JSON tell them apart) */
BOOL mw_number_is_bool(NSNumber *n) { return [n _mwType] == 'B'; }   /* methods: the constant literals (constlit.m) have another layout */
BOOL mw_number_is_real(NSNumber *n) { char t = [n _mwType]; return t == 'd' || t == 'f'; }
+ (NSNumber *)numberWithChar:(char)v { return mknum('c', v, 0, 0); }
+ (NSNumber *)numberWithUnsignedChar:(unsigned char)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithShort:(short)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithUnsignedShort:(unsigned short)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithInt:(int)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithUnsignedInt:(unsigned)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithLong:(long)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithUnsignedLong:(unsigned long)v { return mknum('u', 0, v, 0); }
+ (NSNumber *)numberWithLongLong:(long long)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithUnsignedLongLong:(unsigned long long)v { return mknum('u', 0, v, 0); }
+ (NSNumber *)numberWithInteger:(NSInteger)v { return mknum('q', v, 0, 0); }
+ (NSNumber *)numberWithUnsignedInteger:(NSUInteger)v { return mknum('u', 0, v, 0); }
+ (NSNumber *)numberWithFloat:(float)v { return mknum('f', 0, 0, v); }
+ (NSNumber *)numberWithDouble:(double)v { return mknum('d', 0, 0, v); }
- (instancetype)initWithInt:(int)v { _type = 'q'; _v.i = v; return self; }
- (instancetype)initWithInteger:(NSInteger)v { _type = 'q'; _v.i = v; return self; }
- (instancetype)initWithLongLong:(long long)v { _type = 'q'; _v.i = v; return self; }
- (instancetype)initWithUnsignedLongLong:(unsigned long long)v { _type = 'u'; _v.u = v; return self; }
- (instancetype)initWithDouble:(double)v { _type = 'd'; _v.d = v; return self; }
- (instancetype)initWithFloat:(float)v { _type = 'f'; _v.d = v; return self; }
- (instancetype)initWithBool:(BOOL)v { _type = 'B'; _v.i = v ? 1 : 0; return self; }
- (double)doubleValue { return _type == 'd' || _type == 'f' ? _v.d : _type == 'u' ? (double)_v.u : (double)_v.i; }
- (long long)longLongValue { return _type == 'd' || _type == 'f' ? (long long)_v.d : _v.i; }
- (unsigned long long)unsignedLongLongValue { return _type == 'd' || _type == 'f' ? (unsigned long long)_v.d : _v.u; }
- (BOOL)boolValue { return _type == 'd' || _type == 'f' ? _v.d != 0 : _v.i != 0; }
- (char)charValue { return (char)[self longLongValue]; }
- (unsigned char)unsignedCharValue { return (unsigned char)[self longLongValue]; }
- (short)shortValue { return (short)[self longLongValue]; }
- (unsigned short)unsignedShortValue { return (unsigned short)[self longLongValue]; }
- (int)intValue { return (int)[self longLongValue]; }
- (unsigned)unsignedIntValue { return (unsigned)[self longLongValue]; }
- (long)longValue { return (long)[self longLongValue]; }
- (unsigned long)unsignedLongValue { return (unsigned long)[self unsignedLongLongValue]; }
- (NSInteger)integerValue { return (NSInteger)[self longLongValue]; }
- (NSUInteger)unsignedIntegerValue { return (NSUInteger)[self unsignedLongLongValue]; }
- (float)floatValue { return (float)[self doubleValue]; }
- (const char *)objCType { return _type == 'd' ? "d" : _type == 'f' ? "f" : _type == 'u' ? "Q" : _type == 'B' || _type == 'c' ? "c" : "q"; }
- (char)_mwType { return _type; }
- (NSString *)stringValue { return [self description]; }
- (NSString *)description {
    if (_type == 'd' || _type == 'f') return [NSString stringWithFormat:@"%.*g", _type == 'f' ? 7 : 15, _v.d];
    if (_type == 'u') return [NSString stringWithFormat:@"%llu", _v.u];
    return [NSString stringWithFormat:@"%lld", _v.i];
}
- (NSComparisonResult)compare:(NSNumber *)o {
    char ot = [o _mwType];
    if (_type == 'd' || _type == 'f' || ot == 'd' || ot == 'f') { double a = [self doubleValue], b = [o doubleValue]; return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame; }
    long long a = [self longLongValue], b = [o longLongValue]; return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
}
- (BOOL)isEqualToNumber:(NSNumber *)n { return [self compare:n] == NSOrderedSame; }
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSNumber class]] && [self isEqualToNumber:o]); }
- (NSUInteger)hash { double d = [self doubleValue]; return d == (double)(long long)d ? (NSUInteger)(long long)d : (NSUInteger)_v.u; }
@end

/* ================================================================ NSData */
@implementation NSData { @protected unsigned char *_b; NSUInteger _n, _cap; BOOL _free; }
+ (instancetype)data { return [[[self alloc] initWithBytes:0 length:0] autorelease]; }
+ (instancetype)dataWithBytes:(const void *)b length:(NSUInteger)n { return [[[self alloc] initWithBytes:b length:n] autorelease]; }
+ (instancetype)dataWithBytesNoCopy:(void *)b length:(NSUInteger)n { return [self dataWithBytesNoCopy:b length:n freeWhenDone:YES]; }
+ (instancetype)dataWithBytesNoCopy:(void *)b length:(NSUInteger)n freeWhenDone:(BOOL)f { NSData *d = [[self alloc] initWithBytes:0 length:0]; free(d->_b); d->_b = b; d->_n = d->_cap = n; d->_free = f; return [d autorelease]; }
+ (instancetype)dataWithContentsOfFile:(NSString *)p { return [[[self alloc] initWithContentsOfFile:p] autorelease]; }
+ (instancetype)dataWithContentsOfFile:(NSString *)p options:(NSDataReadingOptions)o error:(NSError **)e { id d = [self dataWithContentsOfFile:p]; if (!d && e) *e = mw_posix_error(errno, p); return d; }
+ (instancetype)dataWithData:(NSData *)d { return [self dataWithBytes:[d bytes] length:[d length]]; }
- (instancetype)initWithBytes:(const void *)b length:(NSUInteger)n { _cap = n; _b = malloc(n ? n : 1); if (n) memcpy(_b, b, n); _n = n; _free = YES; return self; }
- (instancetype)initWithBytesNoCopy:(void *)b length:(NSUInteger)n freeWhenDone:(BOOL)f { _b = b; _n = _cap = n; _free = f; return self; }
- (instancetype)initWithData:(NSData *)d { return [self initWithBytes:[d bytes] length:[d length]]; }
- (instancetype)initWithContentsOfFile:(NSString *)p {
    int fd = open([p fileSystemRepresentation], 0);
    if (fd < 0) { [self release]; return nil; }
    NSUInteger cap = 65536, n = 0; unsigned char *b = malloc(cap); long r;
    while ((r = read(fd, b + n, cap - n)) > 0) { n += (NSUInteger)r; if (n == cap) b = realloc(b, cap *= 2); }
    close(fd);
    _b = b; _n = n; _cap = cap; _free = YES; return self;
}
- (void)dealloc { if (_free) free(_b); [super dealloc]; }
- (const void *)bytes { return _b; }
- (NSUInteger)length { return _n; }
- (void)getBytes:(void *)buf length:(NSUInteger)n {
    NSUInteger amount=mw_content_prefix([self length],n);
    if(amount)memcpy(buf,[self bytes],amount);
}
- (void)getBytes:(void *)buf range:(NSRange)r {
    if(!mw_content_range([self length],r.location,r.length))
        mw_raise("NSRangeException","getBytes:range: range out of bounds");
    if(r.length)memcpy(buf,(const uint8_t *)[self bytes]+r.location,r.length);
}
- (BOOL)isEqualToData:(NSData *)d {
    if(d==self)return YES;
    if(!d)return NO;
    NSUInteger n=[self length],other=[d length];
    if(n!=other)return NO;
    return !n||mw_content_equal([self bytes],n,[d bytes],other);
}
- (BOOL)isEqual:(id)o { return o == self || ([o isKindOfClass:[NSData class]] && [self isEqualToData:o]); }
- (NSUInteger)hash { return mw_content_hash([self bytes],[self length]); }
- (NSData *)subdataWithRange:(NSRange)r {
    if(!mw_content_range([self length],r.location,r.length))
        mw_raise("NSRangeException","subdataWithRange: range out of bounds");
    const uint8_t *start=r.length?(const uint8_t *)[self bytes]+r.location:NULL;
    return [NSData dataWithBytes:start length:r.length];
}
- (NSRange)rangeOfData:(NSData *)d options:(NSUInteger)o range:(NSRange)r {
    NSUInteger n = [self length], m = [d length];
    if (r.location > n || r.length > n - r.location) mw_raise("NSRangeException", "rangeOfData: range out of bounds");
    size_t at = mw_data_find([self bytes], [d bytes], m, r.location, r.length,
                             (o & NSDataSearchBackwards) != 0, (o & NSDataSearchAnchored) != 0);
    return at == MW_DATA_NOT_FOUND ? NSMakeRange(NSNotFound, 0) : NSMakeRange(at, m);
}
- (BOOL)writeToFile:(NSString *)p atomically:(BOOL)a {
    int fd = open([p fileSystemRepresentation], 1 | 0x200 | 0x400, 0644);
    if (fd < 0) return NO;
    NSUInteger off = 0;
    while (off < _n) { long w = write(fd, _b + off, _n - off); if (w <= 0) break; off += (NSUInteger)w; }
    close(fd); return off == _n;
}
- (BOOL)writeToFile:(NSString *)p options:(NSUInteger)o error:(NSError **)e { BOOL ok = [self writeToFile:p atomically:YES]; if (!ok && e) *e = mw_posix_error(errno, p); return ok; }
- (id)copyWithZone:(NSZone *)z { return [self isMemberOfClass:[NSData class]] ? [self retain] : [[NSData alloc] initWithData:self]; }
- (id)mutableCopyWithZone:(NSZone *)z { return [[NSMutableData alloc] initWithData:self]; }
- (NSString *)description {
    NSMutableString *s = [NSMutableString stringWithString:@"{length = "];
    [s appendFormat:@"%lu, bytes = 0x", (unsigned long)_n];
    for (NSUInteger i = 0; i < _n && i < 24; i++) { [s appendFormat:@"%02x", _b[i]]; if (i % 4 == 3 && i + 1 < _n && i < 23) [s appendString:@" "]; }
    if (_n > 24) [s appendString:@" ... "];
    [s appendString:@"}"]; return s;
}
- (void)enumerateByteRangesUsingBlock:(void (^)(const void *, NSRange, BOOL *))b {
    if(!b){mw_raise("NSInvalidArgumentException","enumerateByteRangesUsingBlock: nil block");return;}
    BOOL stop=NO;
    // The ordinary inherited NSData representation is one contiguous range.
    b([self bytes],NSMakeRange(0,[self length]),&stop);
}
@end

@implementation NSMutableData
+ (instancetype)dataWithCapacity:(NSUInteger)n { return [[[self alloc] initWithCapacity:n] autorelease]; }
+ (instancetype)dataWithLength:(NSUInteger)n { return [[[self alloc] initWithLength:n] autorelease]; }
- (instancetype)initWithCapacity:(NSUInteger)n { self = [self initWithBytes:0 length:0]; return self; }
- (instancetype)initWithLength:(NSUInteger)n { self = [self initWithBytes:0 length:0]; [self setLength:n]; return self; }
- (void)_reserve:(NSUInteger)n {
    if (n <= _cap && _free) return;
    NSUInteger c = n > _cap * 2 ? n : _cap * 2 + 16;
    unsigned char *b = malloc(c); memcpy(b, _b, _n);
    if (_free) free(_b);
    _b = b; _cap = c; _free = YES;
}
- (void *)mutableBytes { return _b; }
- (void)setLength:(NSUInteger)n { [self _reserve:n]; if (n > _n) memset(_b + _n, 0, n - _n); _n = n; }
- (void)increaseLengthBy:(NSUInteger)n { [self setLength:_n + n]; }
- (void)appendBytes:(const void *)b length:(NSUInteger)n { [self _reserve:_n + n]; memcpy(_b + _n, b, n); _n += n; }
- (void)appendData:(NSData *)d { [self appendBytes:[d bytes] length:[d length]]; }
- (void)replaceBytesInRange:(NSRange)r withBytes:(const void *)b { if (NSMaxRange(r) > _n) [self setLength:NSMaxRange(r)]; memcpy(_b + r.location, b, r.length); }
- (void)replaceBytesInRange:(NSRange)r withBytes:(const void *)b length:(NSUInteger)n {
    NSUInteger nn = _n - r.length + n; [self _reserve:nn];
    memmove(_b + r.location + n, _b + NSMaxRange(r), _n - NSMaxRange(r)); memcpy(_b + r.location, b, n); _n = nn;
}
- (void)resetBytesInRange:(NSRange)r { memset(_b + r.location, 0, r.length); }
- (void)setData:(NSData *)d { _n = 0; [self appendData:d]; }
- (id)copyWithZone:(NSZone *)z { return [[NSData alloc] initWithData:self]; }
@end

/* ================================================================ NSOrderedSet, NSMutableOrderedSet
 * An array without duplicates. ponytail: membership is a linear search; a hash index when sets get large */
/* Array and ordered-set sources share public count/objectAtIndex:
 * primitives. Collect the selected range in its existing order, retaining
 * first equal representatives or shallow-copying the selected items. */
static NSMutableArray *mw_ordered_range_items(id source,NSRange range,BOOL copyItems) {
    mw_array_batch_range(range,[source count]);
    NSMutableArray *items=[NSMutableArray arrayWithCapacity:range.length];
    for(NSUInteger i=0;i<range.length;i++) {
        id item=[source objectAtIndex:range.location+i];
        if(copyItems)item=[[item copyWithZone:0] autorelease];
        if(![items containsObject:item])[items addObject:item];
    }
    return items;
}
@implementation NSOrderedSet { @protected NSMutableArray *_a; }
+ (instancetype)orderedSet { return [[[self alloc] init] autorelease]; }
+ (instancetype)orderedSetWithArray:(NSArray *)a { return [[[self alloc] initWithArray:a] autorelease]; }
+ (instancetype)orderedSetWithArray:(NSArray *)a range:(NSRange)r copyItems:(BOOL)c {
    return [[[self alloc] initWithArray:a range:r copyItems:c] autorelease];
}
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet *)s {
    return [[[self alloc] initWithOrderedSet:s] autorelease];
}
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet *)s range:(NSRange)r copyItems:(BOOL)c {
    return [[[self alloc] initWithOrderedSet:s range:r copyItems:c] autorelease];
}
+ (instancetype)orderedSetWithObject:(id)o { return [[[self alloc] initWithArray:@[o]] autorelease]; }
- (instancetype)init { return [self initWithArray:@[]]; }
- (instancetype)initWithArray:(NSArray *)a {
    return [self initWithArray:a range:NSMakeRange(0,[a count]) copyItems:NO];
}
- (instancetype)initWithArray:(NSArray *)a copyItems:(BOOL)c {
    return [self initWithArray:a range:NSMakeRange(0,[a count]) copyItems:c];
}
- (instancetype)initWithArray:(NSArray *)a range:(NSRange)r copyItems:(BOOL)c {
    NSMutableArray *items=mw_ordered_range_items(a,r,c);
    if((self=[super init]))_a=[items retain];
    return self;
}
- (instancetype)initWithOrderedSet:(NSOrderedSet *)s {
    return [self initWithOrderedSet:s range:NSMakeRange(0,[s count]) copyItems:NO];
}
- (instancetype)initWithOrderedSet:(NSOrderedSet *)s copyItems:(BOOL)c {
    return [self initWithOrderedSet:s range:NSMakeRange(0,[s count]) copyItems:c];
}
- (instancetype)initWithOrderedSet:(NSOrderedSet *)s range:(NSRange)r copyItems:(BOOL)c {
    NSMutableArray *items=mw_ordered_range_items(s,r,c);
    if((self=[super init]))_a=[items retain];
    return self;
}
- (void)dealloc { [_a release]; [super dealloc]; }
- (NSUInteger)count { return _a.count; }
- (id)objectAtIndex:(NSUInteger)i { return [_a objectAtIndex:i]; }
- (id)objectAtIndexedSubscript:(NSUInteger)i { return [_a objectAtIndex:i]; }
- (NSUInteger)indexOfObject:(id)o { return [_a indexOfObject:o]; }
- (BOOL)containsObject:(id)o { return [_a containsObject:o]; }
- (BOOL)isEqualToOrderedSet:(NSOrderedSet *)other {
    if (other == self) return YES;
    if (!other) return NO;
    NSUInteger n = [self count];
    if ([other count] != n) return NO;
    for (NSUInteger i = 0; i < n; ++i) {
        id a = [self objectAtIndex:i], b = [other objectAtIndex:i];
        if (a != b && ![a isEqual:b]) return NO;
    }
    return YES;
}

- (BOOL)isEqual:(id)other {
    return other == self ||
           ([other isKindOfClass:[NSOrderedSet class]] &&
            [self isEqualToOrderedSet:(NSOrderedSet *)other]);
}

- (NSUInteger)hash {
    // Documented equality/hash contract: equal ordered contents must
    // have equal hashes. Order contributes to this simple in-process mix.
    // No fixed numeric value or collision-free guarantee is required.
    NSUInteger n = [self count], h = n;
    for (NSUInteger i = 0; i < n; ++i)
        h = h * (NSUInteger)31 + [[self objectAtIndex:i] hash];
    return h;
}

- (BOOL)isSubsetOfOrderedSet:(NSOrderedSet *)other {
    if (!other) return NO;
    NSUInteger n = [self count];
    if (n > [other count]) return NO;
    for (NSUInteger i = 0; i < n; ++i)
        if (![other containsObject:[self objectAtIndex:i]]) return NO;
    return YES;
}

- (BOOL)intersectsOrderedSet:(NSOrderedSet *)other {
    NSUInteger n = [self count];
    for (NSUInteger i = 0; i < n; ++i)
        if ([other containsObject:[self objectAtIndex:i]]) return YES;
    return NO;
}

- (BOOL)isSubsetOfSet:(NSSet *)other {
    if (!other) return NO;
    NSUInteger n = [self count];
    if (n > [other count]) return NO;
    for (NSUInteger i = 0; i < n; ++i)
        if (![other containsObject:[self objectAtIndex:i]]) return NO;
    return YES;
}

- (BOOL)intersectsSet:(NSSet *)other {
    NSUInteger n = [self count];
    for (NSUInteger i = 0; i < n; ++i)
        if ([other containsObject:[self objectAtIndex:i]]) return YES;
    return NO;
}
- (NSArray *)objectsAtIndexes:(NSIndexSet *)indexes {
    if (!indexes) mw_raise("NSRangeException", "objectsAtIndexes: nil index set");
    NSUInteger n = [self count];
    if ([indexes count] && [indexes lastIndex] >= n)
        mw_raise("NSRangeException", "objectsAtIndexes: index out of bounds");
    NSMutableArray *result = [NSMutableArray array];
    for (NSUInteger i = [indexes firstIndex]; i != NSNotFound;
         i = [indexes indexGreaterThanIndex:i])
        [result addObject:[self objectAtIndex:i]];
    return [NSArray arrayWithArray:result];
}
- (void)getObjects:(id *)out range:(NSRange)r {
    NSUInteger n = [self count];
    if (r.location > n || r.length > n-r.location)
        mw_raise("NSRangeException", "getObjects:range: range out of bounds");
    for (NSUInteger j = 0; j < r.length; ++j)
        out[j] = [self objectAtIndex:r.location+j];
}
- (NSEnumerator *)reverseObjectEnumerator { return [[self array] reverseObjectEnumerator]; }
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)descriptors { return [[self array] sortedArrayUsingDescriptors:descriptors]; }
- (id)firstObject { return _a.firstObject; }
- (id)lastObject { return _a.lastObject; }
- (NSArray *)array { return [[_a copy] autorelease]; }
- (NSEnumerator *)objectEnumerator { return [_a objectEnumerator]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n { return [_a countByEnumeratingWithState:s objects:b count:n]; }
- (id)copyWithZone:(NSZone *)z { return [[NSOrderedSet alloc] initWithArray:_a]; }
- (id)mutableCopyWithZone:(NSZone *)z { return [[NSMutableOrderedSet alloc] initWithArray:_a]; }
- (NSString *)description { return [_a description]; }
@end
@implementation NSMutableOrderedSet
+ (instancetype)orderedSetWithCapacity:(NSUInteger)n { return [self orderedSet]; }
- (void)addObject:(id)o { if (![_a containsObject:o]) [_a addObject:o]; }
- (void)addObjectsFromArray:(NSArray *)a { for (id o in a) [self addObject:o]; }
/* Union appends previously absent objects in the order supplied.  Equal
 * receiver objects survive, including their identity.  Snapshot before
 * mutation so self operations and collection-backed views are stable. */
- (void)unionOrderedSet:(NSOrderedSet *)s { if(s!=self)[self addObjectsFromArray:[s array]]; }
- (void)unionSet:(NSSet *)s { [self addObjectsFromArray:[s allObjects]]; }
- (void)minusOrderedSet:(NSOrderedSet *)s {
    if(s==self){[self removeAllObjects];return;}
    for(id o in [s array])[self removeObject:o];
}
- (void)minusSet:(NSSet *)s { for(id o in [s allObjects])[self removeObject:o]; }
- (void)intersectOrderedSet:(NSOrderedSet *)s {
    if(s==self)return;
    for(id o in [self array])if(![s containsObject:o])[self removeObject:o];
}
- (void)intersectSet:(NSSet *)s {
    for(id o in [self array])if(![s containsObject:o])[self removeObject:o];
}
- (void)insertObject:(id)o atIndex:(NSUInteger)i { if (![_a containsObject:o]) [_a insertObject:o atIndex:i]; }
- (void)removeObject:(id)o { [_a removeObject:o]; }
- (void)removeObjectAtIndex:(NSUInteger)i { [_a removeObjectAtIndex:i]; }
- (void)removeAllObjects { [_a removeAllObjects]; }
- (void)exchangeObjectAtIndex:(NSUInteger)i withObjectAtIndex:(NSUInteger)j {
    [_a exchangeObjectAtIndex:i withObjectAtIndex:j];
}
- (void)moveObjectsAtIndexes:(NSIndexSet *)indexes toIndex:(NSUInteger)idx {
    if (!indexes) mw_raise("NSInvalidArgumentException", "ordered set move: nil index set");
    NSUInteger total = [_a count], n = [indexes count];
    if (n>total || idx>total-n || (n && [indexes lastIndex]>=total))
        mw_raise("NSRangeException", "ordered set move index out of bounds");
    if (!n) return;
    if (total>NSUIntegerMax/sizeof(size_t))
        mw_raise("NSMallocException", "ordered set move too large");
    size_t *selected=malloc(n*sizeof *selected), *order=malloc(total*sizeof *order);
    if (!selected || !order) {
        free(selected);free(order);
        mw_raise("NSMallocException", "ordered set move allocation failed");
    }
    @try {
        if ([indexes getIndexes:selected maxCount:n inIndexRange:NULL]!=n ||
            !mw_ordered_move(total,selected,n,idx,order))
            mw_raise("NSRangeException", "ordered set move invalid indexes");
        // Collect a retaining array before changing the source. Keep its
        // existing backing array so active enumeration still observes a mutation.
        NSMutableArray *result=[NSMutableArray arrayWithCapacity:total];
        for(NSUInteger i=0;i<total;++i) [result addObject:[_a objectAtIndex:order[i]]];
        [_a setArray:result];
    } @finally {
        free(selected);free(order);
    }
}
@end
