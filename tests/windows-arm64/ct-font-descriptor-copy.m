/* Detached CoreText descriptor construction and actual normalized face
 * copies; no user fonts, external files, or actual application required. */
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static BOOL metadata(CTFontDescriptorRef d,NSString *name,NSString *family,NSString *face,
                     NSNumber *size,CTFontSymbolicTraits traits){
    if(!d)return NO;
    NSDictionary *attrs=[(NSDictionary *)CTFontDescriptorCopyAttributes(d) autorelease];
    id n=[attrs objectForKey:NSFontNameAttribute],f=[attrs objectForKey:NSFontFamilyAttribute];
    id st=[attrs objectForKey:NSFontFaceAttribute],pt=[attrs objectForKey:NSFontSizeAttribute];
    NSNumber *bits=[[attrs objectForKey:NSFontTraitsAttribute] objectForKey:NSFontSymbolicTrait];
    if(![n isEqual:name]||![f isEqual:family]||![st isEqual:face]||
       (size?![pt isEqual:size]:pt!=nil)||!bits||[bits unsignedIntValue]!=traits)return NO;
    CTFontRef font=CTFontCreateWithFontDescriptor(d,0,NULL);
    if(!font)return NO;
    CFStringRef actual=CTFontCopyPostScriptName(font);
    BOOL ok=[(NSString *)actual isEqual:name]&&(CTFontGetSymbolicTraits(font)==traits)&&
            (!size||CTFontGetSize(font)==[size doubleValue]);
    if(actual)CFRelease(actual);CFRelease(font);
    return ok;
}
int main(void){@autoreleasepool{
    CTFontSymbolicTraits B=kCTFontTraitBold,I=kCTFontTraitItalic,M=kCTFontTraitMonoSpace;
    CTFontDescriptorRef original=CTFontDescriptorCreateWithNameAndSize(CFSTR("Helvetica"),19);
    CHECK(original);
    CTFontDescriptorRef bold=CTFontDescriptorCreateCopyWithSymbolicTraits(original,B,B);
    CHECK(metadata(bold,@"Helvetica-Bold",@"Helvetica",@"Bold",@19,B));
    CTFontDescriptorRef cleared=CTFontDescriptorCreateCopyWithSymbolicTraits(bold,I,B);
    CHECK(metadata(cleared,@"Helvetica",@"Helvetica",@"Regular",@19,0));
    CTFontDescriptorRef unchanged=CTFontDescriptorCreateMatchingFontDescriptor(cleared,NULL);
    CHECK(unchanged&&[(id)unchanged isEqual:(id)cleared]);CFRelease(unchanged);
    CTFontDescriptorRef same=CTFontDescriptorCreateCopyWithSymbolicTraits(bold,I,0);
    CHECK(metadata(same,@"Helvetica-Bold",@"Helvetica",@"Bold",@19,B));
    CFRelease(same);CFRelease(cleared);
    CHECK(!CTFontDescriptorCreateCopyWithSymbolicTraits(original,I,I));
    CHECK(!CTFontDescriptorCreateCopyWithFamily(bold,CFSTR("Times"))); /* no advertised bold Times */
    CHECK(!CTFontDescriptorCreateCopyWithFamily(original,CFSTR("ScionMissingFamily")));
    CTFontDescriptorRef times=CTFontDescriptorCreateCopyWithFamily(original,CFSTR("Times"));
    CHECK(metadata(times,@"Times-Roman",@"Times",@"Roman",@19,0));CFRelease(times);
    NSString *originalName=[(NSString *)CTFontDescriptorCopyAttribute(original,kCTFontNameAttribute) autorelease];
    CHECK([originalName isEqual:@"Helvetica"]&&[(NSFontDescriptor *)original pointSize]==19);
    CFRelease(bold);CFRelease(original);

    /* A family/trait query is first resolved; clear bold without discarding
     * the actual selected face's monospaced trait or inventing a face. */
    CTFontDescriptorRef partial=CTFontDescriptorCreateWithAttributes((CFDictionaryRef)@{
        NSFontFamilyAttribute:@"Menlo",NSFontTraitsAttribute:@{NSFontSymbolicTrait:@(B)}});
    /* source descriptor is intentionally not normalized yet */
    CHECK(partial&&[(NSFontDescriptor *)partial postscriptName]==nil);
    CTFontDescriptorRef regular=CTFontDescriptorCreateCopyWithSymbolicTraits(partial,0,B);
    CHECK(metadata(regular,@"Menlo-Regular",@"Menlo",@"Regular",nil,M));
    CHECK(!CTFontDescriptorCreateCopyWithSymbolicTraits(regular,0,M));
    CTFontDescriptorRef courier=CTFontDescriptorCreateCopyWithFamily(regular,CFSTR("Courier"));
    CHECK(metadata(courier,@"Courier",@"Courier",@"Regular",nil,M));
    CHECK(!CTFontDescriptorCreateCopyWithFamily(regular,CFSTR("Helvetica")));
    CHECK([(NSFontDescriptor *)partial postscriptName]==nil);
    CFRelease(courier);CFRelease(regular);CFRelease(partial);

    original=CTFontDescriptorCreateWithNameAndSize(CFSTR("Helvetica"),0);
    bold=CTFontDescriptorCreateCopyWithSymbolicTraits(original,B,B);
    CHECK(metadata(bold,@"Helvetica-Bold",@"Helvetica",@"Bold",nil,B));
    CFRelease(bold);CFRelease(original);
    original=CTFontDescriptorCreateWithNameAndSize(CFSTR("ScionMissingFace"),15);
    CHECK(!CTFontDescriptorCreateCopyWithSymbolicTraits(original,B,B));
    CHECK(!CTFontDescriptorCreateCopyWithFamily(original,CFSTR("Helvetica")));
    CFRelease(original);
    CHECK(!CTFontDescriptorCreateCopyWithFamily(NULL,CFSTR("Helvetica")));
    puts("CT FONT DESCRIPTOR COPY OK");return 0;
}}
