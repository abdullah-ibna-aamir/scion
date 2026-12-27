/* Ordinary document text preserving embedded NUL and UTF-8 scalar bytes.
 * Host checks production pure codec against independent scalar decoder.
 * Guest calls public NSString/NSData initializers and length methods. */
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/utf8text.h"
#endif
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)

static size_t units_for(uint32_t cp,uint16_t out[2]) {
    if(cp<0x10000){out[0]=(uint16_t)cp;return 1;}
    uint32_t offset=cp-0x10000;
    out[0]=(uint16_t)(0xd800+offset/1024);out[1]=(uint16_t)(0xdc00+offset%1024);return 2;
}
/* Independent reference decodes leading-bit patterns and reconstructs
 * values arithmetically, rejecting overlong and nonscalar results. */
static bool reference_scalar(const unsigned char *s,size_t n,size_t *consumed,uint32_t *value) {
    if(!n)return false;
    unsigned char first=s[0];unsigned length;uint32_t cp,min;
    if(first<128){length=1;cp=first;min=0;}
    else if(first<224 && first>=192){length=2;cp=first-192;min=128;}
    else if(first<240 && first>=224){length=3;cp=first-224;min=2048;}
    else if(first<248 && first>=240){length=4;cp=first-240;min=65536;}
    else return false;
    if(length>n)return false;
    for(unsigned i=1;i<length;++i){
        if(s[i]<128||s[i]>191)return false;
        cp=cp*64+(s[i]-128);
    }
    if(cp<min||cp>0x10ffff||(cp>=0xd800&&cp<=0xdfff))return false;
    *consumed=length;*value=cp;return true;
}
#ifndef __OBJC__
static bool reference_valid(const unsigned char *s,size_t n) {
    for(size_t i=0;i<n;) {
        uint32_t cp;size_t k;
        if(!reference_scalar(s+i,n-i,&k,&cp))return false;
        i+=k;
    }
    return true;
}
int main(void) {
    unsigned scalars=0,bytes=0;
    for(uint32_t cp=0;cp<=0x10ffff;++cp) {
        if(cp>=0xd800&&cp<=0xdfff)continue;
        uint16_t units[2];size_t n=units_for(cp,units),k=0,measure=0;
        unsigned char encoded[5]={0,0,0,0,99};
        CHECK(mw_text_utf8_encode(units,n,false,NULL,4,&measure));
        CHECK(mw_text_utf8_encode(units,n,false,encoded,4,&k));
        CHECK(k==measure&&encoded[4]==99&&mw_text_utf8_valid(encoded,k));
        uint32_t reconstructed;size_t read;
        CHECK(reference_scalar(encoded,k,&read,&reconstructed)&&read==k&&reconstructed==cp);
        CHECK(!mw_text_utf8_encode(units,n,false,NULL,k-1,&measure));++scalars;
    }
    for(unsigned a=0;a<256;++a) {
        unsigned char s[2]={(unsigned char)a,0};
        CHECK(mw_text_utf8_valid(s,1)==reference_valid(s,1));++bytes;
        for(unsigned b=0;b<256;++b){
            s[1]=(unsigned char)b;
            CHECK(mw_text_utf8_valid(s,2)==reference_valid(s,2));++bytes;
        }
    }
    const unsigned char malformed[][4]={{0xe0,0x80,0x80,0},{0xed,0xa0,0x80,0},{0xf0,0x80,0x80,0x80},
        {0xf4,0x90,0x80,0x80},{0xf5,0x80,0x80,0x80},{0xe2,0x82,0,0}};
    const size_t lengths[]={3,3,4,4,4,2};
    for(size_t i=0;i<6;++i)CHECK(!mw_text_utf8_valid(malformed[i],lengths[i]));
    uint16_t bad[]={0xd800,'A',0xdc00};unsigned char output[8];size_t k=0;
    CHECK(!mw_text_utf8_encode(bad,3,false,output,sizeof output,&k));
    CHECK(mw_text_utf8_encode(bad,3,true,output,sizeof output,&k));
    CHECK(k==7&&!memcmp(output,(unsigned char[]){0xef,0xbf,0xbd,'A',0xef,0xbf,0xbd},7));
    CHECK(mw_text_utf8_encode(NULL,0,false,NULL,0,&k)&&k==0);
    printf("PASS %u scalar encodings, %u byte validation sequences and malformed/lossy boundary cases\n",scalars,bytes);
    return 0;
}
#else
static bool same(NSData *d,const unsigned char *bytes,size_t n){
    return d&&[d length]==n&&(!n||!memcmp([d bytes],bytes,n));
}
int main(void) {
    @autoreleasepool {
        const unichar input[]={'A',0,0x00e9,0x20ac,0xd83d,0xde00,'B'};
        const unsigned char expected[]={0x41,0,0xc3,0xa9,0xe2,0x82,0xac,0xf0,0x9f,0x98,0x80,0x42};
        NSString *text=[NSString stringWithCharacters:input length:7];
        NSData *d=[text dataUsingEncoding:NSUTF8StringEncoding];
        CHECK(same(d,expected,sizeof expected));
        CHECK([text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]==sizeof expected);
        CHECK(same([text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO],expected,sizeof expected));
        CHECK([text lengthOfBytesUsingEncoding:NSASCIIStringEncoding]==0);
        CHECK([text lengthOfBytesUsingEncoding:NSISOLatin1StringEncoding]==0);
        NSString *decoded=[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        CHECK(decoded&&[decoded length]==7&&[decoded isEqualToString:text]);[decoded release];

        const unichar latin[]={'x',0,0x00e9};
        NSString *latinText=[NSString stringWithCharacters:latin length:3];
        CHECK([latinText lengthOfBytesUsingEncoding:NSISOLatin1StringEncoding]==3);
        CHECK([latinText lengthOfBytesUsingEncoding:NSASCIIStringEncoding]==0);
        CHECK([latinText lengthOfBytesUsingEncoding:NSUTF8StringEncoding]==4);
        const unichar ascii[]={'x',0,'y'};
        NSString *asciiText=[NSString stringWithCharacters:ascii length:3];
        CHECK([asciiText lengthOfBytesUsingEncoding:NSASCIIStringEncoding]==3);

        const uint32_t boundaries[]={0,1,0x7f,0x80,0x7ff,0x800,0xd7ff,0xe000,0xffff,0x10000,0x1f600,0x10ffff};
        for(size_t i=0;i<sizeof boundaries/sizeof boundaries[0];++i) {
            uint16_t units[2];size_t count=units_for(boundaries[i],units);
            NSString *s=[NSString stringWithCharacters:units length:count];
            NSData *v=[s dataUsingEncoding:NSUTF8StringEncoding];size_t consumed;uint32_t value;
            CHECK(v && [v length]==[s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
            CHECK(reference_scalar([v bytes],[v length],&consumed,&value));
            CHECK(consumed==[v length]&&value==boundaries[i]);
        }
        const unsigned char bad[][4]={{0x80,0,0,0},{0xc0,0x80,0,0},{0xe0,0x80,0x80,0},
           {0xed,0xa0,0x80,0},{0xf0,0x80,0x80,0x80},{0xf4,0x90,0x80,0x80},{0xe2,0x82,0,0}};
        const size_t lengths[]={1,2,3,3,4,4,2};
        for(size_t i=0;i<7;++i)
            CHECK(![[NSString alloc] initWithBytes:bad[i] length:lengths[i] encoding:NSUTF8StringEncoding]);
        CHECK(![NSString stringWithUTF8String:"\xc0\x80"]);
        CHECK([@"" lengthOfBytesUsingEncoding:NSUTF8StringEncoding]==0);
        CHECK(same([@"" dataUsingEncoding:NSUTF8StringEncoding],NULL,0));
        puts("PASS foundation-utf8-data: lossless embedded NUL, scalar byte counts and malformed UTF8 rejection");
    }
    return 0;
}
#endif
