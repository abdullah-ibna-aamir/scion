/* Objective-C guest: exercise public NSString methods. Host: compile with -x c
 * to run the same independent boundary tables against the production scanner. */
#include <stdio.h>
#include <stddef.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include <stdlib.h>
#include "../../src/foundation/textbounds.h"
#endif

#define COUNT(a) (sizeof(a)/sizeof((a)[0]))
#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); return 1; } } while (0)
typedef struct { size_t start, contents, end; } Row;
typedef struct { const unsigned short *u; size_t n; const Row *rows; size_t count; } Sample;
static const unsigned short mix[] = {'A',0xd83d,0xde00,'\r','\n','\r','B',0x85,'C',0x2028,'D',0x2029,11,12,'\n','Z'};
static const unsigned short pair[] = {'\r','\n'}, crs[] = {'X','\r','\r','\n','\n'}, one[] = {'Q'};
static const Row lines[] = {{0,3,5},{5,5,6},{6,7,8},{8,9,10},{10,11,12},{12,14,15},{15,16,16}};
static const Row paras[] = {{0,3,5},{5,5,6},{6,11,12},{12,14,15},{15,16,16}};
static const Row terminal[] = {{0,0,2},{2,2,2}}, lone[] = {{0,1,1}}, empty[] = {{0,0,0}};
static const Row consecutive[] = {{0,1,2},{2,2,4},{4,4,5},{5,5,5}};
static Row containing(Sample s, size_t offset) {
    for (size_t i=0; i+1<s.count; ++i) if (offset < s.rows[i].end) return s.rows[i];
    return s.rows[s.count-1];
}
#ifndef __OBJC__
static unsigned short read_unit(const void *p, size_t i) {
    const Sample *s=p;
    if (i >= s->n) { fprintf(stderr,"invalid scanner read: %zu/%zu\n",i,s->n); abort(); }
    return s->u[i];
}
#endif
static int bounds(void) {
    unsigned tested=0;
    for (int para=0; para<=1; ++para) {
        const Sample samples[] = {
            { mix,COUNT(mix),para?paras:lines,para?COUNT(paras):COUNT(lines) },
            { pair,COUNT(pair),terminal,COUNT(terminal) }, { crs,COUNT(crs),consecutive,COUNT(consecutive) },
            { one,1,lone,1 }, { one,0,empty,1 }
        };
        for (size_t j=0; j<COUNT(samples); ++j) {
            Sample s=samples[j];
#ifdef __OBJC__
            NSString *str=[NSString stringWithCharacters:s.u length:s.n];
#endif
            for (size_t a=0; a<=s.n; ++a) for (size_t b=a; b<=s.n; ++b) {
                Row first=containing(s,a), last=containing(s,b>a ? b-1 : a);
#ifdef __OBJC__
                NSRange r=NSMakeRange(a,b-a);
                NSUInteger lo=111,hi=222,c=333;
                if (para) [str getParagraphStart:&lo end:&hi contentsEnd:&c forRange:r];
                else [str getLineStart:&lo end:&hi contentsEnd:&c forRange:r];
                NSRange whole=para ? [str paragraphRangeForRange:r] : [str lineRangeForRange:r];
                CHECK(whole.location==first.start && whole.length==last.end-first.start);
#else
                size_t lo=111,hi=222,c=333;
                CHECK(mw_text_bounds(&s,read_unit,s.n,a,b-a,para,&lo,&hi,&c));
                CHECK(mw_text_bounds(&s,read_unit,s.n,a,b-a,para,NULL,NULL,&c));
#endif
                CHECK(lo==first.start && c==last.contents && hi==last.end);
                ++tested;
            }
#ifndef __OBJC__
            size_t sentinel=12;
            CHECK(!mw_text_bounds(&s,read_unit,s.n,s.n+1,0,para,&sentinel,NULL,NULL));
            CHECK(!mw_text_bounds(&s,read_unit,s.n,s.n,(size_t)-1,para,NULL,&sentinel,NULL));
            CHECK(sentinel==12);
#endif
        }
    }
    printf("PASS %u UTF-16 range/mode cases across 5 texts\n",tested);
    return 0;
}
#ifdef __OBJC__
static int enumeration(void) {
    NSString *s=[NSString stringWithCharacters:mix length:COUNT(mix)];
    for (int para=0; para<=1; ++para) for (int reverse=0; reverse<=1; ++reverse)
    for (int omit=0; omit<=1; ++omit) {
        const Row *rows=para?paras:lines; size_t count=para?COUNT(paras):COUNT(lines);
        __block size_t i=0; __block BOOL ok=YES;
        NSStringEnumerationOptions opts=(para?NSStringEnumerationByParagraphs:NSStringEnumerationByLines)
            | (reverse?NSStringEnumerationReverse:0) | (omit?NSStringEnumerationSubstringNotRequired:0);
        [s enumerateSubstringsInRange:NSMakeRange(0,[s length]) options:opts usingBlock:^(NSString *sub, NSRange r, NSRange encl, BOOL *stop) {
            if (i>=count) {ok=NO;*stop=YES;return;}
            Row row=rows[reverse?count-1-i:i];
            if (r.location!=row.start || r.length!=row.contents-row.start ||
                encl.location!=row.start || encl.length!=row.end-row.start) ok=NO;
            if (omit ? sub!=nil : ![sub isEqualToString:[s substringWithRange:r]]) ok=NO;
            ++i;
        }];
        CHECK(ok && i==count);
    }
    __block unsigned seen=0; __block BOOL ok=YES;
    [s enumerateLinesUsingBlock:^(NSString *sub, BOOL *stop) {
        Row row=lines[seen]; if (![sub isEqualToString:[s substringWithRange:NSMakeRange(row.start,row.contents-row.start)]]) ok=NO;
        if (++seen==4) *stop=YES;
    }];
    CHECK(ok && seen==4);
    seen=0;
    [@"\r\n" enumerateLinesUsingBlock:^(NSString *sub, BOOL *stop) {if ([sub length]) ok=NO; ++seen;}];
    [@"" enumerateLinesUsingBlock:^(NSString *sub, BOOL *stop) {ok=NO;}];
    CHECK(ok && seen==1);

    /* A one-unit selection containing only the LF half of CRLF cannot
     * underflow a substring range, or escape the selection. */
    seen=0;
    [s enumerateSubstringsInRange:NSMakeRange(4,1) options:NSStringEnumerationByLines
                       usingBlock:^(NSString *sub, NSRange r, NSRange encl, BOOL *stop) {
        if ([sub length]!=0 || r.location!=4 || r.length!=0 || encl.location!=4 || encl.length!=1) ok=NO;
        ++seen;
    }];
    CHECK(ok && seen==1);

    /* Delete the first enclosing range, then grow the second, without
     * accidentally restarting at newly inserted text. */
    NSMutableString *m=[NSMutableString stringWithString:@"A\r\nB\nC"];
    seen=0;
    [m enumerateSubstringsInRange:NSMakeRange(0,[m length]) options:NSStringEnumerationByLines
                        usingBlock:^(NSString *sub, NSRange r, NSRange encl, BOOL *stop) {
        if (seen==0 && [sub isEqualToString:@"A"]) [m deleteCharactersInRange:encl];
        else if (seen==1 && r.location==0 && [sub isEqualToString:@"B"]) [m replaceCharactersInRange:encl withString:@"expanded"];
        else if (seen!=2 || r.location!=8 || ![sub isEqualToString:@"C"]) ok=NO;
        if (++seen>3) *stop=YES;
    }];
    CHECK(ok && seen==3 && [m isEqualToString:@"expandedC"]);
    puts("PASS block enumeration: line/paragraph x forward/reverse x text/no text, early stop, empty, mutable receiver");
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if (bounds() || enumeration()) return 1; puts("FOUNDATION TEXT BOUNDARIES OK"); }
#else
    if (bounds()) return 1;
    puts("FOUNDATION TEXT SCANNER OK");
#endif
    return 0;
}
