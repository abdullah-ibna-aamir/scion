#include <stdio.h>
#include <string.h>
#include "../../src/appkit/coretext_name_table.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static void put(unsigned char *p,unsigned v){p[0]=(unsigned char)(v>>8);p[1]=(unsigned char)v;}
static void record(unsigned char *p,unsigned platform,unsigned encoding,unsigned lang,unsigned name,unsigned len,unsigned off){
    put(p,platform);put(p+2,encoding);put(p+4,lang);put(p+6,name);put(p+8,len);put(p+10,off);
}
static int names(void){
    unsigned cases=0;MWCTNameSlice s;
    unsigned char t[128]={0};put(t,0);put(t+2,3);put(t+4,42);
    record(t+6,3,1,0x411,5,4,0);record(t+18,3,1,0x409,5,4,4);record(t+30,0,3,0,5,4,8);
    memcpy(t+42,"\0J\0P\0U\0S\0U\0N",12);
    CHECK(mw_ct_name_slice(t,54,5,0,&s)&&s.offset==50&&s.length==4&&!s.englishUS);
    CHECK(mw_ct_name_slice(t,54,5,1,&s)&&s.offset==46&&s.length==4&&s.englishUS);
    CHECK(!mw_ct_name_slice(t,54,6,0,&s));
    /* A malformed higher-priority record cannot hide remaining real names. */
    put(t+38,3);CHECK(mw_ct_name_slice(t,54,5,0,&s)&&s.offset==42);put(t+38,4);
    put(t+40,120);CHECK(mw_ct_name_slice(t,54,5,0,&s)&&s.offset==42);put(t+40,8);
    for(size_t n=0;n<42;n++){CHECK(!mw_ct_name_slice(t,n,5,0,&s));cases++;}
    CHECK(!mw_ct_name_slice(NULL,54,5,0,&s));
    put(t+2,0xffff);CHECK(!mw_ct_name_slice(t,54,5,0,&s));put(t+2,3);
    put(t+4,5);CHECK(!mw_ct_name_slice(t,54,5,0,&s));put(t+4,42);
    put(t,2);CHECK(!mw_ct_name_slice(t,54,5,0,&s));put(t,0);
    unsigned char pair[]={0xd8,0x3d,0xde,0x00},bad[]={0xd8,0x3d,0x00,0x41},low[]={0xdc,0,0,65};
    CHECK(mw_ct_name_utf16(pair,4)&&!mw_ct_name_utf16(pair,2)&&!mw_ct_name_utf16(pair,3));
    CHECK(!mw_ct_name_utf16(bad,4)&&!mw_ct_name_utf16(low,4));
    printf("PASS %u truncated-directory extents and 14 record/Unicode checks\n",cases);return 0;
}
#ifdef __OBJC__
static unsigned be(const UInt8 *p){return ((unsigned)p[0]<<8)|p[1];}
static CFStringRef windowsEnglish(CFDataRef table,unsigned id){
    const UInt8 *d=[(NSData *)table bytes];CFIndex len=(CFIndex)[(NSData *)table length];
    if(len<6)return NULL;unsigned count=be(d+2),storage=be(d+4);
    if(6+12*count>(unsigned)len||storage>(unsigned)len)return NULL;
    for(unsigned i=0;i<count;i++){
        const UInt8 *r=d+6+12*i;unsigned n=be(r+8),off=be(r+10);
        if(be(r)==3&&be(r+2)==1&&be(r+4)==0x409&&be(r+6)==id&&n&&storage+off+n<=(unsigned)len)
            return CFStringCreateWithBytes(kCFAllocatorDefault,d+storage+off,n,kCFStringEncodingUTF16BE,false);
    }return NULL;
}
static int fontNames(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CFStringRef aliases[]={CFSTR("Helvetica"),CFSTR("Helvetica-Bold"),CFSTR("Menlo-Regular")};
    CFStringRef keys[]={kCTFontCopyrightNameKey,kCTFontVersionNameKey,kCTFontTrademarkNameKey,kCTFontManufacturerNameKey,
        kCTFontDesignerNameKey,kCTFontDescriptionNameKey,kCTFontVendorURLNameKey,kCTFontDesignerURLNameKey,kCTFontLicenseNameKey,kCTFontLicenseURLNameKey};
    unsigned ids[]={0,5,7,8,9,10,11,12,13,14};
    for(unsigned f=0;f<3;f++){
        CTFontRef font=CTFontCreateWithName(aliases[f],20,NULL);CHECK(font);
        CFDataRef table=CTFontCopyTable(font,0x6e616d65u,0);CHECK(table);
        for(unsigned i=0;i<10;i++){
            CFStringRef expected=windowsEnglish(table,ids[i]),plain=CTFontCopyName(font,keys[i]);
            CFStringRef lang=NULL,localized=CTFontCopyLocalizedName(font,keys[i],&lang);
            CHECK(expected&&plain&&localized&&lang&&CFStringGetLength(expected)>0);
            CHECK(CFEqual(expected,plain)&&CFEqual(expected,localized)&&CFEqual(lang,CFSTR("en-US")));
            CFRelease(expected);CFRelease(plain);CFRelease(localized);CFRelease(lang);
        }
        CFStringRef logical=CTFontCopyName(font,kCTFontPostScriptNameKey);
        CHECK(logical&&CFEqual(logical,aliases[f]));CFRelease(logical);
        CFStringRef lang=CFSTR("sentinel");
        CHECK(!CTFontCopyLocalizedName(font,CFSTR("NoSuchNameKey"),&lang)&&!lang);
        CHECK(!CTFontCopyName(font,CFSTR("NoSuchNameKey")));
        CFRelease(table);CFRelease(font);
    }return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(names()||fontNames())return 1;puts("CT FONT NAME METADATA OK");}
#else
    if(names())return 1;
    puts("CT FONT NAME METADATA HOST OK");
#endif
    return 0;
}
