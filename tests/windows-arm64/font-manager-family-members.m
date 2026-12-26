/* Standalone public AppKit font-manager membership and glyph usability fixture.
 * Uses the existing Scion guest advertised aliases and licensed bundled fonts.
 * No user font inventory, font registration, application, or display required. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"FONT MEMBERS FAIL line %d: %s\n",__LINE__,#__VA_ARGS__); return 1; } } while(0)
static NSArray *member_names(NSArray *members) {
    NSMutableArray *names = [NSMutableArray array];
    for (NSArray *r in members) {
        if (![r isKindOfClass:[NSArray class]] || r.count != 4 || ![r[0] isKindOfClass:[NSString class]] || ![r[0] length] || ![r[1] isKindOfClass:[NSString class]] || ![r[1] length] || ![r[2] isKindOfClass:[NSNumber class]] || ![r[3] isKindOfClass:[NSNumber class]] || [names containsObject:r[0]]) return nil;
        [names addObject:r[0]];
    }
    return names;
}
static BOOL usable_record(NSArray *r) {
    CTFontRef font = CTFontCreateWithName((CFStringRef)r[0], 24, NULL);
    if (!font) return NO;
    CFStringRef n = CTFontCopyPostScriptName(font), face = CTFontCopyName(font, kCTFontStyleNameKey);
    UniChar ch = 'A'; CGGlyph glyph = 0; CGSize advance = {0,0};
    BOOL ok = n && face && [(NSString *)n isEqual:r[0]] && [(NSString *)face isEqual:r[1]] && CTFontGetGlyphsForCharacters(font,&ch,&glyph,1) && glyph;
    if (ok) { CTFontGetAdvancesForGlyphs(font,kCTFontOrientationHorizontal,&glyph,&advance,1); ok = advance.width > 0; }
    if (n) CFRelease(n); if (face) CFRelease(face); CFRelease(font);
    return ok;
}
int main(void) { @autoreleasepool {
    setenv("SCION_BUNDLED_FONTS","1",1);
    NSFontManager *manager = [NSFontManager sharedFontManager];
    NSArray *beforeFonts = [manager availableFonts], *beforeFamilies = [manager availableFontFamilies];
    CHECK([beforeFamilies containsObject:@"Helvetica"] && [beforeFonts containsObject:@"Helvetica-Bold"]);
    CHECK(![[manager availableMembersOfFontFamily:@"ScionFixtureUnavailableFaceNoSuchFamily"] count]);
    CHECK(![[manager availableMembersOfFontFamily:@""] count]);
    /* Defensive guest behavior for an absent family; not a macOS nil-input contract. */
    NSString *absentFamily = nil;
    CHECK(![[manager availableMembersOfFontFamily:absentFamily] count]);
    NSArray *sans = [manager availableMembersOfFontFamily:@"Helvetica"];
    CHECK([member_names(sans) isEqual:(@[@"Helvetica", @"Helvetica-Bold"])]);
    CHECK([sans isEqual:[manager availableMembersOfFontFamily:@"hELvETiCa"]]);
    NSArray *regular = sans[0], *bold = sans[1];
    CHECK([regular[1] isEqual:@"Regular"] && [regular[2] integerValue] == 5);
    CHECK(!([regular[3] unsignedIntegerValue] & (NSBoldFontMask|NSItalicFontMask|NSFixedPitchFontMask)));
    CHECK([bold[1] isEqual:@"Bold"] && [bold[2] integerValue] >= 9);
    CHECK(([bold[3] unsignedIntegerValue] & NSBoldFontMask) && !([bold[3] unsignedIntegerValue] & NSItalicFontMask));
    CHECK(usable_record(regular) && usable_record(bold));
    NSArray *mono = [manager availableMembersOfFontFamily:@"Menlo"];
    CHECK([member_names(mono) isEqual:(@[@"Menlo-Regular", @"Menlo-Bold"])]);
    CHECK([mono[0][3] unsignedIntegerValue] & NSFixedPitchFontMask);
    CHECK([mono[1][3] unsignedIntegerValue] & NSFixedPitchFontMask);
    CHECK([mono[0][2] integerValue] == 5 && [mono[1][2] integerValue] >= 9);
    CHECK(usable_record(mono[0]) && usable_record(mono[1]));
    /* Menlo-Bold is an existing logical alias, not proof of distinct physical bold bundled monospace. */
    NSArray *courier = [manager availableMembersOfFontFamily:@"Courier"];
    CHECK([member_names(courier) isEqual:(@[@"Courier"])]);
    CHECK([courier[0][3] unsignedIntegerValue] & NSFixedPitchFontMask);
    NSArray *times = [manager availableMembersOfFontFamily:@"Times"];
    CHECK([member_names(times) isEqual:(@[@"Times-Roman"])]);
    CHECK(usable_record(times[0]));
    for (NSArray *members in @[sans,mono,courier,times]) for (NSArray *r in members) CHECK([beforeFonts containsObject:r[0]]);
    CHECK([beforeFonts isEqual:[manager availableFonts]]);
    CHECK([beforeFamilies isEqual:[manager availableFontFamilies]]);
    CTFontCollectionRef c = CTFontCollectionCreateFromAvailableFonts(NULL); CHECK(c);
    CFArrayRef available = CTFontCollectionCreateMatchingFontDescriptorsForFamily(c, (CFStringRef)@"Helvetica", NULL);
    CHECK(available && [(NSArray *)available count] == 2);
    CFRelease(available); CFRelease(c);
    puts("FONT_MANAGER_FAMILY_MEMBERS_OK");
} return 0; }
