/* An ordinary media/recording label formatter; existing AppKit provider. */
#include <stdio.h>
#include <stdint.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL duration label line %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
#import <AppKit/AppKit.h>
int main(void){@autoreleasepool{
    NSDateComponentsFormatter *f=[[[NSDateComponentsFormatter alloc]init]autorelease];
    CHECK([f isKindOfClass:[NSFormatter class]]);
    CHECK([[f stringFromTimeInterval:3661]isEqual:@"1:01:01"]); // preserve baseline
    f.allowedUnits=NSCalendarUnitMinute|NSCalendarUnitSecond;
    f.unitsStyle=NSDateComponentsFormatterUnitsStylePositional;
    f.zeroFormattingBehavior=NSDateComponentsFormatterZeroFormattingBehaviorPad;
    // Same configuration used for QuickRecorder's elapsed/paused label.
    CHECK([[f stringFromTimeInterval:0]isEqual:@"0:00"]);
    CHECK([[f stringFromTimeInterval:5.9]isEqual:@"0:05"]);
    CHECK([[f stringFromTimeInterval:65]isEqual:@"1:05"]);
    CHECK([[f stringFromTimeInterval:3661]isEqual:@"61:01"]);
    CHECK([[f stringFromTimeInterval:-65]isEqual:@"-1:05"]);
    NSDateComponents *c=[[[NSDateComponents alloc]init]autorelease];c.second=65;
    CHECK([[f stringFromDateComponents:c]isEqual:@"1:05"]);
    NSDate *start=[NSDate dateWithTimeIntervalSince1970:1000],*end=[NSDate dateWithTimeIntervalSince1970:1065];
    CHECK([[f stringFromDate:start toDate:end]isEqual:@"1:05"]);
    NSDateComponentsFormatter *copy=[[f copy]autorelease];
    f.allowedUnits=NSCalendarUnitDay|NSCalendarUnitHour|NSCalendarUnitMinute|NSCalendarUnitSecond;
    CHECK([[f stringFromTimeInterval:3600]isEqual:@"0d 1:00:00"]);
    CHECK(copy!=f&&[[copy stringForObjectValue:@65]isEqual:@"1:05"]);
    f.zeroFormattingBehavior=NSDateComponentsFormatterZeroFormattingBehaviorDefault;
    CHECK([[f stringFromTimeInterval:3610]isEqual:@"1:00:10"]);
    f.unitsStyle=NSDateComponentsFormatterUnitsStyleFull;
    CHECK([[f stringFromTimeInterval:3660]isEqual:@"1 hour, 1 minute"]);
    f.unitsStyle=NSDateComponentsFormatterUnitsStyleAbbreviated;
    CHECK([[f stringFromTimeInterval:3610]isEqual:@"1h 10s"]);
    f.zeroFormattingBehavior=NSDateComponentsFormatterZeroFormattingBehaviorDropLeading;
    CHECK([[f stringFromTimeInterval:600]isEqual:@"10m 0s"]);
    f.zeroFormattingBehavior=NSDateComponentsFormatterZeroFormattingBehaviorDropMiddle;
    CHECK([[f stringFromTimeInterval:3605]isEqual:@"0d 1h 5s"]);
    f.zeroFormattingBehavior=NSDateComponentsFormatterZeroFormattingBehaviorDropTrailing;
    CHECK([[f stringFromTimeInterval:3600]isEqual:@"0d 1h"]);
    f.zeroFormattingBehavior=NSDateComponentsFormatterZeroFormattingBehaviorDropAll;
    CHECK([[f stringFromTimeInterval:3605]isEqual:@"1h 5s"]);
    f.maximumUnitCount=2;
    CHECK([[f stringFromTimeInterval:4230]isEqual:@"1h 10m"]);
    f.maximumUnitCount=0;f.unitsStyle=NSDateComponentsFormatterUnitsStyleShort;
    CHECK([[f stringFromTimeInterval:4230]isEqual:@"1 hr, 10 min, 30 sec"]);
    f.unitsStyle=NSDateComponentsFormatterUnitsStyleBrief;
    CHECK([[f stringFromTimeInterval:4230]isEqual:@"1hr 10min 30sec"]);
    f.unitsStyle=NSDateComponentsFormatterUnitsStyleSpellOut;
    CHECK([[f stringFromTimeInterval:3660]isEqual:@"one hour, one minute"]);
    f.allowedUnits=NSCalendarUnitMinute;f.unitsStyle=NSDateComponentsFormatterUnitsStyleFull;
    CHECK([[f stringFromTimeInterval:7200]isEqual:@"120 minutes"]); // preserve baseline
    f.unitsStyle=NSDateComponentsFormatterUnitsStyleAbbreviated;
    CHECK([[f stringFromTimeInterval:0]isEqual:@"0m"]);
    CHECK([f stringFromTimeInterval:__builtin_nan("")]==nil&&[f stringFromTimeInterval:__builtin_inf()]==nil);
    CHECK([f stringForObjectValue:[NSObject new]]==nil);
    [copy setIncludesTimeRemainingPhrase:YES];
    CHECK([[copy stringFromTimeInterval:65]isEqual:@"1:05 remaining"]);
    puts("PASS appkit-duration-formatter-labels");return 0;
}}
#else
#include "../../src/appkit/durationformat_model.h"
static bool reference(uint64_t seconds,unsigned mask,unsigned policy,bool positional,unsigned max,MWDuration *out){
    unsigned effective=policy;
    if(policy&MWDurationDefault){effective&=~MWDurationDefault;effective|=positional?2:14;}
    const uint64_t units[]={86400,3600,60,1};
    uint64_t before=0,values[4]={0};unsigned first=4,last=0,lastAllowed=0;
    for(unsigned u=0;u<4;++u)if(mask&(1u<<u)){
        values[u]=seconds/units[u];if(before)values[u]%=before/units[u];
        before=units[u];lastAllowed=u;
        if(values[u]){if(first==4)first=u;last=u;}
    }
    unsigned n=0;
    for(unsigned u=0;u<4;++u)if(mask&(1u<<u)){
        unsigned earlier=mask&((1u<<u)-1),later=mask&(~((1u<<(u+1))-1));
        bool zero=values[u]==0,omit=false;
        if(zero&&(effective&2)&&(first==4||u<first))omit=true;
        if(zero&&(effective&8)&&(first==4||u>last))omit=true;
        if(zero&&(effective&4)&&earlier&&later)omit=true;
        if(!omit&&(!max||n<max))out->parts[n++]=(MWDurationPart){u,values[u]};
    }
    if(!n)out->parts[n++]=(MWDurationPart){lastAllowed,0};
    out->count=n;return true;
}
int main(void){
    static const uint64_t values[]={0,1,5,59,60,61,3599,3600,3601,3660,3661,4230,86399,86400,86401,999999,604800,123456789};
    static const unsigned policies[]={0,1,2,4,8,6,10,12,14,MWDurationPad};
    unsigned long checks=0;
    for(unsigned mask=1;mask<16;++mask)for(unsigned p=0;p<sizeof policies/sizeof policies[0];++p)
      for(unsigned style=0;style<2;++style)for(unsigned max=0;max<=4;++max)
        for(size_t i=0;i<sizeof values/sizeof values[0];++i)for(int sign=-1;sign<=1;sign+=2){
           MWDuration d,r;CHECK(mw_duration_parts(sign*(double)values[i],mask,policies[p],style!=0,max,&d));
           CHECK(reference(values[i],mask,policies[p],style!=0,max,&r));
           CHECK(d.count==r.count&&d.negative==(sign<0&&values[i]!=0));
           for(unsigned k=0;k<d.count;++k)CHECK(d.parts[k].unit==r.parts[k].unit&&d.parts[k].amount==r.parts[k].amount);
           ++checks;
        }
    for(uint64_t i=0;i<=172800;++i){
        MWDuration d;CHECK(mw_duration_parts((double)i+.99,12,MWDurationPad,true,0,&d));
        CHECK(d.count==2&&d.parts[0].unit==2&&d.parts[0].amount==i/60&&d.parts[1].amount==i%60);
        ++checks;
    }
    MWDuration d;
    CHECK(!mw_duration_parts(__builtin_nan(""),12,1,true,0,&d));
    CHECK(!mw_duration_parts(__builtin_inf(),12,1,true,0,&d));
    CHECK(!mw_duration_parts(0x1p63,12,1,true,0,&d));
    CHECK(!mw_duration_parts(1,0,1,true,0,&d));
    printf("PASS appkit-duration-formatter-labels host: %lu independent fixed-unit decomposition/zero policy comparisons\n",checks);return 0;
}
#endif
