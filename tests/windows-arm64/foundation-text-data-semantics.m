/* Ordinary synthetic in-memory string/character-set/data semantics.
 * No file paths, files, parsing, normalization, external content or user data. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"TEXT DATA SEMANTICS FAIL %d: %s\n",__LINE__,#__VA_ARGS__); return NO; } } while(0)
#define R(got,loc,len) CHECK(NSEqualRanges((got),NSMakeRange((loc),(len))))
static BOOL characterClasses(void) {
    NSCharacterSet *whitespace=[NSCharacterSet whitespaceCharacterSet], *newline=[NSCharacterSet newlineCharacterSet], *both=[NSCharacterSet whitespaceAndNewlineCharacterSet];
    const unichar spaces[]={0x20,0xa0,0x1680,0x2000,0x2001,0x2002,0x2003,0x2004,0x2005,0x2006,0x2007,0x2008,0x2009,0x200a,0x202f,0x205f,0x3000};
    const unichar lineBreaks[]={0xa,0xb,0xc,0xd,0x85,0x2028,0x2029};
    for (NSUInteger i=0;i<sizeof spaces/sizeof spaces[0];++i) {
        unichar c=spaces[i];
        CHECK([whitespace characterIsMember:c] && ![newline characterIsMember:c] && [both characterIsMember:c]);
    }
    for (NSUInteger i=0;i<sizeof lineBreaks/sizeof lineBreaks[0];++i) {
        unichar c=lineBreaks[i];
        CHECK(![whitespace characterIsMember:c] && [newline characterIsMember:c] && [both characterIsMember:c]);
    }
    CHECK([whitespace characterIsMember:0x9] && ![newline characterIsMember:0x9] && [both characterIsMember:0x9]);
    CHECK(![whitespace characterIsMember:'A'] && ![newline characterIsMember:'A'] && ![both characterIsMember:'A']);
    CHECK(![whitespace characterIsMember:0x200b] && ![newline characterIsMember:0x200b] && ![both characterIsMember:0x200b]);
    NSCharacterSet *inverse=[whitespace invertedSet];
    CHECK(![inverse characterIsMember:0x3000] && [inverse characterIsMember:'A']);
    unichar trimChars[]={0x3000,'A',0x2009,0x000b};
    NSString *trim=[NSString stringWithCharacters:trimChars length:4];
    CHECK([[trim stringByTrimmingCharactersInSet:both] isEqualToString:@"A"]);
    unichar splitChars[]={'A',0x000b,'B',0x000c,'C'};
    NSString *split=[NSString stringWithCharacters:splitChars length:5];
    CHECK([[split componentsSeparatedByCharactersInSet:newline] isEqual:(@[@"A",@"B",@"C"])]);
    puts("TEXT CHARACTER CLASSES OK: Unicode space separators, newline characters, inverse, trimming and split");
    return YES;
}
static BOOL stringSearch(void) {
    NSString *s=@"xAxxAyy"; NSCharacterSet *set=[NSCharacterSet characterSetWithCharactersInString:@"A"];
    NSRange whole=NSMakeRange(0,7), both=NSMakeRange(1,4), suffix=NSMakeRange(2,3), prefix=NSMakeRange(1,3);
    R([s rangeOfCharacterFromSet:set options:0 range:whole],1,1);
    R([s rangeOfCharacterFromSet:set options:NSBackwardsSearch range:whole],4,1);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch range:whole],NSNotFound,0);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch|NSBackwardsSearch range:whole],NSNotFound,0);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch range:both],1,1);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch|NSBackwardsSearch range:both],4,1);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch range:suffix],NSNotFound,0);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch|NSBackwardsSearch range:suffix],4,1);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch range:prefix],1,1);
    R([s rangeOfCharacterFromSet:set options:NSAnchoredSearch|NSBackwardsSearch range:prefix],NSNotFound,0);
    CHECK([s isEqualToString:@"xAxxAyy"]);
    puts("TEXT STRING SEARCH OK: absolute forward/backward and anchored subrange boundaries");
    return YES;
}
static BOOL dataSearch(void) {
    const char original[]="xab--abz";
    NSData *d=[NSData dataWithBytes:original length:8], *needle=[NSData dataWithBytes:"ab" length:2];
    NSRange whole=NSMakeRange(0,8), both=NSMakeRange(1,6), suffix=NSMakeRange(2,5), prefix=NSMakeRange(1,5);
    R([d rangeOfData:needle options:0 range:whole],1,2);
    R([d rangeOfData:needle options:NSDataSearchBackwards range:whole],5,2);
    R([d rangeOfData:needle options:NSDataSearchAnchored range:whole],NSNotFound,0);
    R([d rangeOfData:needle options:NSDataSearchAnchored|NSDataSearchBackwards range:whole],NSNotFound,0);
    R([d rangeOfData:needle options:NSDataSearchAnchored range:both],1,2);
    R([d rangeOfData:needle options:NSDataSearchAnchored|NSDataSearchBackwards range:both],5,2);
    R([d rangeOfData:needle options:NSDataSearchAnchored range:suffix],NSNotFound,0);
    R([d rangeOfData:needle options:NSDataSearchAnchored|NSDataSearchBackwards range:suffix],5,2);
    R([d rangeOfData:needle options:NSDataSearchAnchored range:prefix],1,2);
    R([d rangeOfData:needle options:NSDataSearchAnchored|NSDataSearchBackwards range:prefix],NSNotFound,0);
    NSData *empty=[NSData dataWithBytes:"" length:0], *missing=[NSData dataWithBytes:"zz" length:2];
    R([d rangeOfData:empty options:0 range:whole],NSNotFound,0);
    R([d rangeOfData:empty options:NSDataSearchAnchored|NSDataSearchBackwards range:both],NSNotFound,0);
    R([d rangeOfData:needle options:0 range:NSMakeRange(1,1)],NSNotFound,0);
    R([d rangeOfData:missing options:NSDataSearchBackwards range:whole],NSNotFound,0);
    CHECK(d.length==8 && !memcmp(d.bytes,original,8));
    puts("DATA BYTE SEARCH OK: first/last, anchoring, absolute subranges, empty/missing needle, unchanged data");
    return YES;
}
int main(void) { @autoreleasepool {
    if (!characterClasses() || !stringSearch() || !dataSearch()) return 1;
    puts("FOUNDATION_TEXT_DATA_SEMANTICS_OK");
} return 0; }
