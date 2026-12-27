/* Ordinary in-memory mutableString getter and tracked editing. No platform
 * GUI, real files, or process/device functionality used. */
#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <string.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)

static NSString *const SyntheticStyleKey=@"SyntheticStyle";
static unsigned ownersDestroyed;
@interface TrackingAttributedString : NSMutableAttributedString { @public NSUInteger edits; }
@end
@implementation TrackingAttributedString
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    ++edits; [super replaceCharactersInRange:r withString:s];
}
- (void)dealloc { ++ownersDestroyed; [super dealloc]; }
@end
static int check(NSAttributedString *m, NSMutableString *view, NSString *text, const int *labels, NSUInteger n) {
    CHECK([[m string] isEqualToString:text] && [view isEqualToString:text]);
    CHECK([m length]==n && [view length]==n);
    for(NSUInteger i=0;i<n;i++) {
        NSNumber *v=[m attribute:SyntheticStyleKey atIndex:i effectiveRange:NULL];
        CHECK([v intValue]==labels[i] && (labels[i] || v==nil));
        CHECK([view characterAtIndex:i]==[text characterAtIndex:i]);
    }
    return 0;
}
static int editing(void) {
    TrackingAttributedString *m=[[[TrackingAttributedString alloc] initWithString:@"abcdef"] autorelease];
    [m addAttribute:SyntheticStyleKey value:@1 range:NSMakeRange(0,2)];
    [m addAttribute:SyntheticStyleKey value:@2 range:NSMakeRange(2,2)];
    [m addAttribute:SyntheticStyleKey value:@3 range:NSMakeRange(4,2)];
    NSMutableString *v=[m mutableString],*other=[m mutableString];
    CHECK(v && other && [v isKindOfClass:[NSMutableString class]]);
    NSString *copy=[v copy];
    NSMutableString *mutableCopy=[other mutableCopy];
    CHECK(v==other); /* stable owned view, also used by the CF Get API */
    CHECK(!check(m,v,@"abcdef",(int[]){1,1,2,2,3,3},6));

    [v replaceCharactersInRange:NSMakeRange(1,2) withString:@"XY"];
    CHECK(!check(m,other,@"aXYdef",(int[]){1,1,1,2,3,3},6));
    [other insertString:@"!" atIndex:3];
    CHECK(!check(m,v,@"aXY!def",(int[]){1,1,1,1,2,3,3},7));
    [v deleteCharactersInRange:NSMakeRange(3,2)];
    CHECK(!check(m,other,@"aXYef",(int[]){1,1,1,3,3},5));
    [v appendString:@"Z"];
    CHECK(!check(m,v,@"aXYefZ",(int[]){1,1,1,3,3,3},6));
    [other appendFormat:@"%@",@"?"];
    CHECK(!check(m,v,@"aXYefZ?",(int[]){1,1,1,3,3,3,3},7));
    CHECK(m->edits==5);

    [m replaceCharactersInRange:NSMakeRange(0,1) withString:@"Q"];
    CHECK(!check(m,other,@"QXYefZ?",(int[]){1,1,1,3,3,3,3},7));
    NSUInteger matches=[v replaceOccurrencesOfString:@"ef" withString:@"k" options:0 range:NSMakeRange(0,[v length])];
    CHECK(matches==1 && !check(m,other,@"QXYkZ?",(int[]){1,1,1,3,3,3},6));
    [m addAttribute:SyntheticStyleKey value:@4 range:NSMakeRange(3,1)];
    [other insertString:@"+" atIndex:4];
    CHECK(!check(m,v,@"QXYk+Z?",(int[]){1,1,1,4,4,3,3},7));
    [v setString:@"reset"];
    CHECK(!check(m,other,@"reset",(int[]){1,1,1,1,1},5));
    CHECK(m->edits==9);

    unichar units[5]; [v getCharacters:units range:NSMakeRange(0,5)];
    CHECK(units[0]=='r' && units[4]=='t');
    CHECK(!strcmp([v UTF8String],"reset") && [[v substringWithRange:NSMakeRange(1,3)] isEqualToString:@"ese"]);
    CHECK([copy isEqualToString:@"abcdef"] && [mutableCopy isEqualToString:@"abcdef"]);
    [mutableCopy appendString:@"-copy"];
    CHECK([[m string] isEqualToString:@"reset"] && [mutableCopy isEqualToString:@"abcdef-copy"]);
    [copy release]; [mutableCopy release];

    /* Owner replacing its attributed content must also update existing views. */
    NSAttributedString *next=[[[NSAttributedString alloc] initWithString:@"new" attributes:@{SyntheticStyleKey:@5}] autorelease];
    [m setAttributedString:next];
    CHECK(!check(m,v,@"new",(int[]){5,5,5},3));
    [v replaceCharactersInRange:NSMakeRange(1,1) withString:other];
    CHECK(!check(m,other,@"nneww",(int[]){5,5,5,5,5},5));
    puts("PASS mutable view primitive, inherited edits, owner updates, alias and independent copies");
    return 0;
}
static int unicode_and_borrowed(void) {
    NSMutableAttributedString *m=[[[NSMutableAttributedString alloc] initWithString:@"A😀B"] autorelease];
    [m addAttribute:SyntheticStyleKey value:@1 range:NSMakeRange(0,1)];
    [m addAttribute:SyntheticStyleKey value:@2 range:NSMakeRange(1,2)];
    [m addAttribute:SyntheticStyleKey value:@3 range:NSMakeRange(3,1)];
    CFMutableStringRef borrowed=NULL;
    @autoreleasepool {
        borrowed=CFAttributedStringGetMutableString((CFMutableAttributedStringRef)m);
        CHECK(borrowed && [(NSMutableString *)borrowed length]==4);
    }
    /* The owner is still alive; the Get Rule reference survives the inner pool. */
    CHECK([(NSMutableString *)borrowed length]==4);
    NSMutableString *view=(NSMutableString *)borrowed;
    [view replaceCharactersInRange:NSMakeRange(1,2) withString:@"Ω"];
    CHECK(!check(m,[m mutableString],@"AΩB",(int[]){1,2,3},3));
    [view appendString:@"😀"];
    CHECK(!check(m,[m mutableString],@"AΩB😀",(int[]){1,2,3,3,3},5));
    unsigned caught=0;
    @try { [view replaceCharactersInRange:NSMakeRange(6,0) withString:@"x"]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    @try { [view getCharacters:NULL range:NSMakeRange(1,(NSUInteger)-1)]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    CHECK(caught==2 && [[m string] isEqualToString:@"AΩB😀"]);
    puts("PASS Unicode UTF-16 edits, borrowed CF view across pool and invalid ranges");
    return 0;
}
static int ownership(void) {
    unsigned before=ownersDestroyed;
    NSMutableString *held=nil;
    @autoreleasepool {
        TrackingAttributedString *owner=[[TrackingAttributedString alloc] initWithString:@"abc"];
        held=[[owner mutableString] retain];
        [held appendString:@"d"];
        CHECK(owner->edits==1);
        [owner release];
        CHECK(ownersDestroyed==before+1);
    }
    // Retained getter result survives its model and can be edited detached.
    CHECK([held isEqualToString:@"abcd"]);
    [held deleteCharactersInRange:NSMakeRange(0,1)];
    [held appendString:@"!"];
    CHECK([held isEqualToString:@"bcd!"]);
    [held release];
    @autoreleasepool {
        TrackingAttributedString *owner=[[TrackingAttributedString alloc] initWithString:@"second"];
        CHECK([owner mutableString]);
        [owner release];
        CHECK(ownersDestroyed==before+2);
    }
    puts("PASS retained view detaches safely and neither ownership form creates a cycle");
    return 0;
}
int main(void) {
    @autoreleasepool {
        if(editing()||unicode_and_borrowed()||ownership())return 1;
        puts("PASS foundation-attributed-mutable-view");
    }
    return 0;
}
