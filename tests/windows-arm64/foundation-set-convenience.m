/*
 * Pure in-memory regression for the two public NSSet constructor selectors.
 * Intended for a future normal Scion guest Foundation acceptance run after
 * implementation review. No app files, user data, host commands, runtime
 * instrumentation, disk operations or external dependencies.
 */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "Foundation set line %d: %s\n", __LINE__, #__VA_ARGS__); return NO; } } while (0)

static NSUInteger copyCalls = 0;

// Equality and hash depend only on an immutable tag, so mutating the test's
// payload while a member is in a set does not violate set hash invariants.
@interface SetFixtureMember : NSObject <NSCopying> {
    NSUInteger _tag;
    NSInteger _payload;
    id _nested;
}
- (instancetype)initWithTag:(NSUInteger)tag payload:(NSInteger)payload nested:(id)nested;
- (NSInteger)payload;
- (void)setPayload:(NSInteger)payload;
- (id)nested;
@end

@implementation SetFixtureMember
- (instancetype)initWithTag:(NSUInteger)tag payload:(NSInteger)payload nested:(id)nested {
    self = [super init];
    if (self) { _tag = tag; _payload = payload; _nested = [nested retain]; }
    return self;
}
- (void)dealloc { [_nested release]; [super dealloc]; }
- (NSUInteger)hash { return _tag; }
- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:[SetFixtureMember class]] &&
           ((SetFixtureMember *)object)->_tag == _tag;
}
- (id)copyWithZone:(NSZone *)zone {
    ++copyCalls;
    // One-level copy: a new member with its scalar payload and the same
    // nested object. The collection must not recursively clone that object.
    return [[SetFixtureMember allocWithZone:zone] initWithTag:_tag payload:_payload nested:_nested];
}
- (NSInteger)payload { return _payload; }
- (void)setPayload:(NSInteger)payload { _payload = payload; }
- (id)nested { return _nested; }
@end

static BOOL raisesInvalidArgument(void (^operation)(void)) {
    @try {
        operation();
        return NO;
    } @catch (NSException *e) {
        return [e.name isEqualToString:NSInvalidArgumentException];
    }
}

static BOOL verifyCountedConstructor(SetFixtureMember *one, SetFixtureMember *two,
                                     SetFixtureMember *equalToOne, SetFixtureMember *spare) {
    CHECK([NSSet respondsToSelector:@selector(setWithObjects:count:)]);
    // One distinct equal member in the counted portion; one extra outside it.
    // A counted constructor must not interpret the array as nil-terminated
    // variadic arguments or examine any element beyond the requested count.
    id __unsafe_unretained items[] = {one, two, equalToOne, spare};
    NSSet *result = [NSSet setWithObjects:items count:3];
    CHECK(result != nil && result.count == 2);
    CHECK(![result isKindOfClass:[NSMutableSet class]]);
    CHECK([result containsObject:one] && [result containsObject:equalToOne] && [result containsObject:two]);
    CHECK(![result containsObject:spare]); // count excludes the trailing item
    NSSet *empty = [NSSet setWithObjects:items count:0];
    CHECK(empty != nil && empty.count == 0);

    // The class factory uses self alloc, so the mutable subclass is preserved.
    NSMutableSet *mutable = [NSMutableSet setWithObjects:items count:3];
    CHECK([mutable isKindOfClass:[NSMutableSet class]] && mutable.count == 2);
    [mutable addObject:spare];
    CHECK(mutable.count == 3 && [mutable containsObject:spare]);
    CHECK(result.count == 2 && ![result containsObject:spare]);

    // Preserve the current counted designated initializer's ordinary
    // non-nil collection invariant. This is a declared invalid element, not
    // an attempt to use an inaccessible memory address.
    CHECK(raisesInvalidArgument(^{ id __unsafe_unretained invalid[] = {one, nil}; (void)[NSSet setWithObjects:invalid count:2]; }));
    puts("FOUNDATION SET COUNTED OK: count boundary, equal deduplication, empty, mutable receiver and nil invariant");
    return YES;
}

static BOOL verifyCopyItems(SetFixtureMember *one, SetFixtureMember *two, SetFixtureMember *spare, id nested) {
    NSMutableSet *source = [NSMutableSet setWithObjects:one, two, nil];
    CHECK([source respondsToSelector:@selector(initWithSet:copyItems:)]);
    // NO: independent membership snapshot using existing member objects.
    copyCalls = 0;
    NSSet *sameItems = nil, *copiedItems = nil;
    @autoreleasepool {
        sameItems = [[NSSet alloc] initWithSet:source copyItems:NO];
        CHECK(sameItems != nil && sameItems.count == 2 && copyCalls == 0);
        CHECK(![sameItems isKindOfClass:[NSMutableSet class]]);
        CHECK([sameItems member:one] == one && [sameItems member:two] == two);
        // YES: ask each unique original member exactly once for its copyWithZone:.
        copiedItems = [[NSSet alloc] initWithSet:source copyItems:YES];
        CHECK(copiedItems != nil && copiedItems.count == 2 && copyCalls == 2);
    }
    // Both destinations and their members must survive temporary pool drainage.
    CHECK([sameItems member:one] == one && [sameItems member:two] == two);
    CHECK(copiedItems.count == 2 && copyCalls == 2);
    CHECK(![copiedItems isKindOfClass:[NSMutableSet class]]);
    SetFixtureMember *copyOne = [copiedItems member:one], *copyTwo = [copiedItems member:two];
    CHECK(copyOne && copyTwo && copyOne != one && copyTwo != two);
    CHECK([copyOne isEqual:one] && [copyTwo isEqual:two]);
    CHECK(copyOne.payload == one.payload && copyTwo.payload == two.payload);
    CHECK(copyOne.nested == nested && copyTwo.nested == nested);

    // Independent snapshots still contain the original member set after
    // source addition/removal; no live alias to mutable membership.
    [source removeObject:two];
    [source addObject:spare];
    CHECK(source.count == 2 && [source containsObject:spare] && ![source containsObject:two]);
    CHECK(sameItems.count == 2 && [sameItems containsObject:two] && ![sameItems containsObject:spare]);
    CHECK(copiedItems.count == 2 && [copiedItems containsObject:two] && ![copiedItems containsObject:spare]);
    const NSInteger originalPayload = copyOne.payload;
    one.payload = originalPayload + 100; // tag/hash unchanged
    CHECK(((SetFixtureMember *)[sameItems member:one]).payload == one.payload);
    CHECK(((SetFixtureMember *)[copiedItems member:one]).payload == originalPayload);

    // Mutable initializer must preserve the requested receiver type and
    // still copy each source member exactly once when asked.
    copyCalls = 0;
    NSMutableSet *mutableCopies = [[NSMutableSet alloc] initWithSet:sameItems copyItems:YES];
    CHECK([mutableCopies isKindOfClass:[NSMutableSet class]] && mutableCopies.count == 2 && copyCalls == 2);
    [mutableCopies addObject:spare];
    CHECK(mutableCopies.count == 3 && sameItems.count == 2);
    copyCalls = 0;
    NSSet *empty = [[NSSet alloc] initWithSet:[NSSet set] copyItems:YES];
    CHECK(empty != nil && empty.count == 0 && copyCalls == 0);
    [empty release]; [mutableCopies release]; [copiedItems release]; [sameItems release];
    puts("FOUNDATION SET COPY ITEMS OK: retain vs copy, equality, one level, snapshot, mutable receiver and empty");
    return YES;
}

int main(void) {
    @autoreleasepool {
        NSObject *nested = [[NSObject new] autorelease];
        SetFixtureMember *one = [[[SetFixtureMember alloc] initWithTag:1 payload:11 nested:nested] autorelease];
        SetFixtureMember *two = [[[SetFixtureMember alloc] initWithTag:2 payload:22 nested:nested] autorelease];
        SetFixtureMember *equalToOne = [[[SetFixtureMember alloc] initWithTag:1 payload:333 nested:nested] autorelease];
        SetFixtureMember *spare = [[[SetFixtureMember alloc] initWithTag:3 payload:33 nested:nested] autorelease];
        if (!verifyCountedConstructor(one, two, equalToOne, spare) ||
            !verifyCopyItems(one, two, spare, nested)) return 1;
        puts("FOUNDATION SET CONVENIENCE OK: counted constructors and copy-items semantics");
        return 0;
    }
}
