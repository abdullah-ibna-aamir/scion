/* Calendar/timezone labels for detached appointment and history UIs. */
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(v) do{if(!(v)){fprintf(stderr,"foundation-date-interval-display:%d %s\n",__LINE__,#v);return 1;}}while(0)
#define EQ(a,b) CHECK([(a) isEqual:(b)])
int main(void){@autoreleasepool{
    NSDateIntervalFormatter *f=[[[NSDateIntervalFormatter alloc]init]autorelease];
    f.locale=[[[NSLocale alloc]initWithLocaleIdentifier:@"en_US"]autorelease];
    NSCalendar *cal=[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    NSTimeZone *utc=[NSTimeZone timeZoneForSecondsFromGMT:0],*plus2=[NSTimeZone timeZoneForSecondsFromGMT:7200];
    cal.timeZone=utc;f.calendar=cal;f.timeZone=utc;
    NSDate *a=[NSDate dateWithTimeIntervalSince1970:1704153480.0],*b=[a dateByAddingTimeInterval:180],*ten=[a dateByAddingTimeInterval:10];
    CHECK(f.dateStyle==NSDateIntervalFormatterNoStyle&&f.timeStyle==NSDateIntervalFormatterNoStyle);
    f.dateStyle=NSDateIntervalFormatterShortStyle;f.timeStyle=NSDateIntervalFormatterShortStyle;
    EQ([f stringFromDate:a toDate:b],@"1/1/24, 11:58 PM – 1/2/24, 12:01 AM");
    EQ([f stringFromDate:a toDate:ten],@"1/1/24, 11:58 PM");
    f.timeZone=plus2;
    EQ([f stringFromDate:a toDate:b],@"1/2/24, 1:58 AM – 2:01 AM");
    EQ(cal.timeZone,utc); // no mutation of the caller calendar
    NSDateInterval *interval=[[[NSDateInterval alloc]initWithStartDate:a endDate:b]autorelease];
    EQ([f stringFromDateInterval:interval],[f stringFromDate:a toDate:b]);
    EQ([f stringForObjectValue:interval],[f stringFromDate:a toDate:b]);CHECK([f stringForObjectValue:@"bad"]==nil);
    NSDateIntervalFormatter *copy=[f copy];f.timeZone=utc;f.timeStyle=NSDateIntervalFormatterNoStyle;
    EQ([f stringFromDate:a toDate:b],@"1/1/24 – 1/2/24");
    EQ([copy stringFromDate:a toDate:b],@"1/2/24, 1:58 AM – 2:01 AM");
    f.timeZone=plus2;EQ([f stringFromDate:a toDate:b],@"1/2/24");
    f.dateStyle=NSDateIntervalFormatterNoStyle;f.timeStyle=NSDateIntervalFormatterShortStyle;f.timeZone=utc;
    EQ([f stringFromDate:a toDate:b],@"1/1/24, 11:58 PM – 1/2/24, 12:01 AM");
    NSDate *tomorrow=[a dateByAddingTimeInterval:86400];
    EQ([f stringFromDate:a toDate:tomorrow],@"1/1/24, 11:58 PM – 1/2/24, 11:58 PM");
    CHECK(f.dateTemplate.length>0);f.dateTemplate=@"HHmm";
    EQ([f stringFromDate:a toDate:b],@"1/1/24, 23:58 – 1/2/24, 00:01");
    f.timeZone=plus2;EQ([f stringFromDate:a toDate:b],@"01:58 – 02:01");
    f.dateTemplate=@"yMMM";EQ([f stringFromDate:a toDate:b],@"Jan, 2024");
    f.dateTemplate=nil;EQ([f stringFromDate:a toDate:b],@"1:58 AM – 2:01 AM");
    EQ([copy stringForObjectValue:interval],@"1/2/24, 1:58 AM – 2:01 AM");[copy release];
    puts("PASS foundation-date-interval-display: date/time resolution, explicit zone, calendar ownership, templates, values and copy");return 0;
}}
#else
#define _POSIX_C_SOURCE 200809L
#include "../../src/foundation/dateintervaldisplay.h"
#include <stdio.h>
#include <time.h>
#include <string.h>
#include <stdint.h>
static int64_t floordiv(int64_t x,int64_t d){int64_t q=x/d;return x%d<0?q-1:q;}
int main(void){
    const int64_t starts[]={-86401,-1,0,951782390,1704153480,1735689580,1735689600};
    const int delta[]={0,1,29,59,60,61,179,3599,3600,86399,86400,172801,2678400};
    const int offset[]={-43200,-18000,-30,0,1800,19800,43200,50400};
    size_t checks=0;
    // Independent civil reference label keys use libc gmtime/strftime, not the display planner.
    for(size_t x=0;x<sizeof starts/sizeof *starts;x++)for(size_t y=0;y<sizeof delta/sizeof *delta;y++)
    for(size_t z=0;z<sizeof offset/sizeof *offset;z++)for(int minute=0;minute<60;minute+=3)
    for(int dr=0;dr<4;dr++)for(int tr=0;tr<3;tr++)for(int custom=0;custom<2;custom++){
        if(!custom&&dr>1)continue;
        int64_t aa=starts[x]+offset[z]+60*minute,bb=aa+delta[y];time_t ta=(time_t)aa,tb=(time_t)bb;
        struct tm a,b;if(!gmtime_r(&ta,&a)||!gmtime_r(&tb,&b))return 1;
        bool same=floordiv(aa,86400)==floordiv(bb,86400);
        bool refSame=a.tm_year==b.tm_year&&a.tm_yday==b.tm_yday;
        if(same!=refSame)return 2;
        const char *dFmt[]={"", "%Y-%m-%d", "%Y-%m", "%Y"};
        const char *tFmt[]={"", "%H:%M", "%H:%M:%S"};
        char af[80],bf[80],fmt[40];
        snprintf(fmt,sizeof fmt,"%s|%s",dFmt[dr],tFmt[tr]);
        if(!strftime(af,sizeof af,fmt,&a)||!strftime(bf,sizeof bf,fmt,&b))return 3;
        bool equal=(dr==0||(a.tm_year==b.tm_year&&(dr==3||(a.tm_mon==b.tm_mon&&(dr==2||a.tm_mday==b.tm_mday)))))&&
            (tr==0||(a.tm_hour==b.tm_hour&&a.tm_min==b.tm_min&&(tr==1||a.tm_sec==b.tm_sec)));
        if(equal!=(strcmp(af,bf)==0))return 4;
        MWIntervalDisplayPlan ref=MWIntervalTwoEndpoints;
        if(refSame||!tr||dr){
            if(strcmp(af,bf)==0)ref=MWIntervalSingle;
            else if(!custom&&refSame&&dr&&tr)ref=MWIntervalTimeSuffix;
        }else ref=MWIntervalAddDates;
        if(mw_interval_display_plan(dr!=0,tr!=0,custom!=0,same,equal)!=ref)return 5;
        checks++;
    }
    printf("PASS foundation-date-interval-display host: %zu civil date/timezone/resolution comparisons\n",checks);return 0;
}
#endif
