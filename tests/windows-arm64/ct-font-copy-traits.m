/* Host tests production trait mask helper; guest exercises real logical font
 * face selection, canonical family metadata and no false successful copies. */
#include <stdio.h>
#include "../../src/appkit/coretext_font_query.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int masks(void) {
    unsigned cases=0;
    const uint32_t flags[]={1,2,1u<<5,1u<<6,1u<<10,1u<<12,1u<<31};
    for(unsigned f=0;f<sizeof flags/sizeof flags[0];f++)
    for(int old=0;old<=1;old++)for(int wanted=0;wanted<=1;wanted++)for(int apply=0;apply<=1;apply++){
        uint32_t bit=flags[f],other=0xa5a5a5a5u&~bit;
        uint32_t actual=mw_ct_font_requested_traits(other|(old?bit:0),wanted?bit:0,apply?bit:0);
        CHECK(actual==(other|((apply?wanted:old)?bit:0)));cases++;
    }
    CHECK(mw_ct_font_requested_traits(0xaabbccdd,0,0)==0xaabbccdd);
    CHECK(mw_ct_font_requested_traits(0x0f0f0f0f,0xf0f0f0f0,UINT32_MAX)==0xf0f0f0f0);
    CHECK(mw_ct_font_requested_traits(0x0f0f0f0f,0xf0f0f0f0,0xff00ff00)==0xf00ff00f);
    printf("PASS %u trait-mask truth-table cases and 3 whole-mask cases\n",cases);
    return 0;
}
#ifdef __OBJC__
static BOOL matches(CTFontRef f,NSString *name,NSString *family,CGFloat size,CTFontSymbolicTraits t) {
    if(!f)return NO;
    CFStringRef n=CTFontCopyPostScriptName(f),fam=CTFontCopyFamilyName(f),key=CTFontCopyName(f,kCTFontFamilyNameKey);
    CFTypeRef attr=CTFontCopyAttribute(f,kCTFontFamilyNameAttribute);
    BOOL ok=[(NSString *)n isEqual:name]&&[(NSString *)fam isEqual:family]&&[(NSString *)key isEqual:family]&&
      [(NSString *)attr isEqual:family]&&[[(NSFont *)f familyName] isEqual:family]&&
      CTFontGetSize(f)==size&&CTFontGetSymbolicTraits(f)==t;
    if(n)CFRelease(n);if(fam)CFRelease(fam);if(key)CFRelease(key);if(attr)CFRelease(attr);
    return ok;
}
static int copies(void) {
    const CTFontSymbolicTraits B=kCTFontTraitBold,I=kCTFontTraitItalic,M=kCTFontTraitMonoSpace,U=kCTFontTraitUIOptimized;
    CTFontRef plain=CTFontCreateWithName(CFSTR("Helvetica"),17,NULL);
    CHECK(matches(plain,@"Helvetica",@"Helvetica",17,0));
    CTFontRef bold=CTFontCreateCopyWithSymbolicTraits(plain,0,NULL,B,B);
    CHECK(matches(bold,@"Helvetica-Bold",@"Helvetica",17,B));
    CTFontRef cleared=CTFontCreateCopyWithSymbolicTraits(bold,25,NULL,I,B); /* I outside mask */
    CHECK(matches(cleared,@"Helvetica",@"Helvetica",25,0));
    CTFontRef same=CTFontCreateCopyWithSymbolicTraits(bold,0,NULL,I,0);
    CHECK(matches(same,@"Helvetica-Bold",@"Helvetica",17,B));
    CFRelease(same);CFRelease(cleared);
    CHECK(!CTFontCreateCopyWithSymbolicTraits(plain,0,NULL,I,I)); /* no advertised italic Helvetica */
    CHECK(!CTFontCreateCopyWithSymbolicTraits(plain,0,NULL,M,M)); /* other family would be wrong */
    CHECK(matches(plain,@"Helvetica",@"Helvetica",17,0)); /* source immutable */
    CTFontRef times=CTFontCreateCopyWithFamily(plain,0,NULL,CFSTR("Times"));
    CHECK(matches(times,@"Times-Roman",@"Times",17,0));CFRelease(times);
    CHECK(!CTFontCreateCopyWithFamily(bold,0,NULL,CFSTR("Times"))); /* no advertised bold */
    CHECK(!CTFontCreateCopyWithFamily(plain,0,NULL,CFSTR("ScionMissingFontFamily")));
    CTFontRef sameFamily=CTFontCreateCopyWithFamily(bold,20,NULL,CFSTR("helvetica"));
    CHECK(matches(sameFamily,@"Helvetica-Bold",@"Helvetica",20,B));CFRelease(sameFamily);
    CFRelease(bold);CFRelease(plain);
    CTFontRef mono=CTFontCreateWithName(CFSTR("Menlo-Regular"),16,NULL);
    CHECK(matches(mono,@"Menlo-Regular",@"Menlo",16,M));
    bold=CTFontCreateCopyWithSymbolicTraits(mono,0,NULL,B,B);
    CHECK(matches(bold,@"Menlo-Bold",@"Menlo",16,M|B));
    CHECK(!CTFontCreateCopyWithSymbolicTraits(mono,0,NULL,0,M)); /* same family cannot lose fixed pitch */
    CHECK(!CTFontCreateCopyWithFamily(bold,0,NULL,CFSTR("Helvetica"))); /* exact traits unavailable */
    CTFontRef courier=CTFontCreateCopyWithFamily(mono,18,NULL,CFSTR("Courier"));
    CHECK(matches(courier,@"Courier",@"Courier",18,M));CFRelease(courier);
    CFRelease(bold);CFRelease(mono);
    CTFontRef ui=CTFontCreateUIFontForLanguage(kCTFontUIFontSystem,13,NULL);
    CHECK(matches(ui, @".AppleSystemUIFont", @".AppleSystemUIFont",13,U));
    bold=CTFontCreateCopyWithSymbolicTraits(ui,0,NULL,B,B);
    CHECK(matches(bold,@".AppleSystemUIFontBold",@".AppleSystemUIFont",13,U|B));
    CTFontRef uiMono=CTFontCreateCopyWithSymbolicTraits(bold,14,NULL,M,M);
    CHECK(matches(uiMono,@".AppleSystemUIFontMonospaced",@".AppleSystemUIFont",14,U|M|B));
    CFRelease(uiMono);CFRelease(bold);CFRelease(ui);
    return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool { if(masks()||copies())return 1;puts("CT FONT COPY TRAITS OK"); }
#else
    if(masks())return 1;
    puts("CT FONT COPY TRAITS HOST OK");
#endif
    return 0;
}
