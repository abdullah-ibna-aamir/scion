// Public formatter display/editing fallback and independent copy semantics.
// NSDateIntervalFormatter is now declared by the v30 public Foundation header.
// Retain the historical assertion messages and line numbers for identical fixture bytes.
#import <Foundation/Foundation.h>
#include <stdio.h>
// The historical local declaration occupied these eight lines.
// Public enum constants replace the formerly local date-style declaration.
#define CHECK_NAMED(v,msg) do { if(!(v)) { fprintf(stderr,"FORMATTER FAIL line %d: %s\n",__LINE__,msg); return 1; } } while(0)





static NSUInteger displayCalls;
@interface MWEditingFixtureFormatter : NSFormatter @end
@implementation MWEditingFixtureFormatter
- (NSString *)stringForObjectValue:(id)o {
    ++displayCalls;
    return [o isKindOfClass:[NSString class]] ? [@"edit:" stringByAppendingString:o] : nil;
}
@end
#define CHECK(...) do { if(!(__VA_ARGS__)) { fprintf(stderr,"FORMATTER FAIL line %d: %s\n",__LINE__,#__VA_ARGS__); return 1; } } while(0)
int main(void) { @autoreleasepool {
    MWEditingFixtureFormatter *editing = [[MWEditingFixtureFormatter new] autorelease];
    CHECK([editing respondsToSelector:@selector(editingStringForObjectValue:)]);
    CHECK([[editing editingStringForObjectValue:@"abc"] isEqualToString:@"edit:abc"] && displayCalls==1);
    CHECK([editing editingStringForObjectValue:@123] == nil && displayCalls==2);
    puts("FORMATTER EDITING FALLBACK OK");
    NSTimeZone *utc=[NSTimeZone timeZoneForSecondsFromGMT:0];
    NSDate *a=[NSDate dateWithTimeIntervalSince1970:1709212500.0], *b=[a dateByAddingTimeInterval:86400.0];
    NSISO8601DateFormatter *iso=[[NSISO8601DateFormatter new] autorelease]; iso.timeZone=utc; iso.formatOptions=NSISO8601DateFormatWithFullDate;
    CHECK([[iso stringFromDate:a] isEqualToString:@"2024-02-29"]);
    NSISO8601DateFormatter *isoCopy=[[iso copy] autorelease];
    CHECK(isoCopy != iso && isoCopy.formatOptions==iso.formatOptions && isoCopy.timeZone.secondsFromGMT==0);
    iso.formatOptions=NSISO8601DateFormatWithInternetDateTime;
    CHECK([[iso stringFromDate:a] isEqualToString:@"2024-02-29T13:15:00Z"]);
    CHECK([[isoCopy stringFromDate:a] isEqualToString:@"2024-02-29"]);
    iso.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:3600];
    CHECK(iso.timeZone.secondsFromGMT==3600 && isoCopy.timeZone.secondsFromGMT==0);
    CHECK([[isoCopy stringFromDate:a] isEqualToString:@"2024-02-29"]);
    puts("FORMATTER ISO COPY OK");
    NSDateIntervalFormatter *f=[[NSDateIntervalFormatter new] autorelease];
    NSCalendar *cal=[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian]; cal.timeZone=utc;
    f.calendar=cal; f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone=utc; f.dateStyle=NSDateIntervalFormatterShortStyle; f.timeStyle=NSDateIntervalFormatterNoStyle; f.dateTemplate=@"yMd";
    NSString *baseline=[f stringFromDate:a toDate:b]; CHECK(baseline.length>0);
    NSDateIntervalFormatter *c=[[f copy] autorelease];
    CHECK_NAMED((c!=f && c.dateStyle==NSDateIntervalFormatterShortStyle && c.timeStyle==NSDateIntervalFormatterNoStyle),"c!=f && c.dateStyle==NSDateFormatterShortStyle && c.timeStyle==NSDateFormatterNoStyle");
    CHECK([c.locale.localeIdentifier isEqualToString:@"en_US_POSIX"] && [c.calendar.calendarIdentifier isEqualToString:NSCalendarIdentifierGregorian]);
    CHECK(c.timeZone.secondsFromGMT==0 && [c.dateTemplate isEqualToString:@"yMd"]);
    CHECK([[c stringFromDate:a toDate:b] isEqualToString:baseline]);
    f.dateTemplate=@"yMMMMd"; f.dateStyle=NSDateIntervalFormatterFullStyle; f.timeStyle=NSDateIntervalFormatterShortStyle;
    CHECK_NAMED(([c.dateTemplate isEqualToString:@"yMd"] && c.dateStyle==NSDateIntervalFormatterShortStyle && c.timeStyle==NSDateIntervalFormatterNoStyle),"[c.dateTemplate isEqualToString:@\"yMd\"] && c.dateStyle==NSDateFormatterShortStyle && c.timeStyle==NSDateFormatterNoStyle");
    CHECK([[c stringFromDate:a toDate:b] isEqualToString:baseline]);
    CHECK(![[f stringFromDate:a toDate:b] isEqualToString:baseline]);
    f.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:3600];
    f.locale=[NSLocale localeWithLocaleIdentifier:@"en_GB"];
    f.calendar=[NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
    CHECK(c.timeZone.secondsFromGMT==0 && [c.locale.localeIdentifier isEqualToString:@"en_US_POSIX"]);
    CHECK([c.calendar.calendarIdentifier isEqualToString:NSCalendarIdentifierGregorian]);
    CHECK([[c stringFromDate:a toDate:b] isEqualToString:baseline]);
    puts("FORMATTER DATE INTERVAL COPY OK");
    puts("FORMATTER_EDITING_AND_COPY_OK");
} return 0; }
