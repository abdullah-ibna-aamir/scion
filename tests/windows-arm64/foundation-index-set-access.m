// Ordinary NSIndexSet synchronous range and index enumeration; valid ranges only.
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"INDEXSET ACCESS FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;} } while(0)
static BOOL range_at(NSArray *values, NSUInteger i, NSUInteger loc, NSUInteger length) {
    return i < values.count && NSEqualRanges([values[i] rangeValue],NSMakeRange(loc,length));
}
int main(void){@autoreleasepool{
    NSMutableIndexSet *mutable=[NSMutableIndexSet indexSet];
    [mutable addIndexesInRange:NSMakeRange(8,3)];[mutable addIndex:15];[mutable addIndexesInRange:NSMakeRange(2,3)];
    NSIndexSet *set=[[mutable copy] autorelease], *empty=[NSIndexSet indexSet];
    CHECK(set.count==7 && set.firstIndex==2 && set.lastIndex==15);
    NSMutableArray *seen=[NSMutableArray array];
    [set enumerateIndexesWithOptions:0 usingBlock:^(NSUInteger i,BOOL *stop){[seen addObject:@(i)];}];
    CHECK([seen isEqualToArray:@[@2,@3,@4,@8,@9,@10,@15]]);
    [seen removeAllObjects];
    [set enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger i,BOOL *stop){[seen addObject:@(i)];}];
    CHECK([seen isEqualToArray:@[@15,@10,@9,@8,@4,@3,@2]]);
    [seen removeAllObjects];
    [set enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger i,BOOL *stop){[seen addObject:@(i)];if(seen.count==2)*stop=YES;}];
    CHECK([seen isEqualToArray:@[@15,@10]]);
    [seen removeAllObjects];
    [empty enumerateIndexesWithOptions:0 usingBlock:^(NSUInteger i,BOOL *stop){[seen addObject:@(i)];}];
    CHECK(seen.count==0);
    puts("INDEXSET ACCESS INDEX ENUMERATION OK");

    void (^recordRange)(NSRange,BOOL *)=^(NSRange r,BOOL *stop){[seen addObject:[NSValue valueWithRange:r]];};
    [set enumerateRangesWithOptions:0 usingBlock:recordRange];
    CHECK(seen.count==3 && range_at(seen,0,2,3)&&range_at(seen,1,8,3)&&range_at(seen,2,15,1));
    [seen removeAllObjects];
    [set enumerateRangesWithOptions:NSEnumerationReverse usingBlock:recordRange];
    CHECK(seen.count==3 && range_at(seen,0,15,1)&&range_at(seen,1,8,3)&&range_at(seen,2,2,3));
    [seen removeAllObjects];
    [set enumerateRangesWithOptions:NSEnumerationReverse usingBlock:^(NSRange r,BOOL *stop){[seen addObject:[NSValue valueWithRange:r]];*stop=YES;}];
    CHECK(seen.count==1 && range_at(seen,0,15,1));
    [seen removeAllObjects];
    [set enumerateRangesInRange:NSMakeRange(3,7) options:0 usingBlock:recordRange];
    CHECK(seen.count==2 && range_at(seen,0,3,2)&&range_at(seen,1,8,2));
    [seen removeAllObjects];
    [set enumerateRangesInRange:NSMakeRange(3,7) options:NSEnumerationReverse usingBlock:recordRange];
    CHECK(seen.count==2 && range_at(seen,0,8,2)&&range_at(seen,1,3,2));
    [seen removeAllObjects];
    [set enumerateRangesInRange:NSMakeRange(3,7) options:0 usingBlock:^(NSRange r,BOOL *stop){[seen addObject:[NSValue valueWithRange:r]];*stop=YES;}];
    CHECK(seen.count==1 && range_at(seen,0,3,2));
    [seen removeAllObjects];
    [set enumerateRangesInRange:NSMakeRange(5,2) options:0 usingBlock:recordRange];
    [set enumerateRangesInRange:NSMakeRange(0,0) options:NSEnumerationReverse usingBlock:recordRange];
    [empty enumerateRangesWithOptions:0 usingBlock:recordRange];
    CHECK(seen.count==0);
    puts("INDEXSET ACCESS RANGE CLIPPING AND ORDER OK");

    BOOL (^even)(NSUInteger,BOOL *)=^BOOL(NSUInteger i,BOOL *stop){return !(i&1);};
    CHECK([set indexWithOptions:0 passingTest:even]==2);
    CHECK([set indexWithOptions:NSEnumerationReverse passingTest:even]==10);
    CHECK([set indexInRange:NSMakeRange(3,7) options:0 passingTest:even]==4);
    CHECK([set indexInRange:NSMakeRange(3,7) options:NSEnumerationReverse passingTest:even]==8);
    CHECK([set indexWithOptions:0 passingTest:^BOOL(NSUInteger i,BOOL *stop){return i==99;}]==NSNotFound);
    [seen removeAllObjects];
    CHECK([set indexWithOptions:0 passingTest:^BOOL(NSUInteger i,BOOL *stop){[seen addObject:@(i)];*stop=YES;return NO;}]==NSNotFound);
    CHECK([seen isEqualToArray:@[@2]]);
    [seen removeAllObjects];
    CHECK([set indexInRange:NSMakeRange(3,7) options:NSEnumerationReverse passingTest:^BOOL(NSUInteger i,BOOL *stop){[seen addObject:@(i)];*stop=YES;return NO;}]==NSNotFound);
    CHECK([seen isEqualToArray:@[@9]]);
    [seen removeAllObjects];
    CHECK([set indexInRange:NSMakeRange(3,7) options:NSEnumerationReverse passingTest:^BOOL(NSUInteger i,BOOL *stop){[seen addObject:@(i)];if(!(i&1)){*stop=YES;return YES;}return NO;}]==8);
    CHECK([seen isEqualToArray:@[@9,@8]]);
    [seen removeAllObjects];
    CHECK([set indexInRange:NSMakeRange(4,0) options:NSEnumerationReverse passingTest:^BOOL(NSUInteger i,BOOL *stop){[seen addObject:@(i)];return YES;}]==NSNotFound && seen.count==0);
    CHECK([empty indexWithOptions:NSEnumerationReverse passingTest:even]==NSNotFound);
    puts("INDEXSET ACCESS PREDICATE STOP AND FIRST MATCH OK");
    CHECK(set.count==7 && [set isEqualToIndexSet:mutable]);
    [seen removeAllObjects];[set enumerateIndexesWithOptions:0 usingBlock:^(NSUInteger i,BOOL *stop){[seen addObject:@(i)];}];
    CHECK([seen isEqualToArray:@[@2,@3,@4,@8,@9,@10,@15]]);
    puts("FOUNDATION INDEX SET ACCESS OK");return 0;
}}
