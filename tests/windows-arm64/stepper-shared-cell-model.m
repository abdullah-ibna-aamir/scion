#include "../../src/appkit/stepper_cell_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;}}while(0)
static int host(void){
    unsigned cases=0,geometry=0;
    for(int lo=-5;lo<=5;lo++)for(int hi=lo;hi<=10;hi++)for(int value=lo;value<=hi;value++)for(int bound=-8;bound<=14;bound++){
        MWStepperValue base={lo,hi,value},a=mw_stepper_min(base,bound),b=mw_stepper_max(base,bound);
        double newHi=hi<bound?bound:hi,newLo=lo>bound?bound:lo;
        double lower=value<bound?bound:value>newHi?newHi:value,upper=value>bound?bound:value<newLo?newLo:value;
        CHECK(a.lo==bound&&a.hi==newHi&&a.value==lower);
        CHECK(b.lo==newLo&&b.hi==bound&&b.value==upper);cases++;
        CHECK(mw_stepper_bound(bound,lo,hi)==(bound<lo?lo:bound>hi?hi:bound));
    }
    CHECK(mw_stepper_bound(INFINITY,-3,5)==5&&mw_stepper_bound(-INFINITY,-3,5)==-3&&mw_stepper_bound(NAN,-3,5)==-3);
    for(int w=1;w<=30;w++)for(int h=1;h<=36;h++)for(int flip=0;flip<2;flip++){
        MWStepperRect r={9,13,w,h},c=mw_stepper_center(r),u=mw_stepper_half(c,1,flip),d=mw_stepper_half(c,0,flip);
        CHECK(c.w==(w<15?w:15)&&c.h==(h<22?h:22));
        CHECK(c.x>=r.x&&c.y>=r.y&&c.x+c.w<=r.x+r.w&&c.y+c.h<=r.y+r.h);
        CHECK(u.w==c.w&&d.w==c.w&&u.h+d.h==c.h&&u.x==d.x&&d.h==u.h);
        CHECK((flip?d.y-u.y:u.y-d.y)==c.h/2);
        geometry++;
    }
    printf("PASS %u bound transitions and %u detached arrow-frame cases\n",cases,geometry);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
#include <CoreGraphics/CoreGraphics.h>
@interface UnitFormatter : NSFormatter @end
@implementation UnitFormatter
- (NSString *)stringForObjectValue:(id)o{return [NSString stringWithFormat:@"units:%d",[o intValue]];}
- (BOOL)getObjectValue:(id *)o forString:(NSString *)v errorDescription:(NSString **)e {
    if(![v hasPrefix:@"units:"])return NO;
    if(o)*o=@([[v substringFromIndex:6]intValue]);return YES;
}
@end
enum {W=40,H=40};
static unsigned char pixels[W*H*4];
static int draw(NSStepperCell *cell,NSStepper *view){
    memset(pixels,0,sizeof pixels);CGColorSpaceRef s=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(pixels,W,H,8,W*4,s,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(s);CHECK(c);
    NSGraphicsContext *prior=[[NSGraphicsContext currentContext]retain];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [cell drawWithFrame:NSMakeRect(8,7,24,26) inView:view];
    [NSGraphicsContext setCurrentContext:prior];[prior release];CGContextRelease(c);
    size_t halves[2]={0,0};
    for(size_t y=7;y<33;y++)for(size_t x=8;x<32;x++)if(pixels[(y*W+x)*4+3]>90)halves[y>=20]++;
    CHECK(halves[0]>0&&halves[1]>0&&pixels[3]==0);return 0;
}
static int guest(void){
    NSStepper *step=[[NSStepper alloc]initWithFrame:NSMakeRect(0,0,24,26)];
    NSStepperCell *cell=(NSStepperCell *)step.cell;
    CHECK([cell isKindOfClass:[NSStepperCell class]]&&cell.controlView==step);
    CHECK(step.minValue==0&&step.maxValue==59&&step.increment==1&&step.autorepeat&&step.valueWraps);
    step.minValue=-5;step.maxValue=20;step.increment=2.5;step.autorepeat=NO;step.valueWraps=NO;
    CHECK(cell.minValue==-5&&cell.maxValue==20&&cell.increment==2.5&&!cell.autorepeat&&!cell.valueWraps);
    step.doubleValue=12.5;CHECK(cell.doubleValue==12.5&&step.floatValue==12.5);
    cell.intValue=25;CHECK(step.doubleValue==20&&[step.objectValue intValue]==20);
    step.objectValue=@(-10);CHECK(cell.doubleValue==-5);
    step.integerValue=7;CHECK(cell.doubleValue==7&&[step.stringValue intValue]==7);
    cell.minValue=8;CHECK(step.doubleValue==8&&step.minValue==8);
    step.maxValue=4;CHECK(step.minValue==4&&cell.maxValue==4&&cell.doubleValue==4);
    step.maxValue=30;UnitFormatter *formatter=[UnitFormatter new];step.formatter=formatter;[formatter release];
    step.doubleValue=11;CHECK([cell.stringValue isEqual:@"units:11"]);
    cell.stringValue=@"units:19";CHECK(step.doubleValue==19&&[step.stringValue isEqual:@"units:19"]);
    step.stringValue=@"oops";CHECK(step.doubleValue==19);
    NSStepperCell *copy=[cell copy];CHECK(copy!=cell&&copy.controlView==nil&&copy.doubleValue==19&&copy.increment==2.5);
    CHECK(copy.minValue==4&&copy.maxValue==30&&!copy.autorepeat&&!copy.valueWraps&&[copy.stringValue isEqual:@"units:19"]);
    [cell retain];step.cell=copy;CHECK(cell.controlView==nil&&copy.controlView==step&&step.doubleValue==19);[cell release];
    step.enabled=NO;CHECK(!copy.isEnabled);copy.enabled=YES;CHECK(step.isEnabled);
    CHECK(NSEqualSizes(step.intrinsicContentSize,NSMakeSize(15,22)));
    CHECK(!draw(copy,step));[copy release];[step release];return 0;
}
#endif
int main(void){
    if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool{if(guest())return 1;puts("STEPPER SHARED CELL MODEL OK");}
#endif
    return 0;
}
