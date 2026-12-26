// Ordinary slider tick query model. Valid configured values only, no input or rendering.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"SLIDER TICK FAIL %d: %s\n",__LINE__,#c);return 1;}printf("PASS %d: %s\n",__LINE__,#c);}while(0)
static BOOL near_value(double a,double b){return fabs(a-b)<1.e-10;}
@interface TickTarget:NSObject
@property int calls;
- (void)changed:(id)sender;
@end
@implementation TickTarget
- (void)changed:(id)sender{(void)sender;_calls++;}
@end
int main(void){@autoreleasepool{
 TickTarget *target=[[TickTarget new]autorelease];NSSlider *s=[[[NSSlider alloc] initWithFrame:NSZeroRect]autorelease];s.target=target;s.action=@selector(changed:);
 s.minValue=-3;s.maxValue=7;s.numberOfTickMarks=5;s.doubleValue=3.1;
 CHECK(near_value([s tickMarkValueAtIndex:0],-3)&&near_value([s tickMarkValueAtIndex:4],7));
 CHECK(near_value([s tickMarkValueAtIndex:1],-.5)&&near_value([s tickMarkValueAtIndex:2],2)&&near_value([s tickMarkValueAtIndex:3],4.5));
 CHECK(near_value([s closestTickMarkValueToValue:-2],-3)&&near_value([s closestTickMarkValueToValue:-1.2],-.5));
 CHECK(near_value([s closestTickMarkValueToValue:3.6],4.5)&&near_value([s closestTickMarkValueToValue:6.7],7));
 CHECK(near_value([s closestTickMarkValueToValue:-3],-3)&&near_value([s closestTickMarkValueToValue:7],7));
 CHECK(near_value(s.doubleValue,3.1)&&s.numberOfTickMarks==5&&target.calls==0);
 s.minValue=-10;s.maxValue=8;s.numberOfTickMarks=4;
 CHECK(near_value([s tickMarkValueAtIndex:0],-10)&&near_value([s tickMarkValueAtIndex:1],-4)&&near_value([s tickMarkValueAtIndex:2],2)&&near_value([s tickMarkValueAtIndex:3],8));
 CHECK(near_value([s closestTickMarkValueToValue:-6.1],-4)&&near_value([s closestTickMarkValueToValue:.25],2)&&near_value([s closestTickMarkValueToValue:6],8));
 CHECK(near_value(s.doubleValue,3.1)&&s.numberOfTickMarks==4&&target.calls==0);
 puts("SLIDER TICK VALUES OK");return 0;
}}
