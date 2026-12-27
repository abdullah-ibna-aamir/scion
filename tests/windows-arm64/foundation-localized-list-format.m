/* Ordinary localized conjunction lists, formatter copies and item fallback. */
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#define CHECK(...) do { if(!(__VA_ARGS__)) { fprintf(stderr,"FAIL localized list line %d\n",__LINE__);return 1; } } while(0)
#ifdef __OBJC__
#import <Foundation/Foundation.h>
@interface LocaleItem : NSObject
@end
@implementation LocaleItem
- (NSString *)descriptionWithLocale:(NSLocale *)locale {return [locale.localeIdentifier isEqual:@"fr_FR"]?@"Nord":@"North";}
- (NSString *)description {return @"not localized";}
@end
@interface LocalizedItem : NSObject
@end
@implementation LocalizedItem
- (NSString *)localizedDescription {return @"South";}
- (NSString *)description {return @"not localized";}
@end
@interface EmptyItem : NSObject
@end
@implementation EmptyItem
- (NSString *)description {return nil;}
@end
int main(void){@autoreleasepool{
    NSListFormatter *f=[[[NSListFormatter alloc]init]autorelease];
    CHECK([f isKindOfClass:[NSFormatter class]]);
    f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US"];
    CHECK([[f stringFromItems:@[]]isEqual:@""]);
    CHECK([[f stringFromItems:@[@"One"]]isEqual:@"One"]);
    CHECK([[f stringFromItems:@[@"One",@"Two"]]isEqual:@"One and Two"]);
    CHECK([[f stringForObjectValue:@[@"One",@"Two",@"Three",@"Four"]]isEqual:@"One, Two, Three, and Four"]);
    f.locale=[NSLocale localeWithLocaleIdentifier:@"en_AU"];
    CHECK([[f stringFromItems:@[@"One",@"Two",@"Three"]]isEqual:@"One, Two and Three"]);
    f.locale=[NSLocale localeWithLocaleIdentifier:@"fr_FR"];
    CHECK([[f stringFromItems:@[@"un",@"deux",@"trois"]]isEqual:@"un, deux et trois"]);
    LocaleItem *loc=[[[LocaleItem alloc]init]autorelease];
    LocalizedItem *localized=[[[LocalizedItem alloc]init]autorelease];
    CHECK([[f stringFromItems:@[loc,localized]]isEqual:@"Nord et South"]);
    NSNumberFormatter *nf=[[[NSNumberFormatter alloc]init]autorelease];
    nf.locale=[NSLocale localeWithLocaleIdentifier:@"en_US"];
    nf.numberStyle=NSNumberFormatterDecimalStyle; nf.usesGroupingSeparator=NO; nf.minimumIntegerDigits=3;
    f.itemFormatter=nf;
    nf.minimumIntegerDigits=1; // itemFormatter is copied, not shared.
    CHECK([[f stringFromItems:@[@7,@8,@"x"]]isEqual:@"007, 008 et x"]);
    NSListFormatter *copy=[[f copy]autorelease];
    CHECK(copy!=f&&copy.itemFormatter!=f.itemFormatter);
    ((NSNumberFormatter *)f.itemFormatter).minimumIntegerDigits=1;
    f.locale=[NSLocale localeWithLocaleIdentifier:@"ja_JP"];
    CHECK([[f stringFromItems:@[@"A",@"B",@"C"]]isEqual:@"A、B、C"]);
    CHECK([[copy stringFromItems:@[@7,@8,@"x"]]isEqual:@"007, 008 et x"]);
    f.itemFormatter=nil;
    f.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    CHECK([[f stringFromItems:@[@"甲",@"乙",@"丙"]]isEqual:@"甲、乙和丙"]);
    f.locale=[NSLocale localeWithLocaleIdentifier:@"de_DE"];
    CHECK([[f stringFromItems:@[@"A",@"B"]]isEqual:@"A und B"]);
    CHECK([f stringForObjectValue:@"invalid"]==nil&&[f stringForObjectValue:nil]==nil);
    EmptyItem *noDescription=[[[EmptyItem alloc]init]autorelease];
    CHECK([f stringFromItems:@[noDescription,@"B"]]==nil);
    f.locale=nil;CHECK([f.locale.localeIdentifier isEqual:[NSLocale autoupdatingCurrentLocale].localeIdentifier]);
    CHECK([[NSListFormatter localizedStringByJoiningStrings:@[@"a",@"b"]]isEqual:[f stringFromItems:@[@"a",@"b"]]]);
    puts("PASS foundation-localized-list-format");return 0;
}}
#else
#include "../../src/foundation/listformat.h"
/* Host-only public ICU 76 C API declarations: no ICU dependency in product
 * code or guest fixture. Link to the installed versioned libraries exactly. */
typedef uint16_t UChar;
typedef int32_t UErrorCode;
typedef struct UListFormatter UListFormatter;
extern UListFormatter *ulistfmt_open_76(const char*,UErrorCode*);
extern void ulistfmt_close_76(UListFormatter*);
extern int32_t ulistfmt_format_76(const UListFormatter*,const UChar *const*,const int32_t*,int32_t,UChar*,int32_t,UErrorCode*);
extern UChar *u_strFromUTF8_76(UChar*,int32_t,int32_t*,const char*,int32_t,UErrorCode*);
extern char *u_strToUTF8_76(char*,int32_t,int32_t*,const UChar*,int32_t,UErrorCode*);
extern void u_getVersion_76(uint8_t*);
extern void ulocdata_getCLDRVersion_76(uint8_t*,UErrorCode*);
int main(void) {
    const char *locales[]={"en","en_US","en_AU","en_GB","en_CA","fr_FR","de_DE","it_IT","pt_BR","nl_NL","ru_RU","ko_KR","ja_JP","zh_CN","zh_TW"};
    const char *words[]={"","One","a, b","日本","café","𐐷"};
    UChar utf16[6][32];int32_t lengths[6];UErrorCode status=0;
    for(unsigned w=0;w<6;++w) {
       u_strFromUTF8_76(utf16[w],32,&lengths[w],words[w],-1,&status);CHECK(status<=0);
    }
    uint8_t version[4]={0},cldr[4]={0};u_getVersion_76(version);
    ulocdata_getCLDRVersion_76(cldr,&status);
    CHECK(status<=0&&version[0]==76&&cldr[0]==46);
    unsigned long count=0;
    for(size_t i=0;i<sizeof locales/sizeof locales[0];++i) {
       status=0;UListFormatter *icu=ulistfmt_open_76(locales[i],&status);
       CHECK(icu&&status<=0);
       MWListPattern pattern=mw_list_pattern(locales[i]);
       for(size_t n=0,power=1;n<=5;++n,power*=6)for(size_t c=0;c<power;++c) {
          char result[256]="";size_t q=c;const UChar *items[5]={0};int32_t lens[5]={0};
          for(size_t k=0;k<n;++k) {
            size_t w=q%6;q/=6;
            strcat(result,mw_list_separator(pattern,n,k));strcat(result,words[w]);items[k]=utf16[w];lens[k]=lengths[w];
          }
          UChar apple[256];char expected[256];status=0;
          int32_t len=ulistfmt_format_76(icu,items,lens,(int32_t)n,apple,256,&status);
          CHECK(status<=0&&len>=0&&len<256);u_strToUTF8_76(expected,256,NULL,apple,len,&status);
          CHECK(status<=0&&!strcmp(expected,result));++count;
       }
       ulistfmt_close_76(icu);
    }
    CHECK(!strcmp(mw_list_pattern("en-au").end," and "));
    CHECK(!strcmp(mw_list_pattern("EN_GB@calendar=gregorian").end," and "));
    CHECK(!strcmp(mw_list_pattern("zz_ZZ").end,", and "));
    printf("PASS foundation-localized-list-format host: %lu ICU %u.%u / CLDR %u.%u conjunction-list comparisons\n",count,version[0],version[1],cldr[0],cldr[1]);
    return 0;
}
#endif
