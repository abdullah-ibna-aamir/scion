/* Ordinary text search/highlighting: case and diacritic range, not layout. */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL localized search line %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
#import <Foundation/Foundation.h>
int main(void){@autoreleasepool{
    NSString *s=@"😀 Café, café and Ångström.";
    CHECK(NSEqualRanges([s localizedStandardRangeOfString:@"CAFE"],NSMakeRange(3,4)));
    CHECK([s localizedStandardContainsString:@"angstrom"]);
    s=@"x café y";
    CHECK(NSEqualRanges([s localizedStandardRangeOfString:@"CAFÉ"],NSMakeRange(2,5)));
    CHECK([s localizedStandardContainsString:@"cafe"]);
    CHECK(![s localizedStandardContainsString:@"cafex"]);
    CHECK(NSEqualRanges([@"Straße" localizedStandardRangeOfString:@"STRASSE"],NSMakeRange(0,6)));
    CHECK(NSEqualRanges([@"x Straße" localizedStandardRangeOfString:@"ss"],NSMakeRange(6,1)));
    CHECK(NSEqualRanges([@"Αθήνα" localizedStandardRangeOfString:@"αθηνα"],NSMakeRange(0,5)));
    CHECK(NSEqualRanges([@"ЖЁЛТЫЙ" localizedStandardRangeOfString:@"желтый"],NSMakeRange(0,6)));
    CHECK(NSEqualRanges([@"x😀Y" localizedStandardRangeOfString:@"😀y"],NSMakeRange(1,3)));
    CHECK(![@"a" localizedStandardContainsString:@""]);
    CHECK([@"x" localizedStandardRangeOfString:@"missing"].location==NSNotFound);
    // The ordinary literal search remains literal and separate.
    CHECK([@"Café" rangeOfString:@"cafe"].location==NSNotFound);
    BOOL rejected=NO;
    @try{NSString *nilString=nil;[s localizedStandardRangeOfString:nilString];}
    @catch(NSException *e){rejected=[e.name isEqual:NSInvalidArgumentException];}
    CHECK(rejected);
    puts("PASS foundation-localized-search-range");return 0;
}}
#else
#include "../../src/foundation/localizedsearch16.h"
typedef uint16_t UChar;typedef int32_t UErrorCode;
typedef struct UCollator UCollator;typedef struct UStringSearch UStringSearch;
extern UCollator *ucol_open_76(const char *,UErrorCode *);
extern void ucol_close_76(UCollator *);
extern void ucol_setStrength_76(UCollator *,int);
extern UStringSearch *usearch_openFromCollator_76(const UChar*,int32_t,const UChar*,int32_t,const UCollator*,void*,UErrorCode*);
extern int32_t usearch_first_76(UStringSearch*,UErrorCode*);
extern int32_t usearch_getMatchedLength_76(const UStringSearch*);
extern void usearch_close_76(UStringSearch*);
extern UChar *u_strFromUTF8_76(UChar*,int32_t,int32_t*,const char*,int32_t,UErrorCode*);
extern void u_getUnicodeVersion_76(uint8_t*);
static uint16_t unit(const void *p,size_t i){return ((const uint16_t*)p)[i];}
static bool compare(UCollator *collator,const char *source,const char *query){
    UChar hay[256],needle[128];int32_t n,m;UErrorCode err=0;
    u_strFromUTF8_76(hay,256,&n,source,-1,&err);if(err>0)return false;
    u_strFromUTF8_76(needle,128,&m,query,-1,&err);if(err>0)return false;
    MWSearchAtom h[768],q[384];size_t failure[384];
    size_t hn=mw_search_atoms(hay,unit,(size_t)n,h),qn=mw_search_atoms(needle,unit,(size_t)m,q);
    MWGSpan found=mw_search_first(h,hn,q,qn,failure);
    UStringSearch *search=usearch_openFromCollator_76(needle,m,hay,n,collator,NULL,&err);
    if(!search||err>0)return false;
    int32_t first=usearch_first_76(search,&err),length=usearch_getMatchedLength_76(search);
    usearch_close_76(search);
    bool ok=err<=0&&(first<0?found.location==SIZE_MAX:found.location==(size_t)first&&found.length==(size_t)length);
    if(!ok)fprintf(stderr,"oracle mismatch source=%s query=%s model=(%zu,%zu) ICU=(%d,%d)\n",source,query,found.location,found.length,first,length);
    return ok;
}
int main(void){
    UErrorCode err=0;UCollator *collator=ucol_open_76("en_US",&err);CHECK(collator&&err<=0);
    ucol_setStrength_76(collator,0); // ICU primary strength reference
    uint8_t ver[4]={0};u_getUnicodeVersion_76(ver);CHECK(ver[0]==16&&ver[1]==0);
    const char *labels[]={"Café","Café","Ångström","résumé","ČESKÝ","naïve","Straße","Αθήνα","ЖЁЛТЫЙ","ÖL","MÜNCHEN"};
    const char *queries[]={"cafe","CAFÉ","angstrom","RESUME","cesky","NAIVE","STRASSE","αθηνα","желтый","ol","munchen"};
    const char *prefix[]={"","x ","😀 ","é ","Ω ","张 ","abc ","— "};
    unsigned long count=0;
    for(size_t i=0;i<sizeof labels/sizeof labels[0];++i)
      for(size_t p=0;p<sizeof prefix/sizeof prefix[0];++p)
        for(size_t j=0;j<sizeof queries/sizeof queries[0];++j){
          char text[256];snprintf(text,sizeof text,"%s%s ! %s",prefix[p],labels[i],labels[i]);
          CHECK(compare(collator,text,queries[j]));++count;
        }
    CHECK(compare(collator,"x Straße","ss"));++count;
    CHECK(compare(collator,"a 😀Y","😀y"));++count;
    ucol_close_76(collator);
    printf("PASS foundation-localized-search-range host: %lu ICU primary search range comparisons (Unicode %u.%u)\n",count,ver[0],ver[1]);return 0;
}
#endif
