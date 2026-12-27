#include "../../src/appkit/date_picker_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;}}while(0)
static int host(void){
    unsigned count=0,flags=0;
    for(int hasMin=0;hasMin<2;hasMin++)for(int hasMax=0;hasMax<2;hasMax++)
    for(int min=-5;min<=5;min++)for(int max=min;max<=10;max++)for(int start=-10;start<=15;start++)for(int extent=-2;extent<=15;extent++){
        double expected=start;
        if(hasMin&&expected<min)expected=min;
        if(hasMax&&expected>max)expected=max;
        double range=extent<0?0:extent;
        if(hasMax&&expected+range>max)range=max-expected;
        MWDatePickerRange got=mw_date_picker_bound(start,extent,hasMin,min,hasMax,max);
        CHECK(got.start==expected&&got.extent==range);count++;
    }
    MWDatePickerRange r=mw_date_picker_bound(DBL_MAX/2,DBL_MAX,0,0,0,0);
    CHECK(isfinite(r.start+r.extent)&&r.extent==DBL_MAX/2);
    for(unsigned d=0;d<3;d++)for(unsigned t=0;t<3;t++)for(unsigned e=0;e<2;e++)for(unsigned z=0;z<2;z++){
        unsigned date=d==2?0xe0:d==1?0xc0:0,time=t==2?0xe:t==1?0xc:0;
        MWDatePickerElements got=mw_date_picker_elements(date|time|(e?0x100:0)|(z?0x10:0));
        CHECK((unsigned)got.date==d&&(unsigned)got.time==t&&got.era==(int)e);flags++;
    }
    printf("PASS %u date/range bound combinations, %u display element combinations, finite endpoint\n",count,flags);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdlib.h>
enum {W=180,H=24};
static unsigned char pixels[W*H*4];
static NSDate *at(double offset){return [NSDate dateWithTimeIntervalSince1970:1704164645.0+offset];}
static int verify_draw(NSDatePickerCell *cell,NSDatePicker *view){
    memset(pixels,0,sizeof pixels);CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(pixels,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(cs);CHECK(c);
    NSGraphicsContext *prior=[[NSGraphicsContext currentContext]retain];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [cell drawWithFrame:NSMakeRect(2,2,W-4,H-4) inView:view];
    [NSGraphicsContext setCurrentContext:prior];[prior release];CGContextRelease(c);
    size_t red=0,ink=0;
    for(size_t i=0;i<W*H;i++){unsigned char *p=pixels+i*4;if(p[3]>200){if(p[0]>220&&p[1]<30&&p[2]<30)red++;else if(p[0]<190)ink++;}}
    CHECK(red>100&&ink>0&&pixels[3]==0);return 0;
}
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    NSDatePicker *picker=[[NSDatePicker alloc]initWithFrame:NSMakeRect(0,0,W,H)];
    NSDatePickerCell *cell=(NSDatePickerCell *)picker.cell;
    CHECK([cell isKindOfClass:[NSDatePickerCell class]]&&cell.controlView==picker);
    CHECK(picker.datePickerMode==NSSingleDateMode&&picker.timeInterval==0&&picker.dateValue);
    picker.locale=[NSLocale localeWithLocaleIdentifier:@"en_GB"];
    NSCalendar *cal=[[NSCalendar alloc]initWithCalendarIdentifier:NSCalendarIdentifierGregorian];cal.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];
    picker.calendar=cal;cal.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:3600];
    CHECK(picker.calendar!=cal&&[picker.calendar.timeZone secondsFromGMT]==0);[cal release];
    picker.dateValue=at(0);CHECK([cell.dateValue isEqual:at(0)]&&[picker.objectValue isEqual:at(0)]);
    picker.datePickerElements=NSYearMonthDayDatePickerElementFlag;
    CHECK([picker.stringValue isEqual:@"02/01/2024"]);
    cell.datePickerElements=NSYearMonthDatePickerElementFlag;
    CHECK([picker.stringValue isEqual:@"01/2024"]);
    picker.datePickerElements=NSYearMonthDayDatePickerElementFlag|NSHourMinuteSecondDatePickerElementFlag;
    CHECK([picker.stringValue isEqual:@"02/01/2024 03:04:05"]);
    picker.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:3600];
    CHECK([cell.stringValue isEqual:@"02/01/2024 04:04:05"]);picker.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];
    picker.minDate=at(-3600);picker.maxDate=at(7200);
    picker.dateValue=at(-7200);CHECK([picker.dateValue isEqual:at(-3600)]);
    cell.objectValue=at(10800);CHECK([picker.dateValue isEqual:at(7200)]);
    picker.dateValue=at(0);picker.datePickerMode=NSRangeDateMode;picker.timeInterval=10800;
    CHECK(cell.timeInterval==7200&&[picker.dateValue isEqual:at(0)]);
    picker.datePickerElements=NSHourMinuteSecondDatePickerElementFlag;
    CHECK([picker.stringValue isEqual:@"03:04:05 – 05:04:05"]);
    picker.datePickerMode=NSSingleDateMode;CHECK(cell.timeInterval==0);
    picker.datePickerMode=NSRangeDateMode;CHECK(picker.timeInterval==7200);
    picker.dateValue=at(3600);CHECK(picker.timeInterval==3600);
    BOOL raised=NO;@try{picker.maxDate=at(-7200);}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
    CHECK(raised&&[picker.maxDate isEqual:at(7200)]);
    picker.datePickerStyle=NSTextFieldDatePickerStyle;picker.drawsBackground=YES;picker.backgroundColor=[NSColor redColor];
    picker.textColor=[NSColor blackColor];picker.bezeled=YES;picker.presentsCalendarOverlay=YES;
    NSDatePickerCell *copy=[cell copy];
    CHECK(copy!=cell&&copy.controlView==nil&&[copy.dateValue isEqual:at(3600)]&&copy.timeInterval==3600);
    CHECK(copy.datePickerMode==NSRangeDateMode&&copy.datePickerStyle==NSTextFieldDatePickerStyle&&copy.drawsBackground&&copy.isBezeled&&copy.presentsCalendarOverlay);
    CHECK([copy.stringValue isEqual:picker.stringValue]&&[copy.backgroundColor isEqual:picker.backgroundColor]);
    [cell retain];picker.cell=copy;CHECK(cell.controlView==nil&&copy.controlView==picker&&picker.timeInterval==3600);[cell release];
    picker.datePickerMode=NSSingleDateMode;picker.datePickerElements=NSYearMonthDayDatePickerElementFlag;
    CHECK(!verify_draw(copy,picker));[copy release];[picker release];return 0;
}
#endif
int main(void){
    if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool{if(guest())return 1;puts("DATE PICKER RANGE DISPLAY OK");}
#endif
    return 0;
}
