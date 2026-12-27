/* The host build (-x c) runs the exact production binary search against an
 * independent linear range oracle. The guest build exercises NSArray public
 * APIs and pure pathname strings; it never opens files or a real app. */
#include <stddef.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#define NOT_FOUND ((size_t)NSNotFound)
_Static_assert(NSBinarySearchingFirstEqual==(1UL<<8), "first-equal ABI");
_Static_assert(NSBinarySearchingLastEqual==(1UL<<9), "last-equal ABI");
_Static_assert(NSBinarySearchingInsertionIndex==(1UL<<10), "insertion ABI");
#else
#include "../../src/foundation/arraysorted.h"
#define NOT_FOUND MW_ARRAY_NO_INDEX
#endif
#define COUNT(a) (sizeof(a)/sizeof((a)[0]))
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
typedef struct {
    const int *values; size_t count, low, high; bool descending;
    int target; unsigned calls; bool synthetic;
} Search;
typedef struct { size_t first, last, gap; } Answer;

static int compare_values(int a, int b, bool descending) {
    return descending ? (a<b)-(a>b) : (a>b)-(a<b);
}
/* Independent O(n) reference, retaining first / last equal and first
 * strictly greater index in the chosen comparator ordering. */
static Answer linear_reference(Search s) {
    Answer a={NOT_FOUND, NOT_FOUND, s.high};
    for(size_t i=s.low;i<s.high;i++) {
        int relation=compare_values(s.values[i],s.target,s.descending);
        if(!relation) {
            if(a.first==NOT_FOUND)a.first=i;
            a.last=i;
        } else if(relation>0 && a.gap==s.high) a.gap=i;
    }
    return a;
}
static bool acceptable(Answer a, size_t got, unsigned option, bool insertion) {
    if(a.first==NOT_FOUND)return got==(insertion?a.gap:NOT_FOUND);
    if(option==1)return got==a.first;
    if(option==2)return got==a.last+(insertion?1:0);
    return got>=a.first && got<=a.last+(insertion?1:0);
}

#ifndef __OBJC__
static int compare_at(const void *opaque, size_t index) {
    Search *s=(Search *)opaque;
    if(index<s->low || index>=s->high) {
        fprintf(stderr,"comparison outside requested range: %zu\n",index);
        abort();
    }
    ++s->calls;
    int value=s->synthetic?(int)(index/4):s->values[index];
    return compare_values(value,s->target,s->descending);
}
#else
static NSBinarySearchingOptions guest_option(unsigned option, bool insertion) {
    return (option==1?NSBinarySearchingFirstEqual:option==2?NSBinarySearchingLastEqual:0)
        | (insertion?NSBinarySearchingInsertionIndex:0);
}
#endif

static int matrix(void) {
    static const int ascending[]={-3,-3,0,2,2,2,6,10};
    static const int descending[]={10,6,2,2,2,0,-3,-3};
    static const int equal[]={2,2,2,2};
    static const int one[]={4};
    const Search examples[]={
        {ascending,COUNT(ascending),0,0,false,0,0,false},
        {descending,COUNT(descending),0,0,true,0,0,false},
        {equal,COUNT(equal),0,0,false,0,0,false},
        {one,1,0,0,false,0,0,false},
        {one,0,0,0,false,0,0,false}
    };
    unsigned tested=0;
    for(size_t k=0;k<COUNT(examples);k++) {
        Search s=examples[k];
#ifdef __OBJC__
        @autoreleasepool {
        NSMutableArray *arr=[NSMutableArray array];
        for(size_t i=0;i<s.count;i++)[arr addObject:[NSNumber numberWithInt:s.values[i]]];
        NSArray *a=[NSArray arrayWithArray:arr];
#endif
        for(s.low=0;s.low<=s.count;s.low++) for(s.high=s.low;s.high<=s.count;s.high++)
        for(s.target=-5;s.target<=12;s.target++) {
            Answer expected=linear_reference(s);
#ifdef __OBJC__
            BOOL descendingOrder=s.descending;
            NSNumber *target=[NSNumber numberWithInt:s.target];
            NSComparator cmp=^NSComparisonResult(id lhs,id rhs){
                return (NSComparisonResult)compare_values([lhs intValue],[rhs intValue],descendingOrder);
            };
#endif
            for(unsigned option=0;option<=2;option++) for(unsigned ins=0;ins<=1;ins++) {
#ifdef __OBJC__
                size_t got=[a indexOfObject:target inSortedRange:NSMakeRange(s.low,s.high-s.low)
                    options:guest_option(option,ins) usingComparator:cmp];
#else
                s.calls=0;
                size_t got=mw_array_sorted_search(&s,compare_at,s.low,s.high-s.low,option==2,ins);
                CHECK(s.calls<=6);
#endif
                if(!acceptable(expected,got,option,ins)) {
                    printf("FAIL sample=%zu range=[%zu,%zu) key=%d option=%u insert=%u got=%zu\n",k,s.low,s.high,s.target,option,ins,got);
                    return 1;
                }
                ++tested;
            }
        }
#ifdef __OBJC__
        }
#endif
    }
    printf("PASS %u sorted-range cases across 5 arrays and 6 legal option combinations\n",tested);
    return 0;
}

#ifdef __OBJC__
@interface SyntheticSortedArray : NSArray
@end
@implementation SyntheticSortedArray
- (NSUInteger)count { return 65536; }
- (id)objectAtIndex:(NSUInteger)i { return [NSNumber numberWithUnsignedInteger:i/4]; }
@end
#endif

static int logarithmic(void) {
    /* A virtual sorted array of 65,536 items in groups of four, no backing
     * allocation. Restrict search to an internal range. A linear scan would
     * violate the explicit comparison-count bound by a large margin. */
    const size_t lo=123, hi=65001;
#ifdef __OBJC__
    SyntheticSortedArray *a=[[[SyntheticSortedArray alloc] init] autorelease];
    __block unsigned calls=0;
    NSUInteger got=[a indexOfObject:@12345 inSortedRange:NSMakeRange(lo,hi-lo)
        options:NSBinarySearchingLastEqual|NSBinarySearchingInsertionIndex
        usingComparator:^NSComparisonResult(id lhs,id rhs){++calls;return [lhs compare:rhs];}];
#else
    Search s={NULL,65536,lo,hi,false,12345,0,true};
    size_t got=mw_array_sorted_search(&s,compare_at,lo,hi-lo,true,true);
    unsigned calls=s.calls;
#endif
    CHECK(got==49384 && calls<=17 && calls>0);
    printf("PASS logarithmic virtual-array lookup: %u comparisons\n",calls);
    return 0;
}

#ifdef __OBJC__
static int path_strings(void) {
    NSArray *names=@[@"index.html",@"src/main.ts",@"src/util.ts",@"src/readme.md",@"archive.tar.gz",@"nodot",@"src/a.ts.txt",@"src/main.ts"];
    CHECK(([[names pathsMatchingExtensions:@[@"ts",@"html"]] isEqualToArray:@[@"index.html",@"src/main.ts",@"src/util.ts",@"src/main.ts"]]));
    CHECK([[names pathsMatchingExtensions:@[@"gz"]] isEqualToArray:@[@"archive.tar.gz"]]);
    CHECK([[names pathsMatchingExtensions:@[@"json"]] count]==0);
    CHECK([[names pathsMatchingExtensions:@[]] count]==0);
    CHECK([[@[] pathsMatchingExtensions:@[@"ts"]] count]==0);
    NSArray *components=@[@"src/main.ts",@"README.md",@"café"];
    CHECK(([[ @"/project" stringsByAppendingPaths:components] isEqualToArray:@[@"/project/src/main.ts",@"/project/README.md",@"/project/café"]]));
    CHECK(([[ @"/project/" stringsByAppendingPaths:components] isEqualToArray:@[@"/project/src/main.ts",@"/project/README.md",@"/project/café"]]));
    CHECK(([[ @"/" stringsByAppendingPaths:components] isEqualToArray:@[@"/src/main.ts",@"/README.md",@"/café"]]));
    CHECK([[ @"" stringsByAppendingPaths:components] isEqualToArray:components]);
    CHECK([[ @"workspace" stringsByAppendingPaths:@[]] count]==0);
    puts("PASS 10 pure pathname-string cases");
    return 0;
}
static int invalid_arguments(void) {
    NSArray *a=@[@1,@2,@3];
    NSComparator cmp=^NSComparisonResult(id lhs,id rhs){return [lhs compare:rhs];};
    unsigned caught=0;
    @try { [a indexOfObject:@2 inSortedRange:NSMakeRange(1,3) options:0 usingComparator:cmp]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    @try { [a indexOfObject:@2 inSortedRange:NSMakeRange(1,(NSUInteger)-1) options:0 usingComparator:cmp]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    @try { [a indexOfObject:nil inSortedRange:NSMakeRange(0,3) options:0 usingComparator:cmp]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught; }
    @try { [a indexOfObject:@2 inSortedRange:NSMakeRange(0,3) options:0 usingComparator:nil]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught; }
    @try { [a indexOfObject:@2 inSortedRange:NSMakeRange(0,3)
        options:NSBinarySearchingFirstEqual|NSBinarySearchingLastEqual usingComparator:cmp]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught; }
    CHECK(caught==5);
    puts("PASS 5 public invalid-input exception cases");
    return 0;
}
#endif

int main(void) {
#ifdef __OBJC__
    @autoreleasepool {
        if(matrix()||logarithmic()||path_strings()||invalid_arguments())return 1;
        puts("PASS foundation-array-sorted-search");
    }
#else
    if(matrix()||logarithmic())return 1;
    puts("PASS sorted-range host algorithm");
#endif
    return 0;
}
