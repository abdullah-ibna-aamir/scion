/* Actual public NSString/NSData guest contracts; independent arithmetic
 * reference for the production Unicode codec in the host build. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/widetext.h"
#endif
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)
static size_t reference_units(uint32_t c,uint16_t *units) {
    if(c<65536){units[0]=(uint16_t)c;return 1;}
    uint32_t v=c-65536;units[0]=(uint16_t)(55296+v/1024);
    units[1]=(uint16_t)(56320+v%1024);return 2;
}
static void reference_word(uint32_t c,unsigned width,bool big,unsigned char *out) {
    unsigned char reversed[4];
    for(unsigned i=0;i<width;i++){reversed[i]=(unsigned char)(c%256);c/=256;}
    for(unsigned i=0;i<width;i++)out[i]=reversed[big?width-i-1:i];
}
static size_t reference_text(const uint32_t *c,size_t n,unsigned width,bool big,bool bom,unsigned char *out) {
    size_t count=0;
    if(bom){reference_word(0xfeff,width,big,out);count=width;}
    for(size_t i=0;i<n;i++) {
        if(width==4){reference_word(c[i],4,big,out+count);count+=4;}
        else {
            uint16_t units[2];size_t k=reference_units(c[i],units);
            for(size_t j=0;j<k;j++){reference_word(units[j],2,big,out+count);count+=2;}
        }
    }
    return count;
}
static const uint32_t document[]={'A',0,0xe9,0x1f600,0xfeff,'Z'};
#ifndef __OBJC__
int main(void) {
    size_t cases=0,unitCases=0;
    for(uint32_t cp=0;cp<=0x10ffff;++cp) {
        if(cp>=0xd800 && cp<=0xdfff)continue;
        uint16_t units[2],decoded[2];size_t n=reference_units(cp,units);
        for(unsigned width=2;width<=4;width+=2)
            for(int mode=MWTextAuto;mode<=MWTextLittle;++mode) {
                enum MWTextEndian order=(enum MWTextEndian)mode;
                unsigned char expected[8],actual[9]={0,0,0,0,0,0,0,0,123};
                size_t expect=reference_text(&cp,1,width,order==MWTextBig,order==MWTextAuto,expected);
                size_t count=0,k=0,nonExternal=0;
                CHECK(mw_wide_encode(units,n,width,order,true,false,NULL,8,&count)&&count==expect);
                CHECK(mw_wide_encode(units,n,width,order,true,false,actual,8,&k)&&k==expect);
                CHECK(!memcmp(expected,actual,k)&&actual[8]==123);
                CHECK(mw_wide_encode(units,n,width,order,false,false,NULL,8,&nonExternal));
                CHECK(nonExternal==expect-(order==MWTextAuto?width:0));
                CHECK(mw_wide_decode(expected,expect,width,order,NULL,2,&count)&&count==n);
                CHECK(mw_wide_decode(expected,expect,width,order,decoded,2,&count)&&count==n&&!memcmp(units,decoded,n*sizeof *units));
                CHECK(!mw_wide_encode(units,n,width,order,true,false,NULL,expect-1,&count));
                CHECK(!mw_wide_decode(expected,expect,width,order,NULL,n-1,&count));++cases;
            }
    }
    for(uint32_t c=0;c<=0xffff;++c)for(int mode=MWTextBig;mode<=MWTextLittle;++mode) {
        uint16_t unit;unsigned char bytes[2];size_t n=0;
        reference_word(c,2,mode==MWTextBig,bytes);
        bool valid=!(c>=0xd800&&c<=0xdfff);
        CHECK(mw_wide_decode(bytes,2,2,(enum MWTextEndian)mode,&unit,1,&n)==valid);
        if(valid)CHECK(n==1&&unit==c);
        ++unitCases;
    }
    const uint16_t original[]={'A',0,0xe9,0xd83d,0xde00,0xfeff,'Z'};
    for(unsigned width=2;width<=4;width+=2)for(unsigned endian=0;endian<2;endian++) {
        unsigned char bytes[32];uint16_t recovered[8];size_t k;
        size_t n=reference_text(document,6,width,!!endian,true,bytes);
        CHECK(mw_wide_decode(bytes,n,width,MWTextAuto,recovered,8,&k)&&k==7&&!memcmp(recovered,original,sizeof original));
        n=reference_text(document,6,width,true,false,bytes);
        CHECK(mw_wide_decode(bytes,n,width,MWTextAuto,recovered,8,&k)&&k==7&&!memcmp(recovered,original,sizeof original));
        CHECK(!mw_wide_decode(bytes,n-1,width,MWTextAuto,NULL,8,&k));
    }
    uint32_t impossible[]={0xd800,0xdfff,0x110000,0xffffffff};
    for(size_t i=0;i<4;i++)for(unsigned endian=0;endian<2;endian++) {
        unsigned char bytes[4];size_t k;
        reference_word(impossible[i],4,!!endian,bytes);
        CHECK(!mw_wide_decode(bytes,4,4,endian?MWTextBig:MWTextLittle,NULL,2,&k));
    }
    uint16_t malformed[]={0xd800,'A',0xdc00};uint32_t replaced[]={0xfffd,'A',0xfffd};
    for(unsigned width=2;width<=4;width+=2) {
        unsigned char bytes[16],expected[16];size_t count;
        size_t expect=reference_text(replaced,3,width,true,false,expected);
        CHECK(!mw_wide_encode(malformed,3,width,MWTextBig,false,false,NULL,16,&count));
        CHECK(mw_wide_encode(malformed,3,width,MWTextBig,false,true,bytes,16,&count)&&count==expect&&!memcmp(bytes,expected,count));
    }
    size_t k;CHECK(mw_wide_decode(NULL,0,2,MWTextAuto,NULL,0,&k)&&!k);
    CHECK(mw_wide_encode(NULL,0,4,MWTextLittle,true,false,NULL,0,&k)&&!k);
    CHECK(!mw_wide_decode(NULL,2,2,MWTextAuto,NULL,4,&k));
    printf("PASS %zu scalar/encoding combinations, %zu isolated UTF16 units and BOM/malformed/lossy document cases\n",cases,unitCases);
    return 0;
}
#else
static bool same(NSData *d,const unsigned char *bytes,size_t n) {
    return d&&[d length]==n&&(!n||!memcmp([d bytes],bytes,n));
}
int main(void) {
    @autoreleasepool {
        uint16_t units[7];size_t count=0;
        for(size_t i=0;i<6;i++)count+=reference_units(document[i],units+count);
        NSString *s=[NSString stringWithCharacters:units length:count];
        CHECK([s length]==7);
        const NSStringEncoding encodings[2][3]={{NSUTF16StringEncoding,NSUTF16BigEndianStringEncoding,NSUTF16LittleEndianStringEncoding},
            {NSUTF32StringEncoding,NSUTF32BigEndianStringEncoding,NSUTF32LittleEndianStringEncoding}};
        for(unsigned row=0;row<2;row++) {
            unsigned width=2+2*row;
            for(unsigned col=0;col<3;col++) {
                NSStringEncoding e=encodings[row][col];
                unsigned char expected[32];size_t n=reference_text(document,6,width,col==1,col==0,expected);
                NSData *encoded=[s dataUsingEncoding:e];
                CHECK(same(encoded,expected,n));
                CHECK(same([s dataUsingEncoding:e allowLossyConversion:NO],expected,n));
                CHECK([s lengthOfBytesUsingEncoding:e]==n-(col==0?width:0));
                CHECK([s maximumLengthOfBytesUsingEncoding:e]>=[s lengthOfBytesUsingEncoding:e]);
                NSString *roundtrip=[[NSString alloc] initWithData:encoded encoding:e];
                CHECK(roundtrip&&[roundtrip isEqualToString:s]&&[roundtrip length]==7);
                [roundtrip release];
                CHECK(![[NSString alloc] initWithBytes:expected length:n-1 encoding:e]);
                CHECK([@"" lengthOfBytesUsingEncoding:e]==0);
            }
            for(unsigned j=0;j<3;j++) {
                unsigned char bytes[32];size_t n=reference_text(document,6,width,j!=0,j!=2,bytes);
                NSString *decoded=[[NSString alloc] initWithBytes:bytes length:n encoding:encodings[row][0]];
                CHECK([decoded isEqualToString:s]);[decoded release];
            }
            const uint16_t invalid[]={0xd800,'A',0xdc00};
            NSString *bad=[NSString stringWithCharacters:invalid length:3];
            CHECK(![bad dataUsingEncoding:encodings[row][1] allowLossyConversion:NO]);
            const uint32_t replacement[]={0xfffd,'A',0xfffd};
            unsigned char expected[16];size_t n=reference_text(replacement,3,width,true,false,expected);
            CHECK(same([bad dataUsingEncoding:encodings[row][1] allowLossyConversion:YES],expected,n));
        }
        const unsigned char loneSurrogate[]={0xd8,0,0,65};
        const unsigned char tooHigh[]={0,0x11,0,0};
        CHECK(![[NSString alloc] initWithBytes:loneSurrogate length:sizeof loneSurrogate encoding:NSUTF16BigEndianStringEncoding]);
        CHECK(![[NSString alloc] initWithBytes:tooHigh length:sizeof tooHigh encoding:NSUTF32BigEndianStringEncoding]);
        puts("PASS foundation-utf16-utf32-data: six encodings, embedded NUL, BOM order and exact lengths");
    }
    return 0;
}
#endif
