/*
 * Pure in-memory Foundation ordered-set comparison contract regression.
 * Intended only for a future normal Scion Foundation acceptance run after
 * implementation review. Does not access files, app state, real data,
 * processes, external services, or low-level interfaces.
 */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "Foundation ordered set line %d: %s\n", __LINE__, #__VA_ARGS__); return NO; } } while (0)

static BOOL verifyRelations(void) {
    NSMutableString *alpha = [NSMutableString stringWithString:@"alpha"];
    NSMutableString *equalAlpha = [NSMutableString stringWithString:@"alpha"];
    CHECK(alpha != equalAlpha && [alpha isEqual:equalAlpha] && [alpha hash] == [equalAlpha hash]);

    NSOrderedSet *a = [NSOrderedSet orderedSetWithArray:@[alpha, @"beta", equalAlpha, @"gamma"]];
    NSOrderedSet *equal = [NSOrderedSet orderedSetWithArray:@[equalAlpha, @"beta", @"gamma"]];
    NSOrderedSet *reordered = [NSOrderedSet orderedSetWithArray:@[@"gamma", @"beta", equalAlpha]];
    NSOrderedSet *smaller = [NSOrderedSet orderedSetWithArray:@[@"gamma", equalAlpha]];
    NSOrderedSet *partial = [NSOrderedSet orderedSetWithArray:@[@"beta", @"delta"]];
    NSOrderedSet *disjoint = [NSOrderedSet orderedSetWithObject:@"delta"];
    NSOrderedSet *empty = [NSOrderedSet orderedSet];
    NSOrderedSet *otherEmpty = [NSOrderedSet orderedSet];

    // Existing ordered-set construction removes equal duplicate values and
    // preserves the original order of the surviving members.
    CHECK(a.count == 3 && a[0] == alpha && [a[1] isEqual:@"beta"] && [a[2] isEqual:@"gamma"]);
    CHECK([a respondsToSelector:@selector(isEqualToOrderedSet:)]);
    CHECK([a respondsToSelector:@selector(isSubsetOfOrderedSet:)]);
    CHECK([a respondsToSelector:@selector(intersectsOrderedSet:)]);
    CHECK([a respondsToSelector:@selector(isSubsetOfSet:)]);
    CHECK([a respondsToSelector:@selector(intersectsSet:)]);

    // Content equality is order-sensitive, value-based and reflexive.
    CHECK(a != equal && [a isEqualToOrderedSet:equal] && [equal isEqualToOrderedSet:a]);
    CHECK([a isEqual:equal] && [equal isEqual:a]);
    CHECK([a isEqual:a] && [a isEqualToOrderedSet:a]);
    CHECK([a hash] == [equal hash]); // no fixed numerical hash value stipulated
    CHECK(![a isEqualToOrderedSet:reordered] && ![a isEqual:reordered]);
    CHECK(![a isEqualToOrderedSet:smaller] && ![a isEqualToOrderedSet:partial]);
    CHECK([empty isEqualToOrderedSet:otherEmpty] && [empty isEqual:otherEmpty]);
    CHECK([empty hash] == [otherEmpty hash]);
    CHECK(![a isEqual:@[alpha, @"beta", @"gamma"]]);
    CHECK(![a isEqual:[NSSet setWithArray:@[alpha, @"beta", @"gamma"]]]);
    // Ordinary dictionaries rely on equal keys having equal hashes. Only
    // immutable ordered sets are used as keys; no mutation of a dictionary key.
    NSDictionary *map = [NSDictionary dictionaryWithObject:@"ordered value" forKey:a];
    CHECK([[map objectForKey:equal] isEqual:@"ordered value"]);
    CHECK([map objectForKey:reordered] == nil);
    puts("FOUNDATION ORDERED SET EQUALITY OK: value/order, equal-distinct objects, duplicate, hash and dictionary key");

    // Relationship operations test membership, not sequence alignment.
    CHECK([a isSubsetOfOrderedSet:reordered] && [reordered isSubsetOfOrderedSet:a]);
    CHECK([smaller isSubsetOfOrderedSet:a] && ![a isSubsetOfOrderedSet:smaller]);
    CHECK(![a isSubsetOfOrderedSet:partial] && ![partial isSubsetOfOrderedSet:a]);
    CHECK([empty isSubsetOfOrderedSet:a] && [empty isSubsetOfOrderedSet:otherEmpty]);
    CHECK(![a isSubsetOfOrderedSet:empty]);
    CHECK([a intersectsOrderedSet:reordered] && [a intersectsOrderedSet:partial] && [partial intersectsOrderedSet:a]);
    CHECK(![a intersectsOrderedSet:disjoint] && ![disjoint intersectsOrderedSet:a]);
    CHECK(![empty intersectsOrderedSet:a] && ![a intersectsOrderedSet:empty]);
    CHECK(![empty intersectsOrderedSet:otherEmpty]);
    puts("FOUNDATION ORDERED SET RELATIONS OK: subset direction, order independence, intersection, disjoint and empty");

    NSSet *all = [NSSet setWithArray:@[@"extra", @"gamma", equalAlpha, @"beta"]];
    NSSet *some = [NSSet setWithObject:@"beta"];
    NSSet *none = [NSSet setWithObject:@"delta"];
    NSSet *emptySet = [NSSet set];
    CHECK([a isSubsetOfSet:all] && ![a isSubsetOfSet:some] && ![a isSubsetOfSet:none]);
    CHECK([empty isSubsetOfSet:all] && [empty isSubsetOfSet:emptySet] && ![a isSubsetOfSet:emptySet]);
    CHECK([a intersectsSet:all] && [a intersectsSet:some] && ![a intersectsSet:none]);
    CHECK(![a intersectsSet:emptySet] && ![empty intersectsSet:all]);
    puts("FOUNDATION ORDERED SET UNORDERED RELATIONS OK: NSSet overloads, partial/disjoint and empty");

    // Mutable collection has the same value semantics, but an immutable
    // snapshot should keep its original membership/order after mutation.
    NSMutableOrderedSet *mutable = [NSMutableOrderedSet orderedSetWithArray:@[equalAlpha, @"beta", @"gamma"]];
    NSOrderedSet *snapshot = [[mutable copy] autorelease];
    CHECK([mutable isEqual:a] && [a isEqual:mutable] && [mutable hash] == [a hash]);
    CHECK(snapshot != mutable && ![snapshot isKindOfClass:[NSMutableOrderedSet class]] && [snapshot isEqual:a]);
    [mutable addObject:@"delta"];
    [mutable removeObject:@"beta"];
    CHECK(mutable.count == 3 && [mutable containsObject:@"delta"] && ![mutable containsObject:@"beta"]);
    CHECK(![mutable isEqual:a] && ![mutable isEqual:snapshot]);
    CHECK([snapshot isEqual:a] && snapshot.count == 3 && [snapshot[1] isEqual:@"beta"]);
    CHECK(![snapshot isSubsetOfOrderedSet:mutable] && ![mutable isSubsetOfOrderedSet:snapshot]);
    CHECK([snapshot intersectsOrderedSet:mutable]);
    puts("FOUNDATION ORDERED SET MUTABLE SNAPSHOT OK: equality/hash, independent copy, changed membership");
    return YES;
}

int main(void) {
    @autoreleasepool {
        if (!verifyRelations()) return 1;
        puts("FOUNDATION ORDERED SET COMPARISONS OK: ordered equality, hash and membership relationships");
        return 0;
    }
}
