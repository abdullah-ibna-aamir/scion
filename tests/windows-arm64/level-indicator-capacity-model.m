#include "../../src/appkit/level_indicator_model.h"
#include <float.h>
#include <stdio.h>
#include <string.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;}}while(0)
static int near(double a,double b){return fabs(a-b)<1e-8;}
static int host(void){
    unsigned values=0,ticks=0,bands=0,geometry=0;
    for(int lo=-10;lo<=10;lo++)for(int hi=lo;hi<=20;hi++)for(int v=-15;v<=25;v++){
        double clamped=v<lo?lo:v>hi?hi:v;
        CHECK(mw_level_clamp(v,lo,hi)==clamped);
        CHECK(near(mw_level_fraction(v,lo,hi),hi>lo?(clamped-lo)/(hi-lo):0));
        values++;
    }
    CHECK(mw_level_fraction(0,-DBL_MAX,DBL_MAX)==.5&&mw_level_clamp(NAN,3,8)==3);
    for(int lo=-5;lo<=5;lo++)for(int hi=lo;hi<=10;hi++)for(size_t n=1;n<=25;n++)for(size_t i=0;i<n;i++){
        double expected=n==1?lo:lo+(hi-lo)*(double)i/(n-1);
        CHECK(near(mw_level_tick_value(lo,hi,i,n),expected));ticks++;
    }
    for(int w=-5;w<=5;w++)for(int c=-5;c<=5;c++)for(int v=-8;v<=8;v++){
        int sign=c>=w?1:-1;
        MWLevelBand wanted=sign*(v-c)>=0?MWLevelCritical:sign*(v-w)>=0?MWLevelWarning:MWLevelNormal;
        CHECK(mw_level_band(v,w,c)==wanted);bands++;
    }
    for(int w=1;w<=20;w++)for(int h=1;h<=20;h++)for(int pos=0;pos<2;pos++)for(int flip=0;flip<2;flip++){
        MWLevelRect r={7,11,w,h},track=mw_level_track(r,1,pos,flip);
        CHECK(track.x>=r.x&&track.y>=r.y&&track.x+track.w<=r.x+r.w&&track.y+track.h<=r.y+r.h);
        for(size_t i=0;i<7;i++){
            MWLevelRect t=mw_level_tick_rect(r,i,7,3,pos,flip);
            CHECK(t.w>=0&&t.h>=0&&t.x>=r.x&&t.y>=r.y&&t.x+t.w<=r.x+r.w&&t.y+t.h<=r.y+r.h);
            if(i==0||i==3||i==6)CHECK(mw_level_major_tick(i,7,3));
            else CHECK(!mw_level_major_tick(i,7,3));
        }
        MWLevelRect f=mw_level_fill(track,.25,h>w,flip);
        CHECK(near(f.w*f.h,track.w*track.h*.25));
        CHECK(f.x>=track.x&&f.x+f.w<=track.x+track.w&&f.y>=track.y&&f.y+f.h<=track.y+track.h);
        geometry++;
    }
    printf("PASS %u bounded values, %u tick values, %u threshold bands, %u drawing geometry combinations\n",values,ticks,bands,geometry);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
#include <CoreGraphics/CoreGraphics.h>
enum {W=80,H=18};
static unsigned char pixels[W*H*4];
static size_t color_count(unsigned c){
    size_t n=0;
    for(size_t i=0;i<W*H;i++){
        unsigned char *p=pixels+i*4;
        if(p[3]>240&&p[c]>240&&p[(c+1)%3]<15&&p[(c+2)%3]<15)n++;
    }
    return n;
}
static int capacity_draw(NSLevelIndicatorCell *cell,NSLevelIndicator *view,double value,unsigned channel,size_t expected){
    memset(pixels,0,sizeof pixels);
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(pixels,W,H,8,W*4,rgb,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(rgb);
    CHECK(ctx);CGContextSetShouldAntialias(ctx,false);
    NSGraphicsContext *prior=[[NSGraphicsContext currentContext]retain];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
    cell.doubleValue=value;[cell drawWithFrame:NSMakeRect(0,0,W,H) inView:view];
    [NSGraphicsContext setCurrentContext:prior];[prior release];CGContextRelease(ctx);
    CHECK(color_count(channel)==expected);return 0;
}
static int guest(void){
    NSLevelIndicator *meter=[[NSLevelIndicator alloc]initWithFrame:NSMakeRect(0,0,W,H)];
    NSLevelIndicatorCell *cell=(NSLevelIndicatorCell *)meter.cell;
    CHECK([cell isKindOfClass:[NSLevelIndicatorCell class]]&&cell.controlView==meter);
    meter.levelIndicatorStyle=NSContinuousCapacityLevelIndicatorStyle;
    meter.minValue=-20;meter.maxValue=100;meter.warningValue=60;meter.criticalValue=85;
    meter.doubleValue=35;CHECK(cell.doubleValue==35&&meter.integerValue==35&&meter.floatValue==35);
    cell.intValue=95;CHECK(meter.doubleValue==95&&[meter.objectValue intValue]==95);
    meter.doubleValue=101;CHECK(cell.doubleValue==100);cell.doubleValue=-25;CHECK(meter.doubleValue==-20);
    meter.stringValue=@"40";CHECK(meter.doubleValue==40);
    meter.numberOfTickMarks=7;meter.numberOfMajorTickMarks=3;meter.tickMarkPosition=NSTickMarkBelow;
    CHECK(cell.numberOfTickMarks==7&&cell.numberOfMajorTickMarks==3&&near([meter tickMarkValueAtIndex:3],40));
    CHECK([cell tickMarkValueAtIndex:0]==-20&&[meter tickMarkValueAtIndex:6]==100);
    meter.bounds=NSMakeRect(7,11,W,H);
    NSRect first=[meter rectOfTickMarkAtIndex:0],middle=[cell rectOfTickMarkAtIndex:3],last=[meter rectOfTickMarkAtIndex:6];
    CHECK(first.origin.x==7&&NSMaxX(last)==87&&middle.origin.x>first.origin.x&&middle.origin.x<last.origin.x);
    CHECK(NSContainsRect(meter.bounds,first)&&NSContainsRect(meter.bounds,middle)&&NSContainsRect(meter.bounds,last));
    BOOL raised=NO;@try{[meter tickMarkValueAtIndex:7];}@catch(NSException *e){raised=[e.name isEqual:NSRangeException];}CHECK(raised);
    meter.fillColor=[NSColor blueColor];meter.warningFillColor=[NSColor greenColor];meter.criticalFillColor=[NSColor redColor];
    NSLevelIndicatorCell *copy=[cell copy];CHECK(copy!=cell&&copy.controlView==nil&&copy.minValue==-20&&copy.maxValue==100&&copy.doubleValue==40);
    CHECK(copy.numberOfTickMarks==7&&copy.numberOfMajorTickMarks==3&&[copy.warningFillColor isEqual:meter.warningFillColor]);
    [cell retain];meter.cell=copy;CHECK(cell.controlView==nil&&copy.controlView==meter&&meter.doubleValue==40);[cell release];
    meter.minValue=0;meter.numberOfTickMarks=0;meter.bounds=NSMakeRect(0,0,W,H);
    CHECK(!capacity_draw(copy,meter,25,2,200));CHECK(!capacity_draw(copy,meter,65,1,520));CHECK(!capacity_draw(copy,meter,90,0,720));
    meter.maxValue=10;meter.warningValue=6;meter.criticalValue=9;meter.levelIndicatorStyle=NSDiscreteCapacityLevelIndicatorStyle;
    /* The 80-pixel track has ten 8-pixel segments, with a 1-pixel gap after each.
       Four filled segments therefore paint 4*7*10 pixels. */
    CHECK(!capacity_draw(copy,meter,4,2,280));
    [copy release];[meter release];return 0;
}
#endif
int main(void){
    if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool{if(guest())return 1;puts("LEVEL INDICATOR CAPACITY MODEL OK");}
#endif
    return 0;
}
