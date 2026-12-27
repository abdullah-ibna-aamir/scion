/* Host: run planner against per-UTF-16-unit independent reference.
 * Guest: real NSMutableAttributedString replacements and query APIs. */
#include <stddef.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/attributedsplice.h"
#endif
#define COUNT(a) (sizeof(a)/sizeof((a)[0]))
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
typedef struct { size_t len; int attribute; } Run;
typedef struct { const char *text; const Run *runs; size_t nr; } Sample;
static const Run mixed[]={{2,1},{3,2},{1,3},{2,4}};
static const Run repeated[]={{1,2},{1,1},{1,2},{1,3},{1,1}};
static const Run same[]={{5,2}};
static const Run one[]={{1,3}};
static const Run absent[]={{1,1},{2,0},{1,2},{1,0}};
static const Sample samples[]={
    {"abcdefgh",mixed,COUNT(mixed)},{"abcde",repeated,COUNT(repeated)},
    {"abcde",same,COUNT(same)},{"a",one,COUNT(one)},
    {"abcde",absent,COUNT(absent)},{"",NULL,0}
};
static const char *replacements[]={"","x","YZ","1234"};

/* Independent reference labels every original character, then performs
 * a literal insertion/deletion on the sequence of labels. */
static size_t oracle(Sample s,size_t loc,size_t len,size_t insert,int expected[32]) {
    int original[32];
    size_t n=0;
    for(size_t k=0;k<s.nr;k++)for(size_t i=0;i<s.runs[k].len;i++)original[n++]=s.runs[k].attribute;
    int inherited=n?original[len?loc:loc?loc-1:0]:0;
    size_t j=0;
    for(size_t i=0;i<loc;i++)expected[j++]=original[i];
    for(size_t i=0;i<insert;i++)expected[j++]=inherited;
    for(size_t i=loc+len;i<n;i++)expected[j++]=original[i];
    return j;
}
#ifndef __OBJC__
static size_t get_length(const void *p,size_t k) {return ((const Run *)p)[k].len;}
static void emit(int *got,size_t *n,size_t length,int label) {
    for(size_t i=0;i<length;i++)got[(*n)++]=label;
}
static int check_plan(Sample s,size_t loc,size_t len,size_t insert,const int *expected,size_t expectedN) {
    MWAttributedSplice p;
    CHECK(mw_attr_splice(s.runs,get_length,s.nr,strlen(s.text),loc,len,&p));
    CHECK(p.first<=p.after && p.after<=s.nr);
    CHECK(!p.prefix || (p.first<s.nr && p.prefix<=s.runs[p.first].len));
    CHECK(!p.suffix || (p.after>0 && p.suffix<=s.runs[p.after-1].len));
    CHECK(p.inherit==MW_ATTR_NO_RUN || p.inherit<s.nr);
    int got[32]; size_t n=0;
    for(size_t i=0;i<p.first;i++)emit(got,&n,s.runs[i].len,s.runs[i].attribute);
    if(p.prefix)emit(got,&n,p.prefix,s.runs[p.first].attribute);
    emit(got,&n,insert,p.inherit==MW_ATTR_NO_RUN?0:s.runs[p.inherit].attribute);
    if(p.suffix)emit(got,&n,p.suffix,s.runs[p.after-1].attribute);
    for(size_t i=p.after;i<s.nr;i++)emit(got,&n,s.runs[i].len,s.runs[i].attribute);
    CHECK(n==expectedN);
    for(size_t i=0;i<n;i++)CHECK(got[i]==expected[i]);
    return 0;
}
#else
static NSString *key=@"SyntheticStyle";
static NSMutableAttributedString *make_sample(Sample s) {
    NSMutableAttributedString *m=[[[NSMutableAttributedString alloc] initWithString:[NSString stringWithUTF8String:s.text]] autorelease];
    NSUInteger position=0;
    for(size_t k=0;k<s.nr;k++) {
        if(s.runs[k].attribute) [m addAttribute:key value:[NSNumber numberWithInt:s.runs[k].attribute] range:NSMakeRange(position,s.runs[k].len)];
        position+=s.runs[k].len;
    }
    return m;
}
static int check_attributes(NSAttributedString *m,const int *expected,size_t n) {
    CHECK([m length]==n);
    for(size_t i=0;i<n;i++) {
        NSRange effective;
        NSNumber *v=[m attribute:key atIndex:i longestEffectiveRange:&effective inRange:NSMakeRange(0,n)];
        CHECK([v intValue]==expected[i] && (expected[i]!=0 || v==nil));
        size_t lo=i,hi=i+1;
        while(lo && expected[lo-1]==expected[i])--lo;
        while(hi<n && expected[hi]==expected[i])++hi;
        CHECK(effective.location==lo && effective.length==hi-lo);
    }
    NSAttributedString *copy=[[[NSAttributedString alloc] initWithAttributedString:m] autorelease];
    CHECK([copy isEqualToAttributedString:m]);
    return 0;
}
static int check_guest(Sample s,size_t loc,size_t len,const char *replacement,const int *expected,size_t expectedN) {
    @autoreleasepool {
        NSMutableAttributedString *m=make_sample(s);
        [m replaceCharactersInRange:NSMakeRange(loc,len) withString:[NSString stringWithUTF8String:replacement]];
        char text[32]; size_t n=strlen(s.text), insert=strlen(replacement);
        memcpy(text,s.text,loc); memcpy(text+loc,replacement,insert);
        memcpy(text+loc+insert,s.text+loc+len,n-loc-len);
        text[expectedN]=0;
        CHECK([[m string] isEqualToString:[NSString stringWithUTF8String:text]]);
        CHECK(!check_attributes(m,expected,expectedN));
    }
    return 0;
}
#endif
static int matrix(void) {
    unsigned tested=0;
    for(size_t k=0;k<COUNT(samples);k++) {
        Sample s=samples[k]; size_t n=strlen(s.text);
        for(size_t loc=0;loc<=n;loc++)for(size_t end=loc;end<=n;end++)
        for(size_t i=0;i<COUNT(replacements);i++) {
            int expected[32];
            size_t count=oracle(s,loc,end-loc,strlen(replacements[i]),expected);
#ifdef __OBJC__
            if(check_guest(s,loc,end-loc,replacements[i],expected,count)) {
#else
            if(check_plan(s,loc,end-loc,strlen(replacements[i]),expected,count)) {
#endif
                printf("FAIL sample=%zu range=[%zu,%zu) inserted=%zu\n",k,loc,end,strlen(replacements[i]));
                return 1;
            }
            ++tested;
        }
    }
    printf("PASS %u attributed plain-edit cases over varied run layouts and ranges\n",tested);
    return 0;
}
#ifdef __OBJC__
static int additional(void) {
    NSMutableAttributedString *m=make_sample(samples[0]);
    [m deleteCharactersInRange:NSMakeRange(1,5)];
    CHECK([[m string] isEqualToString:@"agh"]);
    CHECK(!check_attributes(m,(int[]){1,4,4},3));
    [m replaceCharactersInRange:NSMakeRange(1,0) withString:@"!"];
    CHECK([[m string] isEqualToString:@"a!gh"]);
    CHECK(!check_attributes(m,(int[]){1,1,4,4},4));
    [m replaceCharactersInRange:NSMakeRange(2,1) withString:@"UVW"];
    CHECK([[m string] isEqualToString:@"a!UVWh"]);
    CHECK(!check_attributes(m,(int[]){1,1,4,4,4,4},6));
    [m deleteCharactersInRange:NSMakeRange(0,[m length])];
    CHECK(![m length]);
    [m replaceCharactersInRange:NSMakeRange(0,0) withString:@"new"];
    CHECK(!check_attributes(m,(int[]){0,0,0},3));

    /* UTF-16: the emoji occupies two units; the old suffix style must stay
     * on B despite the replacement shrinking the preceding run. */
    NSMutableAttributedString *u=[[[NSMutableAttributedString alloc] initWithString:@"A😀B"] autorelease];
    CHECK([u length]==4);
    [u addAttribute:key value:@1 range:NSMakeRange(0,1)];
    [u addAttribute:key value:@2 range:NSMakeRange(1,2)];
    [u addAttribute:key value:@3 range:NSMakeRange(3,1)];
    [u replaceCharactersInRange:NSMakeRange(1,2) withString:@"Ω"];
    CHECK([[u string] isEqualToString:@"AΩB"]);
    CHECK(!check_attributes(u,(int[]){1,2,3},3));
    puts("PASS sequential edits, deletion/reset and UTF-16 surrogate-pair replacement");

    unsigned caught=0;
    @try { [u replaceCharactersInRange:NSMakeRange(4,0) withString:@"x"]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    @try { [u replaceCharactersInRange:NSMakeRange(1,(NSUInteger)-1) withString:@"x"]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    CHECK(caught==2 && [[u string] isEqualToString:@"AΩB"]);
    CHECK(!check_attributes(u,(int[]){1,2,3},3));
    puts("PASS 2 invalid ranges preserve text and attributes");
    return 0;
}
#else
static int invalid(void) {
    MWAttributedSplice p;
    CHECK(!mw_attr_splice(mixed,get_length,COUNT(mixed),8,9,0,&p));
    CHECK(!mw_attr_splice(mixed,get_length,COUNT(mixed),8,1,(size_t)-1,&p));
    CHECK(!mw_attr_splice(mixed,get_length,COUNT(mixed),7,1,1,&p));
    CHECK(!mw_attr_splice(mixed,get_length,COUNT(mixed),9,1,1,&p));
    puts("PASS invalid ranges and inconsistent original layouts rejected");
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool {
        if(matrix()||additional())return 1;
        puts("PASS foundation-attributed-plain-edits");
    }
#else
    if(matrix()||invalid())return 1;
    puts("PASS attributed splice host planner");
#endif
    return 0;
}
