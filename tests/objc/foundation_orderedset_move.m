/* Preserve stable object ordering and identity when moving selected rows
 * in a mutable ordered collection. The reference removes descending original
 * indexes, then inserts selected objects in ascending source order. */
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/orderedmove.h"
#endif
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
static size_t select_indices(size_t n,unsigned mask,size_t *selected) {
    size_t k=0;
    for(size_t i=0;i<n;++i)if(mask&(1u<<i))selected[k++]=i;
    return k;
}
static void reference(size_t n,const size_t *selected,size_t k,size_t dest,size_t *out) {
    for(size_t i=0;i<n;++i)out[i]=i;
    size_t remaining=n;
    for(size_t j=k;j>0;--j) {
        size_t index=selected[j-1];
        memmove(out+index,out+index+1,(remaining-index-1)*sizeof *out);
        --remaining;
    }
    memmove(out+dest+k,out+dest,(remaining-dest)*sizeof *out);
    memcpy(out+dest,selected,k*sizeof *out);
}
#ifndef __OBJC__
int main(void) {
    unsigned checks=0;
    for(size_t n=0;n<=11;++n)for(unsigned mask=0;mask<(1u<<n);++mask) {
        size_t selected[12],actual[12],expected[12],k=select_indices(n,mask,selected);
        for(size_t dest=0;dest<=n-k;++dest) {
            reference(n,selected,k,dest,expected);
            CHECK(mw_ordered_move(n,selected,k,dest,actual)&&!memcmp(actual,expected,n*sizeof *actual));++checks;
        }
    }
    size_t out[5];
    CHECK(!mw_ordered_move(5,(size_t[]){1,3},2,4,out));
    CHECK(!mw_ordered_move(5,(size_t[]){1,5},2,0,out));
    CHECK(!mw_ordered_move(5,(size_t[]){2,2},2,0,out));
    CHECK(!mw_ordered_move(5,(size_t[]){4,1},2,0,out));
    printf("PASS %u stable ordered-move reference cases and four invalid selections\n",checks);
    return 0;
}
#else
int main(void) {
    @autoreleasepool {
        unsigned checks=0;
        for(size_t n=0;n<=7;++n) {
            NSMutableArray *items=[NSMutableArray array];
            for(size_t i=0;i<n;++i)[items addObject:[NSString stringWithFormat:@"item-%lu",(unsigned long)i]];
            for(unsigned mask=0;mask<(1u<<n);++mask) {
                @autoreleasepool {
                    size_t selected[8],expected[8],k=select_indices(n,mask,selected);
                    NSMutableIndexSet *indexes=[NSMutableIndexSet indexSet];
                    for(size_t i=0;i<k;++i)[indexes addIndex:selected[i]];
                    for(size_t dest=0;dest<=n-k;++dest) {
                        reference(n,selected,k,dest,expected);
                        NSMutableOrderedSet *set=[NSMutableOrderedSet orderedSetWithArray:items];
                        [set moveObjectsAtIndexes:indexes toIndex:dest];
                        CHECK([set count]==n && [indexes count]==k);
                        for(size_t i=0;i<n;++i) {
                            id item=[items objectAtIndex:expected[i]];
                            CHECK([set objectAtIndex:i]==item && [set indexOfObject:item]==i);
                        }
                        ++checks;
                    }
                }
            }
        }
        NSArray *items=@[@"a",@"b",@"c",@"d",@"e"];
        NSMutableOrderedSet *set=[NSMutableOrderedSet orderedSetWithArray:items];
        NSMutableIndexSet *indexes=[NSMutableIndexSet indexSetWithIndex:1];[indexes addIndex:3];
        [set moveObjectsAtIndexes:indexes toIndex:2];
        CHECK(([[set array] isEqualToArray:@[@"a",@"c",@"b",@"d",@"e"]]));
        [set exchangeObjectAtIndex:0 withObjectAtIndex:4];
        CHECK(([[set array] isEqualToArray:@[@"e",@"c",@"b",@"d",@"a"]]));
        [set exchangeObjectAtIndex:2 withObjectAtIndex:2];
        NSArray *before=[set array];
        unsigned caught=0;
        @try{[set moveObjectsAtIndexes:indexes toIndex:4];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        @try{[set moveObjectsAtIndexes:[NSIndexSet indexSetWithIndex:5] toIndex:0];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        @try{[set moveObjectsAtIndexes:nil toIndex:0];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{[set exchangeObjectAtIndex:0 withObjectAtIndex:5];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        CHECK(caught==4 && [[set array] isEqualToArray:before]);
        CHECK(([items isEqualToArray:@[@"a",@"b",@"c",@"d",@"e"]]));
        printf("PASS foundation-orderedset-move: %u stable public reorders, exchanges, and invalid selections\n",checks);
    }
    return 0;
}
#endif
