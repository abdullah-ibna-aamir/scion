#include <stdio.h>
#include <stdint.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include <math.h>
#include "../../src/foundation/relativeformat.h"
#endif
#define CHECK(x) do{if(!(x)){printf("FAIL relative time line %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
int main(void){@autoreleasepool{
 NSRelativeDateTimeFormatter *f=[[[NSRelativeDateTimeFormatter alloc]init]autorelease];
 f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US"];
 CHECK([[f localizedStringFromTimeInterval:10]isEqual:@"in 10 seconds"]);
 CHECK([[f localizedStringFromTimeInterval:-120]isEqual:@"2 minutes ago"]);
 CHECK([[f localizedStringFromTimeInterval:3600]isEqual:@"in 1 hour"]);
 NSDate *a=[NSDate dateWithTimeIntervalSince1970:1709212500],*b=[a dateByAddingTimeInterval:9];
 CHECK([[f localizedStringForDate:b relativeToDate:a]isEqual:@"in 9 seconds"]);
 CHECK([[f localizedStringForDate:a relativeToDate:b]isEqual:@"9 seconds ago"]);
 NSDateComponents *c=[[[NSDateComponents alloc]init]autorelease];c.day=-1;c.hour=-4;
 CHECK([[f localizedStringFromDateComponents:c]isEqual:@"1 day ago"]);
 f.dateTimeStyle=NSRelativeDateTimeFormatterDateTimeStyleNamed;
 CHECK([[f localizedStringFromDateComponents:c]isEqual:@"yesterday"]);
 c.day=1;CHECK([[f localizedStringFromDateComponents:c]isEqual:@"tomorrow"]);
 CHECK([[f localizedStringFromTimeInterval:0]isEqual:@"now"]);
 f.formattingContext=NSFormattingContextBeginningOfSentence;
 CHECK([[f localizedStringFromDateComponents:c]isEqual:@"Tomorrow"]);
 NSRelativeDateTimeFormatter *g=[[f copy]autorelease];
 g.dateTimeStyle=NSRelativeDateTimeFormatterDateTimeStyleNumeric;g.formattingContext=NSFormattingContextUnknown;
 g.unitsStyle=NSRelativeDateTimeFormatterUnitsStyleSpellOut;c.day=2;
 CHECK([[g localizedStringFromDateComponents:c]isEqual:@"in two days"]);
 c.day=1;CHECK([[f localizedStringFromDateComponents:c]isEqual:@"Tomorrow"]);
 CHECK(g!=f&&[g.locale.localeIdentifier isEqual:@"en_US"]);
 puts("PASS foundation-relative-time-label");return 0;
}}
#else
int main(void){
 MWRelValue v;unsigned samples=0;
 const struct{double seconds;MWRelUnit unit;int64_t result;} cases[]={
  {0,MWRelSecond,0},{59,MWRelSecond,59},{60,MWRelMinute,1},{119.99,MWRelMinute,1},{120,MWRelMinute,2},
  {3599,MWRelMinute,59},{3600,MWRelHour,1},{86399,MWRelHour,23},{86400,MWRelDay,1},
  {604799,MWRelDay,6},{604800,MWRelWeek,1},{2591999,MWRelWeek,4},{2592000,MWRelMonth,1},{31536000,MWRelYear,1}};
 for(size_t i=0;i<sizeof cases/sizeof cases[0];i++)for(int sign=-1;sign<=1;sign+=2){
  CHECK(mw_relative_elapsed(sign*cases[i].seconds,&v)&&v.unit==cases[i].unit&&v.amount==sign*cases[i].result);samples++;
 }
 for(unsigned mask=0;mask<128;mask++)for(unsigned nonzero=0;nonzero<128;nonzero++)for(int sign=-1;sign<=1;sign+=2){
   int64_t units[7];int expected=-1,first=-1;
   for(int i=0;i<7;i++){units[i]=(mask&(1u<<i))?((nonzero&(1u<<i))?sign*(i+1):0):INT64_MAX;
       if(units[i]!=INT64_MAX&&first<0)first=i;
       if(units[i]!=INT64_MAX&&units[i]&&expected<0)expected=i;
   }
   int idx=expected>=0?expected:first>=0?first:6;
   CHECK(mw_relative_select(units,&v)&&(int)v.unit==idx&&v.amount==(expected>=0?sign*(idx+1):0));samples++;
 }
 CHECK(!mw_relative_elapsed(INFINITY,&v)&&!mw_relative_elapsed(NAN,&v));
 CHECK(!strcmp(mw_relative_named((MWRelValue){MWRelDay,-1}),"yesterday"));
 CHECK(!strcmp(mw_relative_named((MWRelValue){MWRelSecond,0}),"now"));
 CHECK(mw_relative_named((MWRelValue){MWRelHour,2})==0);
 CHECK(!strcmp(mw_relative_unit((MWRelValue){MWRelMinute,-1},false),"minute"));
 printf("PASS relative unit host %u independent selection cases and named/finite boundaries\n",samples);return 0;
}
#endif
