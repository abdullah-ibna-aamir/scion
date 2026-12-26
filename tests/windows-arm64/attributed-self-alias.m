/* Standalone ordinary Foundation attributed replacement/enumeration fixture.
 * Only synthetic in-memory strings and attributes; no app, files or network. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"FAIL attributed lines %d: %s\n",__LINE__,#__VA_ARGS__); return 1; } } while(0)
static NSMutableAttributedString *sample(void) {
    NSMutableAttributedString *s=[[[NSMutableAttributedString alloc] initWithString:@"abCD" attributes:@{@"tag":@"A"}] autorelease];
    [s addAttribute:@"tag" value:@"B" range:NSMakeRange(2,2)]; return s;
}
static BOOL runIs(NSAttributedString *s, NSUInteger i, NSString *value, NSRange expect) {
    NSRange r=NSMakeRange(0,0); id v=[s attribute:@"tag" atIndex:i longestEffectiveRange:&r inRange:NSMakeRange(0,s.length)]; return [v isEqual:value] && NSEqualRanges(r,expect);
}
int main(void) { @autoreleasepool {
    NSMutableAttributedString *s=sample(); NSAttributedString *original=[[s copy] autorelease];
    [s setAttributedString:s]; CHECK([s isEqualToAttributedString:original]); CHECK(runIs(s,0,@"A",NSMakeRange(0,2)) && runIs(s,3,@"B",NSMakeRange(2,2)));
    [s replaceCharactersInRange:NSMakeRange(1,2) withAttributedString:s]; CHECK([s.string isEqualToString:@"aabCDD"]); CHECK(runIs(s,2,@"A",NSMakeRange(0,3)) && runIs(s,3,@"B",NSMakeRange(3,3))); CHECK([original.string isEqualToString:@"abCD"] && runIs(original,3,@"B",NSMakeRange(2,2)));
    s=sample(); [s appendAttributedString:s]; CHECK([s.string isEqualToString:@"abCDabCD"]); CHECK(runIs(s,0,@"A",NSMakeRange(0,2)) && runIs(s,2,@"B",NSMakeRange(2,2)) && runIs(s,4,@"A",NSMakeRange(4,2)) && runIs(s,7,@"B",NSMakeRange(6,2)));
    // Normal separate-source replacement and empty attributed replacement
    // must preserve the runs before and after the replaced range too.
    s=sample(); NSAttributedString *replacement=[[[NSAttributedString alloc] initWithString:@"xy" attributes:@{@"tag":@"C"}] autorelease];
    [s replaceCharactersInRange:NSMakeRange(1,2) withAttributedString:replacement]; CHECK([s.string isEqualToString:@"axyD"]); CHECK(runIs(s,0,@"A",NSMakeRange(0,1)) && runIs(s,1,@"C",NSMakeRange(1,2)) && runIs(s,3,@"B",NSMakeRange(3,1)));
    NSAttributedString *empty=[[[NSAttributedString alloc] initWithString:@""] autorelease]; [s replaceCharactersInRange:NSMakeRange(1,2) withAttributedString:empty]; CHECK([s.string isEqualToString:@"aD"] && runIs(s,0,@"A",NSMakeRange(0,1)) && runIs(s,1,@"B",NSMakeRange(1,1)));
    BOOL rejected=NO; @try { [s replaceCharactersInRange:NSMakeRange(1,NSUIntegerMax) withAttributedString:replacement]; } @catch (NSException *e) { rejected=[e.name isEqual:NSRangeException]; } CHECK(rejected && [s.string isEqualToString:@"aD"] && runIs(s,1,@"B",NSMakeRange(1,1)));
    s=[[[NSMutableAttributedString alloc] initWithString:@"nmx"] autorelease]; [s addAttribute:@"custom" value:[NSNull null] range:NSMakeRange(0,1)]; [s addAttribute:@"custom" value:@"value" range:NSMakeRange(2,1)]; __block NSUInteger count=0; __block BOOL ok=YES;
    [s enumerateAttribute:@"custom" inRange:NSMakeRange(0,3) options:0 usingBlock:^(id v,NSRange q,BOOL *stop){ if(q.location!=count || q.length!=1 || (count==0 ? v!=[NSNull null] : count==1 ? v!=nil : ![v isEqual:@"value"])) ok=NO; count++; }]; CHECK(ok && count==3);
    s=[[[NSMutableAttributedString alloc] initWithString:@"abc" attributes:@{@"tag":@"same"}] autorelease]; [s addAttribute:@"other" value:@1 range:NSMakeRange(1,1)]; count=0; ok=YES;
    [s enumerateAttribute:@"tag" inRange:NSMakeRange(0,3) options:0 usingBlock:^(id v,NSRange q,BOOL *stop){ if(![v isEqual:@"same"] || !NSEqualRanges(q,NSMakeRange(0,3))) ok=NO; count++; }]; CHECK(ok && count==1);
    count=0; ok=YES; [s enumerateAttribute:@"tag" inRange:NSMakeRange(0,3) options:NSAttributedStringEnumerationReverse|NSAttributedStringEnumerationLongestEffectiveRangeNotRequired usingBlock:^(id v,NSRange q,BOOL *stop){ if(count>=3 || ![v isEqual:@"same"] || q.location!=2-count || q.length!=1) ok=NO; count++; }]; CHECK(ok && count==3);
    count=0; ok=YES; [s enumerateAttributesInRange:NSMakeRange(0,3) options:NSAttributedStringEnumerationReverse usingBlock:^(NSDictionary *a,NSRange q,BOOL *stop){ if(count>=3 || q.location!=2-count || q.length!=1 || ![a[@"tag"] isEqual:@"same"]) ok=NO; count++; }]; CHECK(ok && count==3);
    rejected=NO; @try { [s enumerateAttribute:@"tag" inRange:NSMakeRange(1,NSUIntegerMax) options:0 usingBlock:^(id v,NSRange q,BOOL *stop){ }]; } @catch(NSException *e) { rejected=[e.name isEqual:NSRangeException]; } CHECK(rejected);
    puts("PASS attributed-self-alias: self assignment/replacement/append, NSNull vs absence, named enumeration options"); return 37;
} }
