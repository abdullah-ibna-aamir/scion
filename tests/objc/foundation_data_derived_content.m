/* Ordinary value/slice behavior independent of concrete NSData backing. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/datacontent.h"
#endif
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)
#ifndef __OBJC__
typedef struct {uint8_t b[4];size_t n;} Sample;
int main(void){
    const uint8_t alphabet[]={0,1,128,255};
    Sample sample[341];size_t k=0;
    for(size_t n=0,limit=1;n<=4;n++,limit*=4)for(size_t pattern=0;pattern<limit;pattern++){
        Sample s={{0,0,0,0},n};size_t code=pattern;
        for(size_t i=0;i<n;i++){s.b[i]=alphabet[code%4];code/=4;}
        sample[k++]=s;
    }
    CHECK(k==341);size_t pairs=0;
    for(size_t i=0;i<k;i++){
        size_t hash=5381;for(size_t j=0;j<sample[i].n;j++)hash=(hash<<5)+hash+sample[i].b[j];
        CHECK(mw_content_hash(sample[i].b,sample[i].n)==hash);
        for(size_t j=0;j<k;j++){
            bool equal=sample[i].n==sample[j].n&&!memcmp(sample[i].b,sample[j].b,sample[i].n);
            CHECK(mw_content_equal(sample[i].b,sample[i].n,sample[j].b,sample[j].n)==equal);
            if(equal)CHECK(mw_content_hash(sample[i].b,sample[i].n)==mw_content_hash(sample[j].b,sample[j].n));
            ++pairs;
        }
    }
    size_t ranges=0;
    for(size_t n=0;n<=24;n++)for(size_t at=0;at<=26;at++)for(size_t len=0;len<=26;len++){
        CHECK(mw_content_range(n,at,len)==(at+len<=n));
        CHECK(mw_content_prefix(n,len)==(n<len?n:len));
        ++ranges;
    }
    CHECK(mw_content_range(SIZE_MAX,SIZE_MAX,0));
    CHECK(!mw_content_range(6,1,SIZE_MAX));
    CHECK(!mw_content_range(SIZE_MAX,SIZE_MAX,1));
    CHECK(mw_content_equal(NULL,0,NULL,0)&&mw_content_hash(NULL,0)==5381);
    uint8_t longA[81]={0},longB[81]={0};longB[80]=1;
    CHECK(!mw_content_equal(longA,81,longB,81));
    CHECK(mw_content_hash(longA,81)==mw_content_hash(longB,81)); /* permitted collision */
    printf("PASS %zu independent data equality pair cases, %zu bounded slice/prefix cases and zero/long boundaries\n",pairs,ranges);
    return 0;
}
#else
static const uint8_t bytes[]={0,0x10,0xff,0x41,0x00,0x80};
@interface DocumentData : NSData
@end
@implementation DocumentData
- (NSUInteger)length{return sizeof bytes;}
- (const void *)bytes{return bytes;}
@end
@interface EmptyDocumentData : NSData
@end
@implementation EmptyDocumentData
- (NSUInteger)length{return 0;}
- (const void *)bytes{return NULL;}
@end
int main(void){
    @autoreleasepool {
        NSData *d=[[[DocumentData alloc] init] autorelease];
        NSData *plain=[NSData dataWithBytes:bytes length:sizeof bytes];
        CHECK([d isEqualToData:plain]&&[plain isEqualToData:d]&&[d isEqual:plain]&&[d hash]==[plain hash]);
        CHECK([[NSSet setWithObject:d] containsObject:plain]&&[[NSSet setWithObject:plain] containsObject:d]);
        const uint8_t different[]={0,0x10,0xff,0x41,0x00,0x81};
        NSData *other=[NSData dataWithBytes:different length:sizeof different];
        CHECK(![d isEqualToData:other]&&![other isEqualToData:d]&&![d isEqualToData:nil]);
        CHECK(![d isEqualToData:[NSData dataWithBytes:bytes length:sizeof bytes-1]]);
        uint8_t prefix[8];memset(prefix,0x55,sizeof prefix);
        [d getBytes:prefix length:2];
        CHECK(!memcmp(prefix,bytes,2)&&prefix[2]==0x55);
        [d getBytes:prefix length:sizeof prefix];CHECK(!memcmp(prefix,bytes,sizeof bytes)&&prefix[6]==0x55);
        memset(prefix,0x55,sizeof prefix);
        [d getBytes:prefix range:NSMakeRange(2,3)];
        CHECK(!memcmp(prefix,bytes+2,3)&&prefix[3]==0x55);
        [d getBytes:NULL range:NSMakeRange(sizeof bytes,0)];
        [d getBytes:NULL length:0];
        NSData *slice=[d subdataWithRange:NSMakeRange(1,4)];
        CHECK([slice isEqualToData:[NSData dataWithBytes:bytes+1 length:4]]&&! [slice isKindOfClass:[NSMutableData class]]);
        CHECK([[d subdataWithRange:NSMakeRange(sizeof bytes,0)] length]==0);
        __block unsigned calls=0;__block BOOL match=NO;
        [d enumerateByteRangesUsingBlock:^(const void *p,NSRange r,BOOL *stop){
            ++calls;match=r.location==0&&r.length==sizeof bytes&&p&&!memcmp(p,bytes,sizeof bytes);*stop=YES;
        }];
        CHECK(calls==1&&match);
        NSData *empty=[[[EmptyDocumentData alloc] init] autorelease],*plainEmpty=[NSData data];
        CHECK([empty isEqualToData:plainEmpty]&&[plainEmpty isEqualToData:empty]&&[empty hash]==[plainEmpty hash]);
        [empty getBytes:NULL length:12];[empty getBytes:NULL range:NSMakeRange(0,0)];
        CHECK([[empty subdataWithRange:NSMakeRange(0,0)] length]==0);
        NSData *copy=[d copy];CHECK([copy isEqualToData:plain]);[copy release];
        unsigned caught=0;
        @try{(void)[d subdataWithRange:NSMakeRange(1,NSUIntegerMax)];}@catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        @try{[d getBytes:prefix range:NSMakeRange(sizeof bytes+1,0)];}@catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++caught;}
        CHECK(caught==2);
        puts("PASS foundation-data-derived-content: primitive-backed value equality/hash, slices, bounded copies and enumeration");
    }
    return 0;
}
#endif
