/* Bounded selected-row intersection and range paging. The reference
 * enumerates a finite bitset independently of coalesced stored spans. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/indexwindow.h"
#endif
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)
static size_t reference(unsigned mask,size_t lo,size_t hi,size_t *out){
    size_t k=0;for(size_t i=lo;i<hi;i++)if(mask&(1u<<i))out[k++]=i;return k;
}
#ifndef __OBJC__
static size_t ranges_for(unsigned mask,size_t n,MWIndexWindow *out) {
    size_t k=0,i=0;
    while(i<n){
        if(!(mask&(1u<<i))){i++;continue;}
        size_t lo=i;
        while(i<n&&(mask&(1u<<i)))i++;
        out[k++]=(MWIndexWindow){lo,i-lo};
    }
    return k;
}
int main(void) {
    size_t queries=0,pages=0;
    const size_t capacity[]={0,1,3,8,12};
    for(unsigned mask=0;mask<1024;mask++){
        MWIndexWindow ranges[10];size_t nr=ranges_for(mask,10,ranges);
        for(size_t lo=0;lo<=10;lo++)for(size_t hi=lo;hi<=10;hi++){
            MWIndexWindow q={lo,hi-lo};size_t wanted[10],n=reference(mask,lo,hi,wanted);
            CHECK(mw_index_window_count(ranges,nr,q)==n);
            CHECK(mw_index_window_intersects(ranges,nr,q)==(n!=0));
            size_t clipped[10],k=0;
            for(size_t i=0;i<nr;i++){
                MWIndexWindow c=mw_index_window_clip(ranges[i],q);
                for(size_t j=0;j<c.length;j++)clipped[k++]=c.location+j;
            }
            CHECK(k==n&&!memcmp(clipped,wanted,n*sizeof *wanted));++queries;
            for(size_t c=0;c<sizeof capacity/sizeof capacity[0];c++){
                size_t out[13];for(size_t i=0;i<13;i++)out[i]=SIZE_MAX;
                MWIndexWindow remain;size_t amount=n<capacity[c]?n:capacity[c];
                CHECK(mw_index_window_get(ranges,nr,q,capacity[c],out,&remain)==amount);
                CHECK(!memcmp(wanted,out,amount*sizeof *out)&&out[amount]==SIZE_MAX);
                size_t next=amount<n?wanted[amount]:hi;
                CHECK(remain.location==next&&remain.length==hi-next);++pages;
                if(capacity[c]){
                    size_t got=amount;
                    while(remain.length){
                        size_t more=mw_index_window_get(ranges,nr,remain,capacity[c],out,&remain);
                        CHECK(more&&more<=n-got&&!memcmp(wanted+got,out,more*sizeof *out));got+=more;
                    }
                    CHECK(got==n);
                }
            }
        }
    }
    size_t limit=SIZE_MAX>>1;
    const MWIndexWindow top[]={{limit-5,2},{limit-1,1}};
    MWIndexWindow q={limit-5,5},remaining;
    size_t out[3];
    CHECK(mw_index_window_valid(q,limit)&&mw_index_window_valid((MWIndexWindow){limit,0},limit));
    CHECK(!mw_index_window_valid((MWIndexWindow){limit,1},limit)&&!mw_index_window_valid((MWIndexWindow){2,SIZE_MAX},limit));
    CHECK(mw_index_window_count(top,2,q)==3);
    CHECK(!mw_index_window_intersects(top,2,(MWIndexWindow){limit-4,0}));
    CHECK(mw_index_window_get(top,2,q,2,out,&remaining)==2&&out[0]==limit-5&&out[1]==limit-4);
    CHECK(remaining.location==limit-1&&remaining.length==1);
    CHECK(mw_index_window_get(top,2,remaining,2,out,&remaining)==1&&out[0]==limit-1&&remaining.location==limit&&!remaining.length);
    printf("PASS %zu bounded index-window cases, %zu page capacities and upper-limit boundaries\n",queries,pages);
    return 0;
}
#else
int main(void){
    @autoreleasepool {
        unsigned cases=0;
        for(unsigned mask=0;mask<64;mask++){
            @autoreleasepool {
                NSMutableIndexSet *set=[NSMutableIndexSet indexSet];
                for(size_t i=0;i<6;i++)if(mask&(1u<<i))[set addIndex:i];
                for(size_t lo=0;lo<=6;lo++)for(size_t hi=lo;hi<=6;hi++){
                    @autoreleasepool {
                        size_t wanted[6],n=reference(mask,lo,hi,wanted);
                        NSRange q=NSMakeRange(lo,hi-lo);
                        CHECK([set countOfIndexesInRange:q]==n);
                        CHECK([set intersectsIndexesInRange:q]==(n!=0));
                        CHECK([set containsIndexesInRange:q]==(n==hi-lo));
                        for(unsigned direction=0;direction<2;direction++){
                            NSUInteger seen[6];NSUInteger *values=seen;__block NSUInteger k=0;
                            [set enumerateIndexesInRange:q options:direction?NSEnumerationReverse:0 usingBlock:^(NSUInteger v,BOOL *stop){
                                if(k<6)values[k]=v;else *stop=YES;++k;
                            }];
                            CHECK(k==n);
                            for(size_t j=0;j<n;j++)CHECK(seen[j]==wanted[direction?n-j-1:j]);
                        }
                        NSRange remainder=q;NSUInteger page[2];size_t got=0;
                        do {
                            size_t k=[set getIndexes:page maxCount:2 inIndexRange:&remainder];
                            CHECK(k<=n-got&&!memcmp(page,wanted+got,k*sizeof *page));got+=k;
                            size_t next=got<n?wanted[got]:hi;
                            CHECK(remainder.location==next&&remainder.length==hi-next);
                            if(k<2)break;
                        }while(remainder.length);
                        CHECK(got==n);
                        __block NSUInteger predicateCalls=0;
                        NSIndexSet *selected=[set indexesInRange:q options:NSEnumerationReverse passingTest:^BOOL(NSUInteger index,BOOL *stop){
                            (void)stop;++predicateCalls;return index%2==0;
                        }];
                        CHECK(predicateCalls==n);
                        size_t expected=0;for(size_t j=0;j<n;j++)if(wanted[j]%2==0){CHECK([selected containsIndex:wanted[j]]);++expected;}
                        CHECK([selected count]==expected);
                        ++cases;
                    }
                }
            }
        }
        NSMutableIndexSet *s=[NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(10,5)];
        [s addIndexesInRange:NSMakeRange(20,3)];
        CHECK(![s intersectsIndexesInRange:NSMakeRange(12,0)]);
        CHECK([s containsIndexesInRange:NSMakeRange(12,0)]);
        __block unsigned calls=0;
        [s enumerateIndexesInRange:NSMakeRange(0,0) options:NSEnumerationReverse usingBlock:^(NSUInteger i,BOOL *stop){(void)i;(void)stop;++calls;}];
        CHECK(calls==0);
        NSUInteger full[8];CHECK([s getIndexes:full maxCount:8 inIndexRange:NULL]==8&&full[0]==10&&full[7]==22);
        __block NSUInteger first=NSNotFound;
        [s enumerateIndexesInRange:NSMakeRange(10,13) options:NSEnumerationReverse usingBlock:^(NSUInteger i,BOOL *stop){++calls;first=i;*stop=YES;}];
        CHECK(calls==1&&first==22);
        NSIndexSet *top=[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(NSNotFound-3,3)];
        CHECK([top countOfIndexesInRange:NSMakeRange(NSNotFound-2,2)]==2);
        NSRange remaining=NSMakeRange(NSNotFound-3,3);NSUInteger last[3];
        CHECK([top getIndexes:last maxCount:3 inIndexRange:&remaining]==3&&last[2]==NSNotFound-1&&remaining.location==NSNotFound&&!remaining.length);
        unsigned caught=0;
        @try{(void)[s countOfIndexesInRange:NSMakeRange(1,NSUIntegerMax)];}@catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        @try{[s enumerateIndexesInRange:NSMakeRange(0,1) options:0 usingBlock:nil];}@catch(NSException *e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        CHECK(caught==2);
        printf("PASS foundation-indexset-range-queries: %u sparse windows, reverse-empty, page and upper-limit cases\n",cases);
    }
    return 0;
}
#endif
