#include <stdio.h>
#include "../../src/appkit/coretext_cgfont_model.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
extern CGFontRef CTFontCopyGraphicsFont(CTFontRef,CTFontDescriptorRef *);
extern void CGFontRelease(CGFontRef);
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int sizeRules(void){
    unsigned cases=0;
    for(int q=1;q<=900;q++){double x=q*.125;CHECK(mw_ct_graphics_font_size(x)==x);cases++;}
    CHECK(mw_ct_graphics_font_size(0)==12&&mw_ct_graphics_font_size(-12)==12);
    CHECK(mw_ct_graphics_font_size(NAN)==12&&mw_ct_graphics_font_size(INFINITY)==12);
    printf("PASS %u explicit point-size cases and 4 default/invalid cases\n",cases);return 0;
}
#ifdef __OBJC__
static unsigned u16(const UInt8 *p){return ((unsigned)p[0]<<8)|p[1];}
static BOOL actualMetrics(CTFontRef f,CGFontRef cg,unsigned want){
    NSData *head=(NSData *)CTFontCopyTable(f,0x68656164,0),*maxp=(NSData *)CTFontCopyTable(f,0x6d617870,0);
    BOOL ok=NO;
    if(head.length>=20&&maxp.length>=6){
        unsigned upem=u16((const UInt8 *)head.bytes+18),count=u16((const UInt8 *)maxp.bytes+4);
        ok=count==want&&CGFontGetNumberOfGlyphs(cg)==count&&CGFontGetUnitsPerEm(cg)==(int)upem&&
            CTFontGetUnitsPerEm(f)==upem&&CTFontGetGlyphCount(f)==count&&upem>0;
    }
    [head release];[maxp release];return ok;
}
static BOOL named(CGFontRef f,CFStringRef expect){
    CFStringRef n=CGFontCopyPostScriptName(f),full=CGFontCopyFullName(f);
    BOOL ok=f&&n&&full&&CFEqual(n,expect)&&CFEqual(full,expect);
    if(n)CFRelease(n);if(full)CFRelease(full);return ok;
}
static int bridge(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CFStringRef names[]={CFSTR("Helvetica"),CFSTR("Helvetica-Bold"),CFSTR("Menlo-Regular")};
    unsigned counts[]={3748,3748,3787};
    const CGFloat pts[]={0,13.25,36};
    for(unsigned i=0;i<3;i++){
        CGFontRef cg=CGFontCreateWithFontName(names[i]);CHECK(named(cg,names[i]));
        for(unsigned k=0;k<3;k++){
            CTFontDescriptorRef requested=CTFontDescriptorCreateWithAttributes((CFDictionaryRef)@{(id)kCTFontSizeAttribute:@99});
            CTFontRef f=CTFontCreateWithGraphicsFont(cg,pts[k],NULL,requested);
            CHECK(f&&CTFontGetSize(f)==(pts[k]?pts[k]:12)&&actualMetrics(f,cg,counts[i]));
            CFStringRef fontName=CTFontCopyPostScriptName(f);CHECK(fontName&&CFEqual(fontName,names[i]));CFRelease(fontName);
            CTFontDescriptorRef out=NULL;CGFontRef copied=CTFontCopyGraphicsFont(f,&out);CHECK(out&&copied);
            CFRelease(f);CHECK(named(copied,names[i])&&CGFontGetNumberOfGlyphs(copied)==counts[i]&&CGFontGetUnitsPerEm(copied)==CGFontGetUnitsPerEm(cg));
            CTFontRef fromCopied=CTFontCreateWithGraphicsFont(copied,0,NULL,NULL);CHECK(fromCopied&&CTFontGetSize(fromCopied)==12);
            CFRelease(fromCopied);CGFontRelease(copied);CFRelease(out);CFRelease(requested);
        }CGFontRelease(cg);
    }
    CGFontRef lower=CGFontCreateWithFontName(CFSTR("helvetica-bold"));CHECK(named(lower,CFSTR("Helvetica-Bold")));CGFontRelease(lower);
    CGFontRef bold=CGFontCreateWithFontName(CFSTR("Helvetica Bold"));CHECK(named(bold,CFSTR("Helvetica-Bold")));
    CTFontDescriptorRef width=CTFontDescriptorCreateWithAttributes((CFDictionaryRef)@{(id)kCTFontTraitsAttribute:@{(id)kCTFontWidthTrait:@0}});
    CTFontRef resized=CTFontCreateWithGraphicsFont(bold,28,NULL,width);CHECK(resized&&CTFontGetSize(resized)==28&&(CTFontGetSymbolicTraits(resized)&kCTFontTraitBold));
    CFRelease(width);CFRelease(resized);CGFontRelease(bold);
    NSFont *source=[NSFont monospacedSystemFontOfSize:33 weight:NSFontWeightSemibold];
    CGFontRef cg=CTFontCopyGraphicsFont((CTFontRef)source,NULL);CHECK(cg);
    CTFontRef normal=CTFontCreateWithGraphicsFont(cg,0,NULL,NULL);
    CHECK(normal&&CTFontGetSize(normal)==12&&[(NSFont *)normal weight]==source.weight&&[(NSFont *)normal isFixedPitch]);
    CHECK(source.pointSize==33);CFRelease(normal);CGFontRelease(cg);
    CHECK(!CGFontCreateWithFontName(CFSTR("ScionMissingFace"))&&!CGFontCreateWithFontName(CFSTR("")));
    return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(sizeRules()||bridge())return 1;puts("CT CGFONT FACE BRIDGE OK");}
#else
    if(sizeRules())return 1;
    puts("CT CGFONT FACE BRIDGE HOST OK");
#endif
    return 0;
}
