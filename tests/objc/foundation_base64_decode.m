/* Ordinary Base64 data formatting. The host executes the shared production
 * grammar with an independent filter/padding/bit-stream oracle; guest uses
 * the public NSData string and data initializer paths. */
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/base64decode.h"
#endif
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
static const char alphabet[]="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
/* Independent encoder via bit extraction, not the production encoder. */
static size_t encode(const unsigned char *bytes,size_t n,char *encoded) {
    size_t bit=0,k=0;
    while(bit<n*8) {
        unsigned v=0;
        for(unsigned j=0;j<6;++j,++bit) {
            v*=2;
            if(bit<n*8)v+=(bytes[bit/8]>>(7-bit%8))&1;
        }
        encoded[k++]=alphabet[v];
    }
    while(k%4)encoded[k++]='=';
    encoded[k]=0;
    return k;
}
#ifndef __OBJC__
static int digit(unsigned c) {
    for(int i=0;i<64;++i)if(c==(unsigned char)alphabet[i])return i;
    return -1;
}
static bool reference(const unsigned char *src,size_t n,bool ignore,unsigned char *out,size_t *bytes) {
    unsigned char digits[16];size_t used=0;
    for(size_t i=0;i<n;++i) {
        if(src[i]=='=')digits[used++]=64;
        else {
            int v=digit(src[i]);
            if(v>=0)digits[used++]=(unsigned char)v;
            else if(!ignore)return false;
        }
    }
    if(used%4)return false;
    size_t pad=0;
    while(pad<used && digits[used-1-pad]==64)++pad;
    if(pad>2)return false;
    for(size_t i=0;i<used-pad;++i)if(digits[i]==64)return false;
    size_t k=0;
    unsigned byte=0,bits=0;
    for(size_t i=0;i<used-pad;++i)
        for(int b=5;b>=0;--b) {
            byte=(byte<<1)|((digits[i]>>b)&1);++bits;
            if(bits==8){out[k++]=(unsigned char)byte;byte=bits=0;}
        }
    *bytes=k;return true;
}
static bool production(const unsigned char *src,size_t n,bool ignore,unsigned char *out,size_t *bytes) {
    MWBase64Decoder d={0};size_t k=0;
    for(size_t i=0;i<n;++i) {
        unsigned char v[3];size_t count;
        if(!mw_base64_feed(&d,src[i],ignore,v,&count))return false;
        memcpy(out+k,v,count);k+=count;
    }
    *bytes=k;return mw_base64_complete(&d);
}
int main(void) {
    const unsigned char choices[]={'A','Z','g','/','=','!',0,255};unsigned syntax=0,roundtrip=0;
    unsigned possibilities=1;
    for(size_t n=0;n<=5;++n,possibilities*=8)for(unsigned i=0;i<possibilities;++i) {
        unsigned char src[6];unsigned code=i;
        for(size_t j=0;j<n;++j){src[j]=choices[code%8];code/=8;}
        for(unsigned flag=0;flag<2;++flag) {
            unsigned char expected[16],actual[16];size_t en=0,an=0;
            bool want=reference(src,n,flag,expected,&en),got=production(src,n,flag,actual,&an);
            CHECK(want==got && (!got || (en==an && !memcmp(expected,actual,en))));++syntax;
        }
    }
    for(unsigned value=0;value<65536;++value) {
        unsigned char bytes[2]={(unsigned char)value,(unsigned char)(value>>8)},got[3];
        char encoded[5];size_t n=encode(bytes,2,encoded),len=0;
        CHECK(production((const unsigned char *)encoded,n,false,got,&len)&&len==2&&!memcmp(got,bytes,2));++roundtrip;
        if(value<256) {
            n=encode(bytes,1,encoded);
            CHECK(production((const unsigned char *)encoded,n,false,got,&len)&&len==1&&got[0]==bytes[0]);++roundtrip;
        }
    }
    printf("PASS %u grammar/ignore cases and %u binary round trips\n",syntax,roundtrip);
    return 0;
}
#else
static bool same(NSData *value,const void *bytes,size_t n){
    return value && [value length]==n && (!n || !memcmp([value bytes],bytes,n));
}
static bool decode_both(const char *encoded,const unsigned char *raw,size_t n) {
    NSString *s=[NSString stringWithUTF8String:encoded];
    NSData *d=[NSData dataWithBytes:encoded length:strlen(encoded)];
    NSData *a=[[NSData alloc] initWithBase64EncodedString:s options:0];
    NSData *b=[[NSData alloc] initWithBase64EncodedData:d options:0];
    bool ok=same(a,raw,n)&&same(b,raw,n);[a release];[b release];return ok;
}
int main(void) {
    @autoreleasepool {
        const char *texts[]={"","f","fo","foo","foob","fooba","foobar"};
        const char *b64[]={"","Zg==","Zm8=","Zm9v","Zm9vYg==","Zm9vYmE=","Zm9vYmFy"};
        for(size_t i=0;i<7;++i)CHECK(decode_both(b64[i],(const unsigned char *)texts[i],strlen(texts[i])));
        for(unsigned v=0;v<256;++v) {
            @autoreleasepool {
                unsigned char bytes[3]={(unsigned char)v,(unsigned char)(255-v),(unsigned char)(v^85)};
                for(size_t n=1;n<=3;++n) {
                    char encoded[5];encode(bytes,n,encoded);CHECK(decode_both(encoded,bytes,n));
                }
            }
        }
        const char *invalid[]={"Zg","Zg=","A","A===","=Zg=","Z=g=","Zg==AAAA","AAA=AAAA","Zg==!"};
        for(size_t i=0;i<sizeof invalid/sizeof invalid[0];++i) {
            NSString *s=[NSString stringWithUTF8String:invalid[i]];
            NSData *d=[NSData dataWithBytes:invalid[i] length:strlen(invalid[i])];
            CHECK(![[NSData alloc] initWithBase64EncodedString:s options:0]);
            CHECK(![[NSData alloc] initWithBase64EncodedData:d options:0]);
        }
        const char decorated[]=" Z\ng=\r=\t!";
        NSData *raw=[NSData dataWithBytes:decorated length:sizeof decorated-1];
        CHECK(![[NSData alloc] initWithBase64EncodedData:raw options:0]);
        NSDataBase64DecodingOptions ignore=NSDataBase64DecodingIgnoreUnknownCharacters;
        NSData *decoded=[[NSData alloc] initWithBase64EncodedData:raw options:ignore];
        CHECK(same(decoded,"f",1));[decoded release];
        decoded=[[NSData alloc] initWithBase64EncodedString:@" Z\ng=\r=\t!" options:ignore];
        CHECK(same(decoded,"f",1));[decoded release];
        CHECK(![[NSData alloc] initWithBase64EncodedString:@"Zg== A" options:ignore]);
        // NUL and non-ASCII are non-alphabet data, not terminators.
        const unichar units[]={'Z','g','=','=',0,' ',0x2603};
        NSString *embedded=[NSString stringWithCharacters:units length:7];
        CHECK(![[NSData alloc] initWithBase64EncodedString:embedded options:0]);
        decoded=[[NSData alloc] initWithBase64EncodedString:embedded options:ignore];
        CHECK(same(decoded,"f",1));[decoded release];
        const unsigned char embeddedBytes[]={'Z','g','=','=',0,' ',255};
        raw=[NSData dataWithBytes:embeddedBytes length:sizeof embeddedBytes];
        CHECK(![[NSData alloc] initWithBase64EncodedData:raw options:0]);
        decoded=[[NSData alloc] initWithBase64EncodedData:raw options:ignore];
        CHECK(same(decoded,"f",1));[decoded release];
        unsigned char payload[96];for(size_t i=0;i<sizeof payload;++i)payload[i]=(unsigned char)(i*11);
        NSData *source=[NSData dataWithBytes:payload length:sizeof payload];
        NSString *wrapped=[source base64EncodedStringWithOptions:NSDataBase64Encoding64CharacterLineLength|NSDataBase64EncodingEndLineWithLineFeed];
        decoded=[[NSData alloc] initWithBase64EncodedString:wrapped options:ignore];
        CHECK(same(decoded,payload,sizeof payload));[decoded release];
        puts("PASS foundation-base64-decode: padded binary data, strict/ignore options, and length-aware strings");
    }
    return 0;
}
#endif
