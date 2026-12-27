/* Ordinary attributed text model queries and CF bridging, no UI window. */
#include <stdio.h>
#include <stdint.h>
#define CHECK(...) do { if(!(__VA_ARGS__)) { fprintf(stderr,"FAIL attributed style range line %d\n",__LINE__);return 1; } } while(0)
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
// Deliberately fragmented primitive runs, with equal dictionaries separated
// by a differing annotation. The public longest methods must join neighbors.
@interface FragmentedStyleText : NSAttributedString {
@public NSUInteger calls, minimumSeen,maximumSeen;
}
@end
@implementation FragmentedStyleText
- (NSUInteger)length { return 8; }
- (NSString *)string { return @"abcdefgh"; }
- (NSDictionary *)attributesAtIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range {
    calls++;
    if (index<minimumSeen) minimumSeen=index;
    if (index>maximumSeen) maximumSeen=index;
    if (range) *range=NSMakeRange(index,1);
    if (index==3) return @{@"tag":@"plain",@"other":@1};
    if (index>=1&&index<=5) return @{@"tag":@"plain"};
    if (index==6) return @{@"tag":[NSNull null]};
    return @{};
}
@end
int main(void) { @autoreleasepool {
    FragmentedStyleText *f=[[[FragmentedStyleText alloc]init]autorelease]; f->minimumSeen=NSUIntegerMax;
    NSRange span;
    id value=[f attribute:@"tag" atIndex:3 longestEffectiveRange:&span inRange:NSMakeRange(2,3)];
    CHECK([value isEqual:@"plain"] && NSEqualRanges(span,NSMakeRange(2,3)));
    CHECK(f->calls==3&&f->minimumSeen==2&&f->maximumSeen==4);
    f->calls=0; value=[f attribute:@"tag" atIndex:3 longestEffectiveRange:NULL inRange:NSMakeRange(2,3)];
    CHECK([value isEqual:@"plain"]&&f->calls==1);
    NSDictionary *a=[f attributesAtIndex:4 longestEffectiveRange:&span inRange:NSMakeRange(0,8)];
    CHECK([a[@"tag"] isEqual:@"plain"]&&NSEqualRanges(span,NSMakeRange(4,2)));
    CHECK([f attribute:@"missing" atIndex:3 longestEffectiveRange:&span inRange:NSMakeRange(1,6)]==nil&&NSEqualRanges(span,NSMakeRange(1,6)));
    NSMutableAttributedString *m=[[[NSMutableAttributedString alloc]initWithString:@"abcdefgh"]autorelease];
    [m addAttribute:@"tag" value:@"x" range:NSMakeRange(1,5)];
    [m addAttribute:@"emphasis" value:@1 range:NSMakeRange(3,1)];
    [m addAttribute:@"tag" value:[NSNull null] range:NSMakeRange(6,1)];
    CFAttributedStringRef cf=(CFAttributedStringRef)m;
    CFRange r;
    CFTypeRef cv=CFAttributedStringGetAttributeAndLongestEffectiveRange(cf,3,CFSTR("tag"),CFRangeMake(2,3),&r);
    CHECK([(id)cv isEqual:@"x"] && r.location==2&&r.length==3);
    cv=CFAttributedStringGetAttributeAndLongestEffectiveRange(cf,6,CFSTR("tag"),CFRangeMake(0,8),&r);
    CHECK((id)cv==[NSNull null]&&r.location==6&&r.length==1);
    CHECK(CFAttributedStringGetAttributeAndLongestEffectiveRange(cf,7,CFSTR("tag"),CFRangeMake(0,8),&r)==NULL&&r.location==7&&r.length==1);
    CHECK([(id)CFAttributedStringGetAttributeAndLongestEffectiveRange(cf,3,CFSTR("tag"),CFRangeMake(2,3),NULL)isEqual:@"x"]);
    CFDictionaryRef d=CFAttributedStringGetAttributesAndLongestEffectiveRange(cf,4,CFRangeMake(0,8),&r);
    CHECK([[(NSDictionary *)d objectForKey:@"tag"]isEqual:@"x"]&&r.location==4&&r.length==2);
    BOOL rejected=NO;
    @try { [m attribute:@"tag" atIndex:2 longestEffectiveRange:NULL inRange:NSMakeRange(2,NSUIntegerMax)]; }
    @catch(NSException *e) { rejected=[e.name isEqual:NSRangeException]; }
    CHECK(rejected);
    rejected=NO;
    @try { [m attributesAtIndex:8 longestEffectiveRange:&span inRange:NSMakeRange(0,8)]; }
    @catch(NSException *e) { rejected=[e.name isEqual:NSRangeException]; }
    CHECK(rejected);
    rejected=NO;
    @try { [m attributesAtIndex:0 longestEffectiveRange:&span inRange:NSMakeRange(NSUIntegerMax,1)]; }
    @catch(NSException *e) { rejected=[e.name isEqual:NSRangeException]; }
    CHECK(rejected);
    CHECK(m.length==8&&[[m attribute:@"tag" atIndex:3 effectiveRange:NULL]isEqual:@"x"]);
    puts("PASS foundation-attributed-style-range"); return 0;
}}
#else
#include "../../src/foundation/attributerange.h"
typedef struct {
    size_t n,low,high,calls;
    unsigned values[7];
    MWAttrRange spans[7];
    unsigned expected;
} Oracle;
static bool match(void *ctx,size_t i,MWAttrRange *run) {
    Oracle *o=ctx;
    if (i>=o->n) { *run=(MWAttrRange){0,0}; return false; }
    if (i<o->low) o->low=i;
    if (i>o->high) o->high=i;
    ++o->calls;*run=o->spans[i];return o->values[i]==o->expected;
}
int main(void) {
    unsigned long checks=0;
    Oracle o={0};
    for(size_t n=1,power=3;n<=7;++n,power*=3) {
      o.n=n;
      for(size_t v=0;v<power;++v) {
        size_t tmp=v;
        for(size_t j=0;j<n;++j){o.values[j]=(unsigned)(tmp%3);tmp/=3;}
        for(size_t split=0;split<((size_t)1<<(n-1));++split) {
          size_t start=0;
          for(size_t k=1;k<=n;++k) {
            if(k<n&&o.values[k]==o.values[k-1]&&!(split&((size_t)1<<(k-1))))continue;
            for(size_t j=start;j<k;++j)o.spans[j]=(MWAttrRange){start,k-start};
            start=k;
          }
          for(size_t i=0;i<n;++i)for(size_t lo=0;lo<=i;++lo)for(size_t hi=i+1;hi<=n;++hi){
            size_t a=i,b=i+1;
            while(a>lo&&o.values[a-1]==o.values[i])--a;
            while(b<hi&&o.values[b]==o.values[i])++b;
            o.expected=o.values[i];o.calls=0;o.low=n;o.high=0;
            MWAttrRange out;
            CHECK(mw_attr_bounded(n,i,(MWAttrRange){lo,hi-lo},o.spans[i],match,&o,&out));
            CHECK(out.location==a&&out.length==b-a);
            CHECK(!o.calls||(o.low>=lo&&o.high<hi));
            ++checks;
          }
        }
      }
    }
    CHECK(!mw_attr_range_valid(3,3,(MWAttrRange){0,3}));
    CHECK(!mw_attr_range_valid(3,0,(MWAttrRange){SIZE_MAX,1}));
    CHECK(!mw_attr_range_valid(3,1,(MWAttrRange){1,SIZE_MAX}));
    CHECK(!mw_attr_run_valid(3,1,(MWAttrRange){0,0}));
    CHECK(!mw_attr_run_valid(3,1,(MWAttrRange){0,SIZE_MAX}));
    CHECK(!mw_attr_run_valid(3,1,(MWAttrRange){2,1}));
    printf("PASS foundation-attributed-style-range host: %lu exact flattened run/range comparisons, bounded visits, overflow rejection\n",checks);
    return 0;
}
#endif
