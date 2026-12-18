/* Scion bridges CoreText descriptors and fonts to its AppKit objects. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

/* Additional guest APIs missing from the minimal SDK declarations. */
extern CFTypeRef CTFontDescriptorCopyLocalizedAttribute(CTFontDescriptorRef, CFStringRef, CFStringRef *);
extern CFStringRef CTFontCopyLocalizedName(CTFontRef, CFStringRef, CFStringRef *);
extern bool CTFontDescriptorIsSystemUIFont(CTFontDescriptorRef);
extern CFTypeID CTFontDescriptorGetTypeID(void);
extern CTFontRef CTFontCreateForStringWithLanguage(CTFontRef, CFStringRef, CFRange, CFStringRef);
extern CFArrayRef CTFontCollectionCreateMatchingFontDescriptorsForFamily(CTFontCollectionRef, CFStringRef, CFDictionaryRef);
extern const CFStringRef kCTFontCollectionRemoveDuplicatesOption, kCTFontVariationAxesAttribute,
    kCTFontVariationAttribute, kCTFontCascadeListAttribute, kCTFontFormatAttribute;
extern CFArrayRef CTFontCopyDefaultCascadeListForLanguages(CTFontRef, CFArrayRef);
extern CFDictionaryRef CTFontCopyVariation(CTFontRef);
extern CFArrayRef CTFontCopyVariationAxes(CTFontRef);
extern CFArrayRef CTFontCopyVariationAxesInternal(CTFontRef);
extern CFDataRef CTFontCopyTable(CTFontRef, uint32_t, uint32_t);
extern CFArrayRef CTFontCopyAvailableTables(CTFontRef, uint32_t);
extern CTFontDescriptorRef CTFontManagerCreateFontDescriptorFromData(CFDataRef);
extern void *CTFontCopyGraphicsFont(CTFontRef, CTFontDescriptorRef *);
extern void CGFontRelease(void *);
extern CGGlyph CGFontGetGlyphWithGlyphName(void *, CFStringRef);
extern CFDataRef CGFontCopyTableForTag(void *, uint32_t);
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        CTFontDescriptorRef d = CTFontDescriptorCreateWithNameAndSize(CFSTR("Menlo-Bold"), 13);
        CHECK(d && CFGetTypeID(d) == CTFontDescriptorGetTypeID());
        CFStringRef language = CFSTR("unchanged");
        NSString *family = (__bridge_transfer NSString *)CTFontDescriptorCopyLocalizedAttribute(d, kCTFontFamilyNameAttribute, &language);
        CHECK(!language && [family isEqualToString:@"Menlo"]);
        NSString *style = (__bridge_transfer NSString *)CTFontDescriptorCopyLocalizedAttribute(d, kCTFontStyleNameAttribute, NULL);
        CHECK([style isEqualToString:@"Bold"]);
        CHECK(!CTFontDescriptorCopyLocalizedAttribute(d, CFSTR("unknown"), NULL));
        CHECK(!CTFontDescriptorIsSystemUIFont(d));
        CTFontRef f = CTFontCreateWithFontDescriptor(d, 0, NULL);
        CHECK(CTFontGetSize(f) == 13);
        family = (__bridge_transfer NSString *)CTFontCopyLocalizedName(f, kCTFontFamilyNameKey, NULL);
        style = (__bridge_transfer NSString *)CTFontCopyLocalizedName(f, kCTFontStyleNameKey, NULL);
        CHECK([family isEqualToString:@"Menlo"] && [style isEqualToString:@"Bold"]);
        CTFontRef sub = CTFontCreateForStringWithLanguage(f, CFSTR("abc"), CFRangeMake(1,2), CFSTR("en"));
        CHECK(sub && CTFontGetSize(sub) == 13);
        CFRelease(sub);
        CHECK(!CTFontCreateForStringWithLanguage(f, CFSTR("abc"), CFRangeMake(1,3), NULL));

        CTFontCollectionRef all = CTFontCollectionCreateFromAvailableFonts(NULL);
        NSDictionary *opts = @{(__bridge NSString *)kCTFontCollectionRemoveDuplicatesOption: @1};
        NSArray *menlo = (__bridge_transfer NSArray *)CTFontCollectionCreateMatchingFontDescriptorsForFamily(
            all, CFSTR("menlo"), (__bridge CFDictionaryRef)opts);
        CFRelease(all);
        CHECK(menlo.count == 2);
        for (NSFontDescriptor *desc in menlo) CHECK([desc.postscriptName hasPrefix:@"Menlo-"]);
        NSArray *fallback = (__bridge_transfer NSArray *)CTFontCopyDefaultCascadeListForLanguages(f, NULL);
        CHECK(fallback.count && CTFontDescriptorIsSystemUIFont((__bridge CTFontDescriptorRef)fallback.firstObject));
        CHECK(!CTFontCopyVariation(f) && !CTFontCopyVariationAxes(f) && !CTFontCopyVariationAxesInternal(f));
        CHECK(kCTFontVariationAxesAttribute && kCTFontVariationAttribute && kCTFontCascadeListAttribute && kCTFontFormatAttribute);
        CHECK(!CTFontCopyTable(f, 'name', 0) && !CTFontCopyAvailableTables(f, 0));
        CHECK(!CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)[NSData data]));
        CTFontDescriptorRef attributes = NULL;
        void *cg = CTFontCopyGraphicsFont(f, &attributes);
        CFRelease(f);
        CFRelease(d);
        CHECK(cg && attributes && CGFontGetGlyphWithGlyphName(cg, CFSTR("space")) == ' ');
        CHECK(!CGFontCopyTableForTag(cg, 'name'));
        CFRelease(attributes);
        CGFontRelease(cg);
        puts("CORETEXT BRIDGE OK");
    }
    return 0;
}
