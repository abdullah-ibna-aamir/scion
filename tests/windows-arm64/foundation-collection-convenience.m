/*
 * Test-only public Foundation collection conveniences, using in-memory
 * synthetic values. Intended for a normal future Scion guest Foundation
 * acceptance run after the proposed methods are implemented in Scion.
 * No file access, app state, real data, external service or host invocation.
 */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "Foundation collections line %d: %s\n", __LINE__, #__VA_ARGS__); return NO; } } while (0)

static BOOL raisesRange(void (^operation)(void)) {
    @try {
        operation();
        return NO;
    } @catch (NSException *e) {
        return [e.name isEqualToString:NSRangeException];
    }
}

/* Symmetric equality with a counter establishes the documented direction
 * of isEqual: without relying on an asymmetric or defective comparator. */
@interface CollectionEqualityProbe : NSObject {
@public NSInteger value; NSUInteger comparisons;
}
- (instancetype)initWithValue:(NSInteger)v;
@end
@implementation CollectionEqualityProbe
- (instancetype)initWithValue:(NSInteger)v { if ((self = [super init])) value = v; return self; }
- (BOOL)isEqual:(id)o {
    comparisons++;
    return [o isKindOfClass:[CollectionEqualityProbe class]] && ((CollectionEqualityProbe *)o)->value == value;
}
- (NSUInteger)hash { return (NSUInteger)value; }
@end

static BOOL verifyArray(void) {
    // Equal values deliberately represented by separate mutable string
    // instances; the common/subset results should preserve receiver identity.
    NSMutableString *firstBeta = [NSMutableString stringWithString:@"beta"];
    NSMutableString *secondBeta = [NSMutableString stringWithString:@"beta"];
    NSMutableString *probeBeta = [NSMutableString stringWithString:@"beta"];
    CHECK(firstBeta != secondBeta && secondBeta != probeBeta && firstBeta != probeBeta &&
          [firstBeta isEqual:probeBeta] && [secondBeta isEqual:probeBeta]);
    NSArray *a = @[@"alpha", firstBeta, @"gamma", secondBeta, @"omega"];
    NSMutableArray *mutable = [NSMutableArray arrayWithArray:a];

    CHECK([a respondsToSelector:@selector(firstObjectCommonWithArray:)]);
    CHECK([a respondsToSelector:@selector(objectsAtIndexes:)]);
    CHECK([a respondsToSelector:@selector(indexOfObject:inRange:)]);
    // 'gamma' is encountered first in the OTHER array, but 'beta' is first
    // in the RECEIVER. Return the receiver's firstBeta, not probeBeta.
    CHECK([a firstObjectCommonWithArray:@[@"gamma", probeBeta]] == firstBeta);
    CHECK([mutable firstObjectCommonWithArray:@[@"gamma", probeBeta]] == firstBeta);
    CHECK([a firstObjectCommonWithArray:@[@"unrelated"]] == nil);
    CHECK([[NSArray array] firstObjectCommonWithArray:a] == nil);
    CHECK([a firstObjectCommonWithArray:[NSArray array]] == nil);
    puts("FOUNDATION COLLECTION COMMON OK: receiver order, equality, identity and empty");

    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    [indexes addIndex:4]; [indexes addIndex:1]; [indexes addIndex:3]; [indexes addIndex:1];
    NSArray *chosen = [mutable objectsAtIndexes:indexes];
    CHECK(chosen != nil && chosen.count == 3 && ![chosen isKindOfClass:[NSMutableArray class]]);
    CHECK(chosen[0] == firstBeta && chosen[1] == secondBeta && chosen[2] == a[4]);
    NSArray *emptySubset = [a objectsAtIndexes:[NSIndexSet indexSet]];
    CHECK(emptySubset != nil && emptySubset.count == 0);
    // Collection snapshot contains the selected objects, not a live view of
    // the source or a copied set of the objects.
    [mutable replaceObjectAtIndex:1 withObject:@"replaced"];
    [indexes removeAllIndexes];
    CHECK(chosen.count == 3 && chosen[0] == firstBeta && chosen[1] == secondBeta);
    CHECK(raisesRange(^{ (void)[a objectsAtIndexes:[NSIndexSet indexSetWithIndex:a.count]]; }));
    // The API explicitly documents nil as a range exception; obtain a nil
    // through an ordinary missing dictionary lookup rather than a literal
    // passed to a nonnull-annotated argument.
    NSIndexSet *missingIndexes = [[NSDictionary dictionary] objectForKey:@"not present"];
    CHECK(raisesRange(^{ (void)[a objectsAtIndexes:missingIndexes]; }));
    puts("FOUNDATION COLLECTION SUBSET OK: ascending distinct indexes, immutable snapshot, documented range errors");

    CHECK([a indexOfObject:probeBeta inRange:NSMakeRange(0, a.count)] == 1);
    CHECK([a indexOfObject:probeBeta inRange:NSMakeRange(2, 3)] == 3); // full index, not relative
    CHECK([a indexOfObject:probeBeta inRange:NSMakeRange(2, 1)] == NSNotFound);
    CHECK([a indexOfObject:@"missing" inRange:NSMakeRange(0, a.count)] == NSNotFound);
    CHECK([a indexOfObject:probeBeta inRange:NSMakeRange(a.count, 0)] == NSNotFound);
    CHECK([[NSArray array] indexOfObject:probeBeta inRange:NSMakeRange(0, 0)] == NSNotFound);
    CHECK(raisesRange(^{ (void)[a indexOfObject:probeBeta inRange:NSMakeRange(a.count, 1)]; }));
    CHECK(raisesRange(^{ (void)[a indexOfObject:probeBeta inRange:NSMakeRange(a.count + 1, 0)]; }));
    CHECK([mutable indexOfObject:probeBeta inRange:NSMakeRange(0, mutable.count)] == 3);
    CHECK(raisesRange(^{ (void)[a indexOfObject:probeBeta inRange:NSMakeRange(1, NSUIntegerMax)]; }));
    CHECK(raisesRange(^{ (void)[a indexOfObject:probeBeta inRange:NSMakeRange(NSUIntegerMax, 0)]; }));
    CollectionEqualityProbe *needle = [[[CollectionEqualityProbe alloc] initWithValue:2] autorelease];
    CollectionEqualityProbe *wrong = [[[CollectionEqualityProbe alloc] initWithValue:1] autorelease];
    CollectionEqualityProbe *matching = [[[CollectionEqualityProbe alloc] initWithValue:2] autorelease];
    NSArray *probes = @[wrong, matching];
    needle->comparisons = wrong->comparisons = matching->comparisons = 0;
    CHECK([probes indexOfObject:needle inRange:NSMakeRange(0,2)] == 1);
    CHECK(needle->comparisons == 2 && wrong->comparisons == 0 && matching->comparisons == 0);
    puts("FOUNDATION COLLECTION RANGE SEARCH OK: lowest equal index, bounded range, missing and invalid ranges");
    return YES;
}

static BOOL verifyDictionary(void) {
    NSMutableString *title = [NSMutableString stringWithString:@"draft"];
    NSObject *marker = [NSObject new];
    id nullValue = [NSNull null];
    NSNumber *number = [NSNumber numberWithInt:7];
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithDictionary:@{
        @"title": title, @"null": nullValue, @"number": number
    }];
    CHECK([dict respondsToSelector:@selector(objectsForKeys:notFoundMarker:)]);
    NSMutableArray *keys = [NSMutableArray arrayWithArray:@[@"title", @"missing", @"null", @"title", @"number", @"also missing"]];
    NSArray *result = [dict objectsForKeys:keys notFoundMarker:marker];
    CHECK(result != nil && result.count == 6 && ![result isKindOfClass:[NSMutableArray class]]);
    CHECK(result[0] == title && result[1] == marker && result[2] == nullValue &&
          result[3] == title && result[4] == number && result[5] == marker);
    NSArray *none = [dict objectsForKeys:[NSArray array] notFoundMarker:marker];
    CHECK(none != nil && none.count == 0);
    NSArray *allMissing = [[NSDictionary dictionary] objectsForKeys:@[@"x", @"y"] notFoundMarker:marker];
    CHECK(allMissing.count == 2 && allMissing[0] == marker && allMissing[1] == marker);
    // Changing the source dictionary and requested keys after the call does
    // not change the returned ordered snapshot.
    [dict setObject:@"new" forKey:@"title"];
    [keys removeAllObjects];
    CHECK(result.count == 6 && result[0] == title && result[3] == title && result[1] == marker);
    puts("FOUNDATION COLLECTION DICTIONARY OK: ordered/duplicate keys, present null, marker identity and snapshot");
    return YES;
}

int main(void) {
    @autoreleasepool {
        if (!verifyArray() || !verifyDictionary()) return 1;
        puts("FOUNDATION COLLECTION CONVENIENCE OK: selection, search, common object and bulk dictionary lookup");
        return 0;
    }
}
