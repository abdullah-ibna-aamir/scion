/* Public CoreText font collection regression. Uses only the guest's existing
 * advertised-font inventory and Scion's licensed bundled fonts. No installed
 * user font inventory, files, applications, or screen capture. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

static NSArray *matches(NSArray *descriptors, NSDictionary *options) {
    CTFontCollectionRef collection = CTFontCollectionCreateWithFontDescriptors((CFArrayRef)descriptors, (CFDictionaryRef)options);
    if (!collection) return nil;
    CFArrayRef result = CTFontCollectionCreateMatchingFontDescriptors(collection);
    CFRelease(collection);
    return [(NSArray *)result autorelease];
}
static NSFontDescriptor *descriptor(NSDictionary *attrs) {
    return [(NSFontDescriptor *)CTFontDescriptorCreateWithAttributes((CFDictionaryRef)attrs) autorelease];
}
static NSString *value(NSFontDescriptor *d, CFStringRef key) {
    return [(NSString *)CTFontDescriptorCopyAttribute((CTFontDescriptorRef)d,key) autorelease];
}
static NSArray *names(NSArray *descriptors) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSFontDescriptor *d in descriptors) {
        NSString *n = value(d,kCTFontNameAttribute);
        if (!n.length) return nil;
        [out addObject:n];
    }
    return out;
}
static BOOL usable_font(CTFontRef font) {
    UniChar ch = 'A'; CGGlyph glyph = 0;
    if (!font || !CTFontGetGlyphsForCharacters(font,&ch,&glyph,1) || !glyph) return NO;
    CGSize size = {0}; CTFontGetAdvancesForGlyphs(font,kCTFontOrientationHorizontal,&glyph,&size,1);
    return size.width > 0;
}

int main(void) { @autoreleasepool {
    setenv("SCION_BUNDLED_FONTS","1",1);
    NSArray *available = [(NSArray *)CTFontManagerCopyAvailablePostScriptNames() autorelease];
    CHECK([available containsObject:@"Helvetica"] && [available containsObject:@"Helvetica-Bold"] && [available containsObject:@"Menlo-Regular"]);
    CTFontCollectionRef all = CTFontCollectionCreateFromAvailableFonts(NULL);
    NSArray *allDescriptors = [(NSArray *)CTFontCollectionCreateMatchingFontDescriptors(all) autorelease];
    CHECK(all && [names(allDescriptors) isEqual:available]);
    NSDictionary *unique = @{(id)kCTFontCollectionRemoveDuplicatesOption:@YES};

    /* Exact name and repeated descriptors, plus size independent of face identity. */
    NSFontDescriptor *regular = descriptor(@{(id)kCTFontNameAttribute:@"Helvetica",(id)kCTFontSizeAttribute:@24});
    NSArray *exact = matches(@[regular,regular],unique);
    CHECK([names(exact) isEqual:@[@"Helvetica"]]);
    NSFontDescriptor *lower = descriptor(@{(id)kCTFontNameAttribute:@"helvetica"});
    CHECK([names(matches(@[lower],unique)) isEqual:@[@"Helvetica"]]);

    /* Family matching must use only the existing inventory, not fabricated styles. */
    NSFontDescriptor *family = descriptor(@{(id)kCTFontFamilyNameAttribute:@"Helvetica"});
    NSArray *familyMatches = matches(@[family],unique);
    NSMutableArray *expectedFamily = [NSMutableArray array];
    for(NSString *name in available)
        if([[[name componentsSeparatedByString:@"-"] firstObject] isEqual:@"Helvetica"]) [expectedFamily addObject:name];
    CHECK([names(familyMatches) isEqual:expectedFamily] && expectedFamily.count >= 2);
    NSArray *oldFamily = [(NSArray *)CTFontCollectionCreateMatchingFontDescriptorsForFamily(all,CFSTR("Helvetica"),(CFDictionaryRef)unique) autorelease];
    CHECK([names(oldFamily) isEqual:expectedFamily]); CFRelease(all);

    /* Both matching routes establish the bold face, and the face is usable. */
    NSFontDescriptor *style = descriptor(@{(id)kCTFontFamilyNameAttribute:@"Helvetica",(id)kCTFontStyleNameAttribute:@"Bold"});
    NSFontDescriptor *bold = descriptor(@{(id)kCTFontFamilyNameAttribute:@"Helvetica",(id)kCTFontTraitsAttribute:@{(id)kCTFontSymbolicTrait:@(kCTFontTraitBold)}});
    NSArray *bolds = matches(@[style,bold],unique);
    CHECK([names(bolds) isEqual:@[@"Helvetica-Bold"]]);
    CTFontRef boldFont = CTFontCreateWithFontDescriptor((CTFontDescriptorRef)[bolds firstObject],24,NULL);
    CHECK(usable_font(boldFont) && (CTFontGetSymbolicTraits(boldFont)&kCTFontTraitBold) && CTFontGetSize(boldFont)==24);
    CFRelease(boldFont);

    /* Match the actual existing fixed-pitch bit, no arbitrary family fallback. */
    NSFontDescriptor *mono = descriptor(@{(id)kCTFontNameAttribute:@"Menlo-Regular",(id)kCTFontTraitsAttribute:@{(id)kCTFontSymbolicTrait:@(kCTFontTraitMonoSpace)}});
    NSArray *monos = matches(@[mono],unique); CHECK([names(monos) isEqual:@[@"Menlo-Regular"]]);
    CTFontRef monoFont = CTFontCreateWithFontDescriptor((CTFontDescriptorRef)[monos firstObject],24,NULL);
    CHECK(usable_font(monoFont) && (CTFontGetSymbolicTraits(monoFont)&kCTFontTraitMonoSpace));
    NSFontDescriptor *wrongMono = descriptor(@{(id)kCTFontNameAttribute:@"Helvetica",(id)kCTFontTraitsAttribute:@{(id)kCTFontSymbolicTrait:@(kCTFontTraitMonoSpace)}});
    CHECK(matches(@[wrongMono],unique).count==0);

    /* Missing faces and unsupported selectors do not become false positives. */
    NSFontDescriptor *missing = descriptor(@{(id)kCTFontNameAttribute:@"ScionFixtureFontThatDoesNotExist-BlackItalic"});
    CHECK(matches(@[missing],unique).count==0);
    NSFontDescriptor *wrongStyle = descriptor(@{(id)kCTFontFamilyNameAttribute:@"Helvetica",(id)kCTFontStyleNameAttribute:@"ScionFixtureUnknownStyle"});
    CHECK(matches(@[wrongStyle],unique).count==0);
    NSFontDescriptor *unknownWeight = descriptor(@{(id)kCTFontTraitsAttribute:@{(id)kCTFontWeightTrait:@0.91}});
    CHECK(matches(@[unknownWeight],unique).count==0);
    NSFontDescriptor *enabled = descriptor(@{(id)kCTFontNameAttribute:@"Helvetica",(id)kCTFontEnabledAttribute:@YES});
    NSFontDescriptor *disabled = descriptor(@{(id)kCTFontNameAttribute:@"Helvetica",(id)kCTFontEnabledAttribute:@NO});
    CHECK([names(matches(@[enabled],unique)) isEqual:@[@"Helvetica"]] && matches(@[disabled],unique).count==0);
    CHECK(matches(@[],unique).count==0 && matches(nil,unique).count==0);
    CHECK([names(matches(@[regular,mono,missing],unique)) isEqual:(@[@"Helvetica",@"Menlo-Regular"])]);
    CHECK([names(matches(@[regular,regular],@{@"NSCTFontCollectionRemoveDuplicatesOption":@YES})) isEqual:@[@"Helvetica"]]);

    /* The existing truthful guest UI fallback remains usable; it is not a
       claim about per-script fallback or extra host font families. */
    NSArray *cascade = [(NSArray *)CTFontCopyDefaultCascadeListForLanguages(monoFont,NULL) autorelease];
    CHECK(cascade.count==1);
    CTFontRef fallback = CTFontCreateWithFontDescriptor((CTFontDescriptorRef)[cascade firstObject],24,NULL);
    NSString *fallbackName = [(NSString *)CTFontCopyPostScriptName(fallback) autorelease];
    CHECK(usable_font(fallback) && [fallbackName isEqual:[NSFont systemFontOfSize:24].fontName] && CTFontGetSize(fallback)==24);
    NSArray *selfFallback = [(NSArray *)CTFontCopyDefaultCascadeListForLanguages(fallback,NULL) autorelease];
    CHECK(selfFallback.count==0);
    CFRelease(fallback); CFRelease(monoFont);
    puts("CORETEXT_COLLECTION_OK");
} return 0; }
