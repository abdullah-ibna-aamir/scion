/* Independent original-text oracle. Host executes production live-window
 * advancement on synthetic mutable buffers; guest independently exercises
 * the actual NSString/NSMutableString surface. */
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/replacewindow.h"
#endif
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
static void pattern(char *text,size_t n,unsigned mask) {
    for(size_t i=0;i<n;++i)text[i]=(mask&(1u<<i))?'a':'b';
    text[n]=0;
}
/* Choose disjoint match locations in the ORIGINAL source, then construct
 * the result. This does not use any replacement-window arithmetic. */
static size_t reference(const char *src,size_t n,const char *needle,size_t m,
                        const char *replacement,size_t lo,size_t hi,
                        bool backwards,bool anchored,char *out) {
    bool selected[12]={0};
    size_t count=0,k=0;
    if(m && m<=hi-lo) {
        if(!backwards) {
            for(size_t i=lo;i+m<=hi;) {
                if(!memcmp(src+i,needle,m)){selected[i]=true;++count;i+=m;}
                else if(anchored)break;
                else ++i;
            }
        } else {
            size_t end=hi;
            while(end>=lo+m) {
                size_t i=end-m;
                if(!memcmp(src+i,needle,m)){selected[i]=true;++count;end=i;}
                else if(anchored)break;
                else --end;
            }
        }
    }
    size_t nr=strlen(replacement);
    for(size_t i=0;i<n;) {
        if(selected[i]){memcpy(out+k,replacement,nr);k+=nr;i+=m;}
        else out[k++]=src[i++];
    }
    out[k]=0;
    return count;
}
#ifndef __OBJC__
static size_t live(const char *src,size_t n,const char *needle,size_t m,
                   const char *replacement,size_t lo,size_t hi,
                   bool backwards,bool anchored,char *out) {
    memcpy(out,src,n+1);size_t inserted=strlen(replacement),count=0;
    MWReplaceWindow w={lo,hi};
    while(m && m<=w.high-w.low) {
        // Search actual mutated text; apply the exact production helper.
        size_t hits=w.high-w.low-m+1,match=SIZE_MAX;
        for(size_t k=0;k<hits;++k) {
            size_t at=backwards?w.high-m-k:w.low+k;
            if(!memcmp(out+at,needle,m)){match=at;break;}
            if(anchored) break;
        }
        if(match==SIZE_MAX)break;
        MWReplaceWindow next;
        if(!mw_replace_advance(w,match,m,inserted,backwards,&next))return SIZE_MAX;
        memmove(out+match+inserted,out+match+m,n-match-m+1);
        memcpy(out+match,replacement,inserted);
        n=n-m+inserted;w=next;++count;
    }
    return count;
}
int main(void) {
    unsigned checks=0;
    const char *replacements[]={"","a","aaa","XY"};
    for(size_t n=0;n<=6;++n)for(unsigned s=0;s<(1u<<n);++s) {
        char src[8];pattern(src,n,s);
        for(size_t m=0;m<=3;++m)for(unsigned t=0;t<(1u<<m);++t) {
            char needle[4];pattern(needle,m,t);
            for(size_t lo=0;lo<=n;++lo)for(size_t hi=lo;hi<=n;++hi)
            for(unsigned flags=0;flags<4;++flags)for(unsigned k=0;k<4;++k) {
                char expected[64],actual[64];bool rev=(flags&1)!=0,anchored=(flags&2)!=0;
                size_t want=reference(src,n,needle,m,replacements[k],lo,hi,rev,anchored,expected);
                size_t got=live(src,n,needle,m,replacements[k],lo,hi,rev,anchored,actual);
                CHECK(got==want&&!strcmp(actual,expected));++checks;
            }
        }
    }
    MWReplaceWindow next;
    CHECK(!mw_replace_advance((MWReplaceWindow){3,4},2,1,2,false,&next));
    CHECK(!mw_replace_advance((MWReplaceWindow){0,4},2,0,2,true,&next));
    CHECK(!mw_replace_advance((MWReplaceWindow){0,4},3,2,1,true,&next));
    CHECK(!mw_replace_advance((MWReplaceWindow){0,SIZE_MAX},0,1,2,false,&next));
    printf("PASS %u original-text replacement oracle cases and four invalid windows\n",checks);
    return 0;
}
#else
static NSString *string(const char *s){return [NSString stringWithUTF8String:s];}
int main(void) {
    @autoreleasepool {
        unsigned checks=0;
        const char *replacements[]={"","a","aaa"};
        for(size_t n=0;n<=4;++n)for(unsigned s=0;s<(1u<<n);++s) {
            @autoreleasepool {
                char src[6];pattern(src,n,s);
                NSString *original=string(src);
                for(size_t m=0;m<=2;++m)for(unsigned t=0;t<(1u<<m);++t) {
                    char needle[4];pattern(needle,m,t);
                    NSString *term=string(needle);
                    for(size_t lo=0;lo<=n;++lo)for(size_t hi=lo;hi<=n;++hi)
                    for(unsigned f=0;f<4;++f)for(unsigned k=0;k<3;++k) {
                        bool rev=(f&1)!=0,anchor=(f&2)!=0;
                        NSStringCompareOptions options=NSLiteralSearch;
                        if(rev)options|=NSBackwardsSearch;if(anchor)options|=NSAnchoredSearch;
                        char expected[64];size_t count=reference(src,n,needle,m,replacements[k],lo,hi,rev,anchor,expected);
                        NSMutableString *mut=[original mutableCopy];
                        NSUInteger actual=[mut replaceOccurrencesOfString:term withString:string(replacements[k])
                                            options:options range:NSMakeRange(lo,hi-lo)];
                        CHECK(actual==count && [mut isEqualToString:string(expected)]);
                        [mut release];++checks;
                    }
                }
            }
        }
        NSString *source=@"<aaa>";
        CHECK([[source stringByReplacingOccurrencesOfString:@"aa" withString:@"X" options:NSBackwardsSearch
                  range:NSMakeRange(1,3)] isEqualToString:@"<aX>"]);
        CHECK([source isEqualToString:@"<aaa>"]);
        NSMutableString *s=[NSMutableString stringWithString:@"xxAaaYY"];
        CHECK([s replaceOccurrencesOfString:@"aa" withString:@"!" options:NSBackwardsSearch|NSCaseInsensitiveSearch
                range:NSMakeRange(2,3)]==1 && [s isEqualToString:@"xxA!YY"]);
        NSMutableString *alias=[NSMutableString stringWithString:@"ab"];
        CHECK([alias replaceOccurrencesOfString:@"a" withString:alias options:0 range:NSMakeRange(0,2)]==1 &&
              [alias isEqualToString:@"abb"]);
        NSMutableString *target=[NSMutableString stringWithString:@"abc"];
        CHECK([target replaceOccurrencesOfString:target withString:@"Z" options:0 range:NSMakeRange(0,3)]==1 &&
              [target isEqualToString:@"Z"]);
        unsigned caught=0;
        @try{[s replaceOccurrencesOfString:nil withString:@"Z" options:0 range:NSMakeRange(0,1)];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{[s replaceOccurrencesOfString:@"X" withString:nil options:0 range:NSMakeRange(0,1)];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{[s replaceOccurrencesOfString:@"X" withString:@"Z" options:0 range:NSMakeRange(1,NSUIntegerMax)];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        @try{[s rangeOfString:@"X" options:0 range:NSMakeRange(NSUIntegerMax,1)];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        CHECK(caught==4 && [s isEqualToString:@"xxA!YY"]);
        printf("PASS foundation-string-replace-direction: %u public mutation scenarios, aliasing, and invalid ranges\n",checks);
    }
    return 0;
}
#endif
