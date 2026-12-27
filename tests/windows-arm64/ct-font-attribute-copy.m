#include <stdio.h>
#include "../../src/appkit/coretext_font_copy_model.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int sizesTraits(void){
    unsigned cases=0;
    for(int old=1;old<=40;old++)for(int requested=0;requested<=50;requested++){
        CHECK(mw_ct_font_copy_size(old,requested)==(requested?requested:old));cases++;
    }
    CHECK(mw_ct_font_copy_size(19,NAN)==19&&mw_ct_font_copy_size(19,-4)==19);
    CHECK(mw_ct_font_copy_size(19,INFINITY)==19);
    unsigned traits=0;const uint32_t style[]={1,2,32,64};
    for(unsigned k=0;k<4;k++)for(int old=0;old<2;old++)for(int want=0;want<2;want++){
        uint32_t preserved=(1u<<10)|(1u<<12);
        CHECK(mw_ct_font_copy_traits(preserved|(old?style[k]:0),want?style[k]:0)==(preserved|(want?style[k]:0)));traits++;
    }
    CHECK(mw_ct_font_copy_traits(2,1)==1);CHECK(mw_ct_font_copy_traits(1024,2)==1026);
    printf("PASS %u copy size and %u symbolic style truth-table cases plus 5 edges\n",cases,traits);return 0;
}
#ifdef __OBJC__
static BOOL matches(CTFontRef f,NSString *name,double size,CTFontSymbolicTraits traits){
    if(!f)return NO;
    CFStringRef n=CTFontCopyPostScriptName(f);
    BOOL ok=[(NSString *)n isEqual:name]&&CTFontGetSize(f)==size&&CTFontGetSymbolicTraits(f)==traits;
    if(n)CFRelease(n);return ok;
}
static CTFontRef copy(CTFontRef f,CGFloat size,NSDictionary *a){
    CTFontDescriptorRef d=a?CTFontDescriptorCreateWithAttributes((CFDictionaryRef)a):NULL;
    CTFontRef v=CTFontCreateCopyWithAttributes(f,size,NULL,d);if(d)CFRelease(d);return v;
}
static int fontCopies(void){
    const CTFontSymbolicTraits B=kCTFontTraitBold,M=kCTFontTraitMonoSpace,U=kCTFontTraitUIOptimized;
    CTFontRef src=CTFontCreateWithName(CFSTR("Helvetica"),17,NULL),v;
    v=copy(src,0,@{(id)kCTFontSizeAttribute:@41});CHECK(matches(v,@"Helvetica",17,0));CFRelease(v);
    v=copy(src,28,NULL);CHECK(matches(v,@"Helvetica",28,0));CFRelease(v);
    v=copy(src,20,@{(id)kCTFontNameAttribute:@"Menlo-Bold",(id)kCTFontSizeAttribute:@3});
    CHECK(matches(v,@"Menlo-Bold",20,B|M));CFRelease(v);
    v=copy(src,0,@{(id)kCTFontFamilyNameAttribute:@"Times"});CHECK(matches(v,@"Times-Roman",17,0));CFRelease(v);
    v=copy(src,19,@{(id)kCTFontTraitsAttribute:@{(id)kCTFontSymbolicTrait:@(B)}});
    CHECK(matches(v,@"Helvetica-Bold",19,B));
    CTFontRef unchangedWidth=copy(v,0,@{(id)kCTFontTraitsAttribute:@{(id)kCTFontWidthTrait:@0}});
    CHECK(matches(unchangedWidth,@"Helvetica-Bold",19,B));CFRelease(unchangedWidth);
    CTFontRef changedWeight=copy(v,24,@{(id)kCTFontTraitsAttribute:@{(id)kCTFontWidthTrait:@0,(id)kCTFontWeightTrait:@0}});
    CHECK(matches(changedWeight,@"Helvetica",24,0));CFRelease(changedWeight);
    CTFontRef normal=copy(v,0,@{(id)kCTFontTraitsAttribute:@{(id)kCTFontSymbolicTrait:@0}});
    CHECK(matches(normal,@"Helvetica",19,0));CFRelease(normal);CFRelease(v);
    v=copy(src,0,@{(id)kCTFontStyleNameAttribute:@"Bold"});CHECK(matches(v,@"Helvetica-Bold",17,B));CFRelease(v);
    v=copy(src,22,@{(id)kCTFontFamilyNameAttribute:@"ScionMissingFamily"});CHECK(matches(v,@"Helvetica",22,0));CFRelease(v);
    CHECK(matches(src,@"Helvetica",17,0));CFRelease(src);
    NSFont *weighted=[NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    v=copy((CTFontRef)weighted,21,NULL);
    CHECK(matches(v,weighted.fontName,21,U)&&[(NSFont *)v weight]==weighted.weight);
    CHECK(weighted.pointSize==13);CFRelease(v);
    NSFont *mono=[NSFont monospacedSystemFontOfSize:16 weight:NSFontWeightSemibold];
    v=copy((CTFontRef)mono,23,@{(id)kCTFontSizeAttribute:@5,
        (id)kCTFontTraitsAttribute:@{(id)kCTFontWidthTrait:@0}});
    CHECK(matches(v,mono.fontName,23,CTFontGetSymbolicTraits((CTFontRef)mono)));
    CHECK([(NSFont *)v weight]==mono.weight&&[(NSFont *)v isFixedPitch]&&mono.pointSize==16);CFRelease(v);
    return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(sizesTraits()||fontCopies())return 1;puts("CT FONT ATTRIBUTE COPY OK");}
#else
    if(sizesTraits())return 1;
    puts("CT FONT ATTRIBUTE COPY HOST OK");
#endif
    return 0;
}
