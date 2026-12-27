/* Ordinary CFArray equality queries, including absolute range indexes,
 * early exit, distinct equal objects and live NSMutableArray values. */
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#else
#include "../../src/foundation/cfarrayquery.h"
#endif
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)
static void reference(unsigned mask,size_t lo,size_t len,size_t *first,size_t *last,size_t *count) {
    *first=*last=(size_t)-1;*count=0;
    for(size_t i=lo;i<lo+len;++i)if(mask&(1u<<i)) {
        if(!*count)*first=i;
        *last=i;++*count;
    }
}
#ifndef __OBJC__
typedef struct { unsigned bits; size_t visits; } Search;
static bool match(const void *ctx,size_t index) {
    Search *s=(Search *)ctx;++s->visits;return (s->bits&(1u<<index))!=0;
}
int main(void) {
    unsigned checks=0;
    for(size_t n=0;n<=8;++n)for(unsigned bits=0;bits<(1u<<n);++bits)
    for(size_t lo=0;lo<=n;++lo)for(size_t len=0;len<=n-lo;++len) {
        size_t first,last,count;reference(bits,lo,len,&first,&last,&count);
        Search s={bits,0};
        CHECK(mw_cfarray_query(&s,match,lo,len,MW_CFARRAY_FIRST)==first);
        CHECK(s.visits==(count?first-lo+1:len));s.visits=0;
        CHECK(mw_cfarray_query(&s,match,lo,len,MW_CFARRAY_LAST)==last);
        CHECK(s.visits==(count?lo+len-last:len));s.visits=0;
        CHECK(mw_cfarray_query(&s,match,lo,len,MW_CFARRAY_COUNT)==count&&s.visits==len);
        ++checks;
    }
    printf("PASS %u bounded CF array query oracle cases and early-exit counts\n",checks);
    return 0;
}
#else
@interface QueryArray : NSArray { @public NSUInteger reads; NSArray *_values; }
- (instancetype)initWithValues:(NSArray *)values;
@end
@implementation QueryArray
- (instancetype)initWithValues:(NSArray *)values { if((self=[super init]))_values=[values retain];return self; }
- (NSUInteger)count { return [_values count]; }
- (id)objectAtIndex:(NSUInteger)i { ++reads;return [_values objectAtIndex:i]; }
- (void)dealloc { [_values release];[super dealloc]; }
@end
int main(void) {
    @autoreleasepool {
        NSMutableString *same=[NSMutableString stringWithString:@"match"];
        CHECK(same!=@"match"&&[same isEqualToString:@"match"]);
        unsigned checks=0;
        for(unsigned bits=0;bits<64;++bits) {
            @autoreleasepool {
                NSMutableArray *items=[NSMutableArray arrayWithCapacity:6];
                for(size_t i=0;i<6;++i)[items addObject:(bits&(1u<<i))?(id)@"match":@"other"];
                QueryArray *source=[[QueryArray alloc] initWithValues:items];
                CFArrayRef array=(CFArrayRef)source;
                for(CFIndex lo=0;lo<=6;++lo)for(CFIndex len=0;len<=6-lo;++len) {
                    size_t first,last,count;reference(bits,lo,len,&first,&last,&count);
                    CFRange r=CFRangeMake(lo,len);
                    CFIndex f=count?(CFIndex)first:kCFNotFound,l=count?(CFIndex)last:kCFNotFound;
                    source->reads=0;
                    CHECK(CFArrayGetFirstIndexOfValue(array,r,same)==f);
                    CHECK(source->reads==(count?first-lo+1:(size_t)len));source->reads=0;
                    CHECK(CFArrayContainsValue(array,r,same)==(count!=0));
                    CHECK(source->reads==(count?first-lo+1:(size_t)len));source->reads=0;
                    CHECK(CFArrayGetLastIndexOfValue(array,r,same)==l);
                    CHECK(source->reads==(count?lo+len-last:(size_t)len));source->reads=0;
                    CHECK(CFArrayGetCountOfValue(array,r,same)==(CFIndex)count && source->reads==(NSUInteger)len);
                    ++checks;
                }
                [source release];
            }
        }
        NSObject *token=[[NSObject alloc] init];
        NSMutableArray *live=[NSMutableArray arrayWithObjects:@"left",token,@"match",token,@"right",nil];
        CFArrayRef arr=(CFArrayRef)live;
        CHECK(CFArrayGetCountOfValue(arr,CFRangeMake(0,5),token)==2);
        CHECK(CFArrayGetLastIndexOfValue(arr,CFRangeMake(0,5),token)==3);
        [live removeObjectAtIndex:1];
        CHECK(CFArrayGetCountOfValue(arr,CFRangeMake(0,4),token)==1);
        CHECK(CFArrayGetFirstIndexOfValue(arr,CFRangeMake(0,4),token)==2);
        CHECK(CFArrayGetFirstIndexOfValue(arr,CFRangeMake(0,4),same)==1);
        CHECK(!CFArrayContainsValue(arr,CFRangeMake(0,4),@"absent"));
        [token release];
        printf("PASS foundation-cfarray-value-queries: %u bounded public query ranges, subclass and live objects\n",checks);
    }
    return 0;
}
#endif
