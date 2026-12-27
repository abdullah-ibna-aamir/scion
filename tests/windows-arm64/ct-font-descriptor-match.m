/* Host tests exact production trait predicate; guest exercises the already
 * advertised logical font inventory and both public descriptor interfaces. */
#include <stdio.h>
#include "../../src/appkit/coretext_font_query.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int traits(void) {
    unsigned cases=0;
    const uint32_t flags[]={1,2,1u<<5,1u<<10,1u<<12,1u<<31};
    for(unsigned aa=0;aa<64;aa++)for(unsigned ww=0;ww<64;ww++)for(int exact=0;exact<=1;exact++){
        uint32_t a=0,w=0;
        int expected=1;
        for(unsigned i=0;i<6;i++){
            bool has=(aa>>i)&1,need=(ww>>i)&1;
            if(has)a|=flags[i];
            if(need)w|=flags[i];
            if((need&&!has)||(exact&&has!=need))expected=0;
        }
        CHECK(mw_ct_font_symbolic_match(a,w,exact)==expected);cases++;
    }
    printf("PASS %u symbolic trait match cases\n",cases);return 0;
}
#ifdef __OBJC__
static NSFontDescriptor *query(NSDictionary *a){return [(NSFontDescriptor *)CTFontDescriptorCreateWithAttributes((CFDictionaryRef)a) autorelease];}
static NSArray *all(NSFontDescriptor *d,NSSet *keys){return [(NSArray *)CTFontDescriptorCreateMatchingFontDescriptors((CTFontDescriptorRef)d,(CFSetRef)keys) autorelease];}
static NSFontDescriptor *preferred(NSFontDescriptor *d,NSSet *keys){return [(NSFontDescriptor *)CTFontDescriptorCreateMatchingFontDescriptor((CTFontDescriptorRef)d,(CFSetRef)keys) autorelease];}
static NSArray *names(NSArray *descriptors){
    NSMutableArray *r=[NSMutableArray array];
    for(NSFontDescriptor *d in descriptors){if(!d.postscriptName)return nil;[r addObject:d.postscriptName];}return r;
}
static int catalog(void) {
    NSArray *available=[(NSArray *)CTFontManagerCopyAvailablePostScriptNames() autorelease];
    CHECK([available containsObject:@"Helvetica"]&&[available containsObject:@"Helvetica-Bold"]&&[available containsObject:@"Menlo-Regular"]);
    NSMutableArray *expected=[NSMutableArray array];
    for(NSString *name in available)
        if([[[name componentsSeparatedByString:@"-"] firstObject] isEqual:@"Helvetica"]) [expected addObject:name];
    NSFontDescriptor *family=query(@{NSFontFamilyAttribute:@"Helvetica",NSFontSizeAttribute:@19});
    NSSet *familyKey=[NSSet setWithObject:NSFontFamilyAttribute];
    NSArray *matches=all(family,familyKey);
    CHECK(matches.count>=2 && [names(matches) isEqual:expected]);
    CHECK([names([family matchingFontDescriptorsWithMandatoryKeys:familyKey]) isEqual:expected]);
    CHECK([preferred(family,familyKey).postscriptName isEqual:[expected firstObject]]);
    CHECK([[family matchingFontDescriptorWithMandatoryKeys:familyKey].postscriptName isEqual:[expected firstObject]]);
    for(NSFontDescriptor *d in matches) {
        CHECK([[d objectForKey:NSFontFamilyAttribute] isEqual:@"Helvetica"]);
        CHECK([[d objectForKey:NSFontFaceAttribute] isKindOfClass:[NSString class]] && d.pointSize==19);
        CTFontRef f=CTFontCreateWithFontDescriptor((CTFontDescriptorRef)d,0,NULL);
        CHECK(f && CTFontGetSize(f)==19);
        CFStringRef n=CTFontCopyPostScriptName(f);
        CHECK([(NSString *)n isEqual:d.postscriptName]);CFRelease(n);CFRelease(f);
        NSArray *again=all(d,nil);
        CHECK(again.count==1 && [again.firstObject isEqual:d]);
    }
    NSFontDescriptor *style=query(@{NSFontFamilyAttribute:@"Helvetica",NSFontFaceAttribute:@"Bold"});
    CHECK([names(all(style,nil)) isEqual:@[@"Helvetica-Bold"]]);
    NSFontDescriptor *lower=query(@{NSFontNameAttribute:@"helvetica"});
    CHECK([preferred(lower,nil).postscriptName isEqual:@"Helvetica"]);
    NSSet *nameKey=[NSSet setWithObject:NSFontNameAttribute];
    CHECK(!all(lower,nameKey)&&!preferred(lower,nameKey));
    CHECK([lower matchingFontDescriptorsWithMandatoryKeys:nameKey].count==0);
    CHECK([lower matchingFontDescriptorWithMandatoryKeys:nameKey]==nil);
    CHECK(!all(family,nameKey)); /* mandatory key absent from input */
    NSFontDescriptor *bold=query(@{NSFontFamilyAttribute:@"Helvetica",NSFontTraitsAttribute:@{NSFontSymbolicTrait:@(kCTFontTraitBold)}});
    CHECK([names(all(bold,nil)) isEqual:@[@"Helvetica-Bold"]]);
    CHECK([names(all(bold,[NSSet setWithObject:NSFontTraitsAttribute])) isEqual:@[@"Helvetica-Bold"]]);
    NSFontDescriptor *monoBold=query(@{NSFontFamilyAttribute:@"Menlo",NSFontTraitsAttribute:@{NSFontSymbolicTrait:@(kCTFontTraitBold)}});
    CHECK([names(all(monoBold,nil)) isEqual:@[@"Menlo-Bold"]]);
    CHECK(!all(monoBold,[NSSet setWithObject:NSFontTraitsAttribute])); /* additional actual monospace trait */
    NSFontDescriptor *missing=query(@{NSFontNameAttribute:@"ScionFixtureMissingFace"});
    CHECK(!all(missing,nil)&&!preferred(missing,nil));
    NSFontDescriptor *unknown=query(@{NSFontNameAttribute:@"Helvetica",@"ScionFixtureUnsupportedSelector":@1});
    CHECK(!all(unknown,nil));
    CTFontDescriptorRef zero=CTFontDescriptorCreateWithNameAndSize(CFSTR("Helvetica"),0);
    CHECK(zero && CTFontDescriptorCopyAttribute(zero,kCTFontSizeAttribute)==NULL);
    CFRelease(zero);
    NSFontDescriptor *system=[NSFont systemFontOfSize:15].fontDescriptor;
    NSFontDescriptor *systemMatch=preferred(system,nameKey);
    CHECK(systemMatch && [systemMatch.postscriptName isEqual:system.postscriptName] && systemMatch.pointSize==15);
    return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool { if(traits()||catalog())return 1;puts("CT FONT DESCRIPTOR MATCH OK"); }
#else
    if(traits())return 1;
    puts("CT FONT DESCRIPTOR MATCH HOST OK");
#endif
    return 0;
}
