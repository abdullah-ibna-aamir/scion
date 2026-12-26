/* Public NSDateFormatter symbol overrides. Fixed synthetic UTC dates only.
 * This fixture uses MRC, matching the ordinary cloud compiler invocation. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"DATE SYMBOLS FAIL line %d: %s\n",__LINE__,#__VA_ARGS__); return 1; } } while(0)
static BOOL roundtrip(NSDateFormatter *f, NSDate *d, NSString *expected) {
    NSString *out = [f stringFromDate:d];
    if (![out isEqualToString:expected]) { fprintf(stderr,"date output expected '%s', got '%s'\n",[expected UTF8String],out ? [out UTF8String] : "(nil)"); return NO; }
    NSDate *again = [f dateFromString:expected];
    return again && [again isEqualToDate:d];
}
static BOOL raisesInvalidArgument(void (^operation)(void)) {
    @try { operation(); return NO; } @catch (NSException *e) { return [e.name isEqualToString:NSInvalidArgumentException]; }
}
int main(void) { @autoreleasepool {
    NSLocale *locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    NSTimeZone *utc=[NSTimeZone timeZoneForSecondsFromGMT:0];
    NSCalendar *calendar=[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone=utc; calendar.locale=locale;
    NSDateFormatter *f=[[[NSDateFormatter alloc]init]autorelease];
    f.locale=locale; f.calendar=calendar; f.timeZone=utc;
    NSDate *date=[NSDate dateWithTimeIntervalSince1970:1709212500.0]; /* 2024-02-29 Thu 13:15Z */
    NSDate *morning=[date dateByAddingTimeInterval:-43200], *noon=[date dateByAddingTimeInterval:-3600], *midnight=[date dateByAddingTimeInterval:-46800];
    f.dateFormat=@"yyyy MMMM dd EEEE hh:mm a";
    CHECK(roundtrip(f,date,@"2024 February 29 Thursday 01:15 PM"));
    NSMutableArray *months=[[f.monthSymbols mutableCopy]autorelease];
    NSMutableString *feb=[NSMutableString stringWithString:@"Février spécial"];
    [months replaceObjectAtIndex:1 withObject:feb]; f.monthSymbols=months;
    [feb appendString:@" corrupted"]; [months replaceObjectAtIndex:1 withObject:@"corrupted"];
    CHECK([f.monthSymbols[1] isEqualToString:@"Février spécial"]);
    NSMutableArray *shortMonths=[[f.shortMonthSymbols mutableCopy]autorelease];
    [shortMonths replaceObjectAtIndex:0 withObject:@"Lé"]; [shortMonths replaceObjectAtIndex:1 withObject:@"Lé-long"];
    f.shortMonthSymbols=shortMonths;
    NSMutableArray *soloMonths=[[f.standaloneMonthSymbols mutableCopy]autorelease];
    [soloMonths replaceObjectAtIndex:1 withObject:@"Solo February"]; f.standaloneMonthSymbols=soloMonths;
    NSMutableArray *shortSoloMonths=[[f.shortStandaloneMonthSymbols mutableCopy]autorelease];
    [shortSoloMonths replaceObjectAtIndex:1 withObject:@"SoloF"]; f.shortStandaloneMonthSymbols=shortSoloMonths;
    NSMutableArray *week=[[f.weekdaySymbols mutableCopy]autorelease];
    [week replaceObjectAtIndex:4 withObject:@"Jeudi spécial"]; f.weekdaySymbols=week;
    NSMutableArray *shortWeek=[[f.shortWeekdaySymbols mutableCopy]autorelease];
    [shortWeek replaceObjectAtIndex:4 withObject:@"WThu"]; f.shortWeekdaySymbols=shortWeek;
    NSMutableArray *soloWeek=[[f.standaloneWeekdaySymbols mutableCopy]autorelease];
    [soloWeek replaceObjectAtIndex:4 withObject:@"Solo Thursday"]; f.standaloneWeekdaySymbols=soloWeek;
    NSMutableArray *shortSoloWeek=[[f.shortStandaloneWeekdaySymbols mutableCopy]autorelease];
    [shortSoloWeek replaceObjectAtIndex:4 withObject:@"SoloT"]; f.shortStandaloneWeekdaySymbols=shortSoloWeek;
    NSMutableString *pm=[NSMutableString stringWithString:@"après-midi"];
    f.AMSymbol=@"avant midi"; f.PMSymbol=pm; [pm appendString:@" corrupted"];
    CHECK([f.PMSymbol isEqualToString:@"après-midi"]);
    // Bad shape or value must not replace a previously valid supported table.
    CHECK(raisesInvalidArgument(^{ f.monthSymbols = @[@"one"]; }));
    CHECK(raisesInvalidArgument(^{ NSMutableArray *bad = [[f.monthSymbols mutableCopy] autorelease]; [bad replaceObjectAtIndex:0 withObject:[NSNull null]]; f.monthSymbols=bad; }));
    CHECK(raisesInvalidArgument(^{ f.PMSymbol = @""; }));
    CHECK([f.monthSymbols[1] isEqualToString:@"Février spécial"] && [f.PMSymbol isEqualToString:@"après-midi"]);
    CHECK(roundtrip(f,date,@"2024 Février spécial 29 Jeudi spécial 01:15 après-midi"));
    CHECK(roundtrip(f,morning,@"2024 Février spécial 29 Jeudi spécial 01:15 avant midi"));
    CHECK(roundtrip(f,noon,@"2024 Février spécial 29 Jeudi spécial 12:15 après-midi"));
    CHECK(roundtrip(f,midnight,@"2024 Février spécial 29 Jeudi spécial 12:15 avant midi"));
    CHECK([f dateFromString:@"2024 Unknown 29 Jeudi spécial 01:15 après-midi"]==nil);
    CHECK([f dateFromString:@"2024 Février spécial 29 Unknown 01:15 après-midi"]==nil);
    CHECK([f dateFromString:@"2024 Février spécial 29 Jeudi spécial 01:15 XX"]==nil);
    f.dateFormat=@"yyyy MMM dd EEE hh:mm a";
    CHECK(roundtrip(f,date,@"2024 Lé-long 29 WThu 01:15 après-midi"));
    f.dateFormat=@"yyyy LLLL dd cccc hh:mm a";
    CHECK(roundtrip(f,date,@"2024 Solo February 29 Solo Thursday 01:15 après-midi"));
    f.dateFormat=@"yyyy LLL dd ccc hh:mm a";
    CHECK(roundtrip(f,date,@"2024 SoloF 29 SoloT 01:15 après-midi"));
    NSDateFormatter *copy=[[f copy]autorelease];
    CHECK(roundtrip(copy,date,@"2024 SoloF 29 SoloT 01:15 après-midi"));
    f.PMSymbol=@"changed"; f.shortStandaloneMonthSymbols=nil;
    CHECK(roundtrip(copy,date,@"2024 SoloF 29 SoloT 01:15 après-midi"));
    CHECK([copy.calendar.calendarIdentifier isEqualToString:NSCalendarIdentifierGregorian]);
    f.monthSymbols=nil; f.shortMonthSymbols=nil; f.standaloneMonthSymbols=nil; f.shortStandaloneMonthSymbols=nil;
    f.weekdaySymbols=nil; f.shortWeekdaySymbols=nil; f.standaloneWeekdaySymbols=nil; f.shortStandaloneWeekdaySymbols=nil; f.AMSymbol=nil; f.PMSymbol=nil;
    CHECK([f.monthSymbols isEqual:calendar.monthSymbols]);
    CHECK([f.shortMonthSymbols isEqual:calendar.shortMonthSymbols]);
    CHECK([f.standaloneMonthSymbols isEqual:calendar.standaloneMonthSymbols]);
    CHECK([f.shortStandaloneMonthSymbols isEqual:calendar.shortStandaloneMonthSymbols]);
    CHECK([f.weekdaySymbols isEqual:calendar.weekdaySymbols]);
    CHECK([f.shortWeekdaySymbols isEqual:calendar.shortWeekdaySymbols]);
    CHECK([f.standaloneWeekdaySymbols isEqual:calendar.standaloneWeekdaySymbols]);
    CHECK([f.shortStandaloneWeekdaySymbols isEqual:calendar.shortStandaloneWeekdaySymbols]);
    CHECK([f.AMSymbol isEqual:@"AM"]&&[f.PMSymbol isEqual:@"PM"]);
    f.dateFormat=@"yyyy MMMM dd EEEE hh:mm a";
    CHECK(roundtrip(f,date,@"2024 February 29 Thursday 01:15 PM"));
    CHECK([f dateFromString:@"2024 February 29 Thursday 01:15 XX"]==nil);
    NSISO8601DateFormatter *iso=[[[NSISO8601DateFormatter alloc]init]autorelease]; iso.timeZone=utc;
    CHECK([[iso stringFromDate:date] isEqualToString:@"2024-02-29T13:15:00Z"]);
    CHECK([[iso dateFromString:@"2024-02-29T13:15:00Z"] isEqualToDate:date]);
    puts("DATE_FORMATTER_SYMBOL_OVERRIDES_OK");
} return 0; }
