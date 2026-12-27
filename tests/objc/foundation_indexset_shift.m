/* Selection indexes after row insert/delete operations. Host exercises the
 * actual range helper using an independent per-index reference. Guest
 * exercises public NSMutableIndexSet editing and compact range traversal. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/indexshift.h"
#endif
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)

/* Reference: assign each selected original row its new index. Deletion
 * removes the preceding rows and then slides the remaining suffix. */
static unsigned oracle(unsigned mask, int width, int start, int delta) {
    unsigned expected = 0;
    for (int i=0; i<width; ++i) {
        if (!(mask & (1u << i))) continue;
        if (delta<0 && i<start && start-i<=-delta) continue;
        int newIndex = i<start ? i : i+delta;
        if (newIndex>=0) expected |= 1u << newIndex;
    }
    return expected;
}
#ifndef __OBJC__
int main(void) {
    unsigned tests=0;
    for (unsigned mask=0; mask<256; ++mask) {
        MWIndexShiftSpan input[8];size_t count=0;
        for (size_t i=0; i<8;) {
            if (!(mask & (1u<<i))) { ++i; continue; }
            size_t lo=i;
            do { ++i; } while (i<8 && (mask&(1u<<i)));
            input[count++]=(MWIndexShiftSpan){lo,i-lo};
        }
        for (int start=0; start<=8; ++start) for (int delta=-8; delta<=8; ++delta) {
            MWIndexShiftSpan out[9]; size_t n=0;
            CHECK(mw_index_shift_ranges(input,count,out,9,PTRDIFF_MAX,(size_t)start,delta,&n));
            unsigned actual=0;
            for (size_t j=0;j<n;++j) {
                CHECK(out[j].length>0 && out[j].location+out[j].length<=16);
                if (j) CHECK(out[j-1].location+out[j-1].length<out[j].location);
                for (size_t i=out[j].location;i<out[j].location+out[j].length;++i) actual|=1u<<i;
            }
            CHECK(actual==oracle(mask,8,start,delta));++tests;
        }
    }
    MWIndexShiftSpan huge={1,1000000000},out[2];size_t n=0;
    CHECK(mw_index_shift_ranges(&huge,1,out,2,PTRDIFF_MAX,123456789,7,&n));
    CHECK(n==2 && out[0].location==1 && out[0].length==123456788 &&
          out[1].location==123456796 && out[1].length==876543212);
    MWIndexShiftSpan end={PTRDIFF_MAX-4,4};
    CHECK(!mw_index_shift_ranges(&end,1,out,2,PTRDIFF_MAX,PTRDIFF_MAX-4,1,&n));
    CHECK(mw_index_shift_ranges(&end,1,out,2,PTRDIFF_MAX,0,PTRDIFF_MIN,&n) && n==0);
    CHECK(!mw_index_shift_ranges(&huge,1,out,1,PTRDIFF_MAX,123456789,7,&n));
    printf("PASS %u independent index-shift scenarios and four compact/boundary cases\n",tests);
    return 0;
}
#else
int main(void) {
    @autoreleasepool {
        unsigned tests=0;
        for (unsigned mask=0;mask<64;++mask) {
            @autoreleasepool {
                NSMutableIndexSet *base=[NSMutableIndexSet indexSet];
                for (unsigned i=0;i<6;++i) if(mask&(1u<<i)) [base addIndex:i];
                for(int start=0;start<=6;++start)for(int delta=-start;delta<=3;++delta) {
                    NSMutableIndexSet *s=[base mutableCopy];
                    [s shiftIndexesStartingAtIndex:(NSUInteger)start by:(NSInteger)delta];
                    unsigned expected=oracle(mask,6,start,delta),actual=0;
                    for(NSUInteger i=0;i<12;++i) if([s containsIndex:i]) actual|=1u<<i;
                    CHECK(actual==expected && [s count]==(NSUInteger)__builtin_popcount(expected));
                    __block NSUInteger seen=0,prev=0;__block BOOL valid=YES;
                    [s enumerateRangesUsingBlock:^(NSRange r,BOOL *stop) {
                        if(!r.length || (seen && r.location<=prev)) valid=NO;
                        seen+=r.length;prev=NSMaxRange(r);
                    }];
                    CHECK(valid && seen==[s count]); [s release];++tests;
                }
                CHECK([base count]==(NSUInteger)__builtin_popcount(mask));
            }
        }
        // Dense billion-row selection must be transformed as at most two
        // ranges; a per-row implementation is not usable for large models.
        NSMutableIndexSet *big=[NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(1,1000000000)];
        [big shiftIndexesStartingAtIndex:123456789 by:7];
        CHECK([big count]==1000000000 && [big firstIndex]==1 && [big lastIndex]==1000000007);
        __block unsigned calls=0;__block BOOL valid=YES;
        const NSRange expect[2]={{1,123456788},{123456796,876543212}};
        const NSRange *expected=expect;
        [big enumerateRangesUsingBlock:^(NSRange r,BOOL *stop) {
            if(calls>=2 || !NSEqualRanges(r,expected[calls]))valid=NO;
            ++calls;
        }];
        CHECK(calls==2 && valid);
        [big shiftIndexesStartingAtIndex:123456796 by:-7];
        CHECK([big count]==1000000000 && [big lastIndex]==1000000000 &&
              [big containsIndexesInRange:NSMakeRange(1,1000000000)]);
        // Moving the next row into the deleted row's slot is the
        // important negative-shift regression.
        NSMutableIndexSet *boundary=[NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(3,4)];
        [boundary shiftIndexesStartingAtIndex:5 by:-2];
        CHECK([boundary count]==2 && [boundary firstIndex]==3 && [boundary lastIndex]==4);
        printf("PASS foundation-indexset-shift: %u public sparse selection edits and compact billion-row range\n",tests);
    }
    return 0;
}
#endif
