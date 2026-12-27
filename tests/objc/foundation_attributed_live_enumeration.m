/* Host tests the exact cursor rebase helper against a separate splice
 * oracle. Guest tests real mutable attributed strings and their callbacks. */
#include <stddef.h>
#include <stdbool.h>
#include <stdio.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/attributeenum.h"
#endif
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
#ifndef __OBJC__
static int matrix(void) {
    unsigned checks=0;
    for(size_t n=0;n<=8;n++) for(size_t lo=0;lo<=n;lo++)for(size_t hi=lo+1;hi<=n;hi++)
    for(size_t len=1;len<=hi-lo;len++)for(size_t inserted=0;inserted<=5;inserted++) for(int rev=0;rev<2;rev++) {
        size_t start=rev?hi-len:lo, end=start+len;
        int after[16];size_t size=0;
        for(size_t q=0;q<start;q++)after[size++]=(int)q;
        for(size_t q=0;q<inserted;q++)after[size++]=-1;
        for(size_t q=end;q<n;q++)after[size++]=(int)q;
        /* Locate surviving original indexes inside the unvisited side of
         * the selected window, without using the production rebase formula. */
        size_t begin=size,finish=0;
        for(size_t j=0;j<size;j++) {
            int original=after[j];
            bool remains=original>=0 && (size_t)original>=lo && (size_t)original<hi &&
                (rev?(size_t)original<start:(size_t)original>=end);
            if(remains){if(begin==size)begin=j;finish=j+1;}
        }
        if(begin==size) {begin=rev?start:start+inserted;finish=begin;}
        MWAttributeWindow got;
        CHECK(mw_attribute_advance((MWAttributeWindow){lo,hi},start,end,n,size,rev,&got));
        CHECK(got.low==begin && got.high==finish);
        ++checks;
    }
    MWAttributeWindow out;
    CHECK(!mw_attribute_advance((MWAttributeWindow){1,4},2,3,5,5,false,&out));
    CHECK(!mw_attribute_advance((MWAttributeWindow){1,4},1,2,5,0,false,&out));
    CHECK(!mw_attribute_advance((MWAttributeWindow){1,6},1,3,5,5,false,&out));
    printf("PASS %u live attribute window/mutation scenarios and 3 invalid transitions\n",checks);
    return 0;
}
#else
static NSString *const Kind=@"SyntheticKind",*const Other=@"OtherStyle";
static NSMutableAttributedString *make_text(void) {
    NSMutableAttributedString *m=[[[NSMutableAttributedString alloc] initWithString:@"aaBBccDD"] autorelease];
    for(NSUInteger i=0;i<4;i++)[m addAttribute:Kind value:[NSNumber numberWithUnsignedInteger:i+1] range:NSMakeRange(i*2,2)];
    return m;
}
static int inspect(NSMutableAttributedString *m,NSString *s,const int *labels,NSUInteger n) {
    CHECK([[m string] isEqualToString:s] && [m length]==n);
    for(NSUInteger i=0;i<n;i++)CHECK([[m attribute:Kind atIndex:i effectiveRange:NULL] intValue]==labels[i]);
    return 0;
}
static int forward(void) {
    NSMutableAttributedString *m=make_text();
    static const NSRange expect[]={{1,1},{1,2},{4,2},{6,1}};
    __block NSUInteger i=0; __block BOOL ok=YES;
    [m enumerateAttributesInRange:NSMakeRange(1,6) options:0 usingBlock:^(NSDictionary *attrs,NSRange r,BOOL *stop) {
        if(i>=4 || !NSEqualRanges(r,expect[i]) || [[attrs objectForKey:Kind] unsignedIntegerValue]!=i+1) {
            ok=NO; *stop=YES; return;
        }
        if(i==0)[m deleteCharactersInRange:r];
        else if(i==1)[m replaceCharactersInRange:r withString:@"bbb"];
        else if(i==2)[m addAttribute:Kind value:@4 range:r];
        else [m deleteCharactersInRange:r];
        // Callback still owns the old value during a deletion or restyle.
        if([[attrs objectForKey:Kind] unsignedIntegerValue]!=i+1)ok=NO;
        ++i;
    }];
    CHECK(ok && i==4);
    CHECK(!inspect(m,@"abbbccD",(int[]){1,2,2,2,4,4,4},7));
    puts("PASS forward attributes with deletion, expansion, coalescing and clipped suffix");
    return 0;
}
static int reverse(void) {
    NSMutableAttributedString *m=make_text();
    static const NSRange expect[]={{6,1},{4,2},{2,2},{1,1}};
    __block NSUInteger i=0; __block BOOL ok=YES;
    [m enumerateAttribute:Kind inRange:NSMakeRange(1,6) options:NSAttributedStringEnumerationReverse
        usingBlock:^(id value,NSRange r,BOOL *stop) {
        if(i>=4 || !NSEqualRanges(r,expect[i]) || [value unsignedIntegerValue]!=4-i) {
            ok=NO;*stop=YES;return;
        }
        if(i==0)[m replaceCharactersInRange:r withString:@"XYZ"];
        else if(i==1)[m deleteCharactersInRange:r];
        else if(i==2)[m addAttribute:Kind value:@1 range:r];
        else *stop=YES;
        ++i;
    }];
    CHECK(ok && i==4);
    CHECK(!inspect(m,@"aaBBXYZD",(int[]){1,1,1,1,4,4,4,4},8));
    puts("PASS reverse single attribute with edits and clipped coalesced prefix");
    return 0;
}
static int null_and_stop(void) {
    NSMutableAttributedString *m=[[[NSMutableAttributedString alloc] initWithString:@"abcdef"] autorelease];
    [m addAttribute:Kind value:[NSNull null] range:NSMakeRange(1,2)];
    [m addAttribute:Other value:@1 range:NSMakeRange(1,1)];
    static const NSRange expected[]={{0,1},{1,2},{3,3}};
    __block NSUInteger i=0;__block BOOL ok=YES;
    [m enumerateAttribute:Kind inRange:NSMakeRange(0,6) options:0 usingBlock:^(id value,NSRange r,BOOL *stop) {
        if(i>=3 || !NSEqualRanges(r,expected[i]) || (i==1 ? value!=[NSNull null] : value!=nil)) {ok=NO;*stop=YES;}
        ++i;
    }];
    CHECK(ok && i==3);
    __block NSUInteger cursor=0;
    [m enumerateAttribute:Kind inRange:NSMakeRange(0,6) options:NSAttributedStringEnumerationLongestEffectiveRangeNotRequired usingBlock:^(id value,NSRange r,BOOL *stop) {
        if(r.location!=cursor || !r.length || NSMaxRange(r)>6){ok=NO;*stop=YES;return;}
        for(NSUInteger j=r.location;j<NSMaxRange(r);j++)
            if((j==1 || j==2)?value!=[NSNull null]:value!=nil)ok=NO;
        cursor=NSMaxRange(r);
    }];
    CHECK(ok && cursor==6);
    i=0;
    [m enumerateAttributesInRange:NSMakeRange(0,6) options:0 usingBlock:^(NSDictionary *attrs,NSRange r,BOOL *stop){++i;*stop=YES;}];
    CHECK(i==1);
    i=0;
    [m enumerateAttribute:Kind inRange:NSMakeRange(3,0) options:0 usingBlock:^(id v,NSRange r,BOOL *stop){++i;}];
    CHECK(i==0);
    unsigned caught=0;
    @try { [m enumerateAttributesInRange:NSMakeRange(1,(NSUInteger)-1) options:0 usingBlock:^(NSDictionary *a,NSRange r,BOOL *stop){}]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    CHECK(caught==1);
    puts("PASS absent vs NSNull values, effective-range options, stop, empty and invalid range");
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool {
        if(forward()||reverse()||null_and_stop())return 1;
        puts("PASS foundation-attributed-live-enumeration");
    }
#else
    if(matrix())return 1;
    puts("PASS attributed live-window host oracle");
#endif
    return 0;
}
