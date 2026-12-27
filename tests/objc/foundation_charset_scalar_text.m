/* Ordinary character-set search, trim and split with supplementary
 * scalars and UTF16 range coordinates. Host evaluates the actual pure
 * model against a separate forward reference tokenizer. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/scalartext.h"
#endif
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)
#ifndef __OBJC__
typedef struct{size_t at,n;uint32_t value;} Ref;
static uint16_t read_unit(void *p,size_t n){return ((uint16_t*)p)[n];}
static bool member(void *p,uint32_t c){
    unsigned mask=*(unsigned*)p;
    unsigned bit=c=='a'?1:c==0?2:c==0x1f600?4:c>=0xd800&&c<=0xdfff?8:16;
    return (mask&bit)!=0;
}
static size_t reference(const uint16_t *u,size_t from,size_t end,Ref *out) {
    size_t n=0;
    while(from<end) {
        size_t i=from++;uint32_t c=u[i];
        if(c>=55296&&c<56320&&from<end&&u[from]>=56320&&u[from]<57344)
            c=65536+(c-55296)*1024+(u[from++]-56320);
        out[n++]=(Ref){i,from-i,c};
    }
    return n;
}
typedef struct {Ref ranges[8];size_t n;} Segments;
static void emit(void *ctx,size_t at,size_t length){
    Segments *s=ctx;s->ranges[s->n++]=(Ref){at,length,0};
}
int main(void){
    const uint16_t alphabet[]={'a','b',0,0xd83d,0xde00,0xdc00};
    const unsigned masks[]={0,1,2,4,8,16,5,31};
    size_t queries=0,documents=0;
    for(size_t n=0,power=1;n<=4;n++,power*=6)for(size_t coding=0;coding<power;coding++) {
        uint16_t u[4];size_t tmp=coding;
        for(size_t i=0;i<n;i++){u[i]=alphabet[tmp%6];tmp/=6;}
        for(size_t mi=0;mi<sizeof masks/sizeof masks[0];mi++) {
            unsigned mask=masks[mi]; MWScalarView v={u,read_unit,&mask,member};
            for(size_t lo=0;lo<=n;lo++)for(size_t hi=lo;hi<=n;hi++) {
                Ref tokens[4];size_t k=reference(u,lo,hi,tokens);
                for(unsigned mode=0;mode<4;mode++) {
                    bool reverse=(mode&1)!=0,anchored=(mode&2)!=0;
                    Ref expected={SIZE_MAX,0,0};
                    for(size_t q=0;q<k;q++){
                        Ref token=tokens[reverse?k-q-1:q];
                        if(member(&mask,token.value)){expected=token;break;}
                        if(anchored)break;
                    }
                    MWScalarSpan got=mw_scalar_find(v,lo,hi,reverse,anchored);
                    CHECK(got.location==expected.at&&got.length==expected.n&&got.scalar==expected.value);++queries;
                }
                size_t first=0,last=k;
                while(first<last&&member(&mask,tokens[first].value))first++;
                while(last>first&&member(&mask,tokens[last-1].value))last--;
                size_t begin=first<k?tokens[first].at:hi,finish=last>first?tokens[last-1].at+tokens[last-1].n:begin;
                MWScalarSpan trimmed=mw_scalar_trim(v,lo,hi);
                CHECK(trimmed.location==begin&&trimmed.length==finish-begin);
                Segments actual={0},expected={0};size_t from=lo;
                for(size_t q=0;q<k;q++)if(member(&mask,tokens[q].value)){
                    emit(&expected,from,tokens[q].at-from);from=tokens[q].at+tokens[q].n;
                }
                emit(&expected,from,hi-from);mw_scalar_split(v,lo,hi,&actual,emit);
                CHECK(actual.n==expected.n);
                for(size_t q=0;q<actual.n;q++)CHECK(actual.ranges[q].at==expected.ranges[q].at&&actual.ranges[q].n==expected.ranges[q].n);
                ++documents;
            }
        }
    }
    printf("PASS %zu scalar character-set search cases, %zu trim/split window cases\n",queries,documents);return 0;
}
#else
static bool matches(NSRange r,NSUInteger at,NSUInteger length){return r.location==at&&r.length==length;}
int main(void){
    @autoreleasepool {
        unichar delimiter[]={0xd83d,0xde00,';'};
        NSCharacterSet *set=[NSCharacterSet characterSetWithCharactersInString:[NSString stringWithCharacters:delimiter length:3]];
        CHECK([set longCharacterIsMember:0x1f600]&&![set characterIsMember:0xd83d]);
        unichar data[]={0xd83d,0xde00,'A',0xd83d,0xde00,0xd83d,0xde00,'B',';',0xd83d,0xde00};
        NSString *s=[NSString stringWithCharacters:data length:11];
        CHECK(matches([s rangeOfCharacterFromSet:set],0,2));
        CHECK(matches([s rangeOfCharacterFromSet:set options:NSBackwardsSearch],9,2));
        CHECK(matches([s rangeOfCharacterFromSet:set options:NSAnchoredSearch],0,2));
        CHECK(matches([s rangeOfCharacterFromSet:set options:NSBackwardsSearch|NSAnchoredSearch],9,2));
        CHECK(matches([s rangeOfCharacterFromSet:set options:0 range:NSMakeRange(2,7)],3,2));
        CHECK(matches([s rangeOfCharacterFromSet:set options:NSBackwardsSearch range:NSMakeRange(2,7)],8,1));
        CHECK(matches([s rangeOfCharacterFromSet:set options:NSAnchoredSearch range:NSMakeRange(2,7)],NSNotFound,0));
        CHECK(matches([s rangeOfCharacterFromSet:set options:0 range:NSMakeRange(1,1)],NSNotFound,0));
        CHECK(matches([s rangeOfCharacterFromSet:set options:NSBackwardsSearch range:NSMakeRange(0,1)],NSNotFound,0));
        CHECK(matches([s rangeOfCharacterFromSet:set options:0 range:NSMakeRange(11,0)],NSNotFound,0));
        CHECK([[s stringByTrimmingCharactersInSet:set] isEqualToString:[s substringWithRange:NSMakeRange(2,6)]]);
        CHECK(([[s componentsSeparatedByCharactersInSet:set] isEqualToArray:@[@"",@"A",@"",@"B",@"",@""]]));
        CHECK(([[ @"" componentsSeparatedByCharactersInSet:set] isEqualToArray:@[@""]]));
        NSString *only=[NSString stringWithCharacters:delimiter length:3];
        CHECK([[only stringByTrimmingCharactersInSet:set] isEqualToString:@""]);
        CHECK(([[only componentsSeparatedByCharactersInSet:set] isEqualToArray:@[@"",@"",@""]]));
        unichar other[]={0xd83d,0xde01,0,0xd83d,0xde00};
        NSString *different=[NSString stringWithCharacters:other length:5];
        CHECK(matches([different rangeOfCharacterFromSet:set],3,2));
        CHECK([[different stringByTrimmingCharactersInSet:set] length]==3);
        NSCharacterSet *notSet=[set invertedSet];
        CHECK(matches([different rangeOfCharacterFromSet:notSet],0,2));
        CHECK(matches([different rangeOfCharacterFromSet:notSet options:NSBackwardsSearch],2,1));
        unichar accent[]={'u',0x0308};
        NSString *decomposed=[NSString stringWithCharacters:accent length:2];
        NSCharacterSet *precomposed=[NSCharacterSet characterSetWithRange:NSMakeRange(0x00fc,1)];
        CHECK(matches([decomposed rangeOfCharacterFromSet:precomposed],NSNotFound,0));
        unsigned caught=0;
        @try{(void)[s rangeOfCharacterFromSet:nil];}@catch(NSException*e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{(void)[s stringByTrimmingCharactersInSet:nil];}@catch(NSException*e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{(void)[s componentsSeparatedByCharactersInSet:nil];}@catch(NSException*e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{(void)[s rangeOfCharacterFromSet:set options:0 range:NSMakeRange(1,NSUIntegerMax)];}@catch(NSException*e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        CHECK(caught==4);
        puts("PASS foundation-charset-scalar-text: supplementary search ranges, trim, split, and boundaries");
    }
    return 0;
}
#endif
