/* Portable inverse geometry and ordinary public detached NSBox fitting. */
#include <stdio.h>
#include <math.h>
#include "../../src/appkit/box_content_layout.h"
#define CHECK(name,expr) do { if(!(expr)){fprintf(stderr,"FAIL: %s\n",name);return 1;} puts("PASS: " name); } while(0)
static int near(double a,double b){return fabs(a-b)<1e-8;}
static int rect(MWBoxRect b,double x,double y,double w,double h){return near(b.x,x)&&near(b.y,y)&&near(b.w,w)&&near(b.h,h);}
static int geometry(void){
    unsigned cases=0;
    for(int x=-20;x<=20;x+=10)for(int y=-10;y<=10;y+=10)
    for(int w=0;w<=40;w+=5)for(int h=0;h<=25;h+=5)
    for(int mx=0;mx<=8;mx+=2)for(int my=0;my<=6;my+=2)for(int border=0;border<=3;border++){
        MWBoxRect c={x,y,w,h};double ox=mx+border,oy=my+border;
        MWBoxRect b=mw_box_around(c,mx,my,border),q=mw_box_content(b,mx,my,border);
        if(!rect(b,x-ox,y-oy,w+2*ox,h+2*oy)||!rect(q,x,y,w,h)){
            fprintf(stderr,"FAIL inverse box margins\n");return 1;
        }cases++;
    }
    CHECK("tiny box keeps content nonnegative",rect(mw_box_content((MWBoxRect){3,5,2,4},8,9,2),4,7,0,0));
    CHECK("zero border does not add padding",rect(mw_box_around((MWBoxRect){3,5,2,4},0,0,0),3,5,2,4));
    CHECK("fractional margins and border",rect(mw_box_around((MWBoxRect){3,5,20,10},1.25,2.5,.5),1.25,2,23.5,16));
    printf("PASS %u inverse content-frame combinations\n",cases);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface FlippedBoxParent:NSView @end
@implementation FlippedBoxParent
- (BOOL)isFlipped{return YES;}
@end
static BOOL invalidContent(NSBox *b,NSView *v){
    @try{b.contentView=v;}@catch(NSException *e){return [e.name isEqualToString:NSInvalidArgumentException];}
    return NO;
}
static int guest(void){
    NSView *parent=[[NSView alloc]initWithFrame:NSMakeRect(0,0,500,500)];
    NSBox *b=[[NSBox alloc]initWithFrame:NSMakeRect(40,50,120,80)];
    [parent addSubview:b];b.titlePosition=NSNoTitle;
    CHECK("initial content view and documented default margins",b.contentView.superview==b&&NSEqualSizes(b.contentViewMargins,NSMakeSize(5,5)));
    b.boxType=NSBoxCustom;b.borderWidth=2;
    CHECK("custom box allocates border and margin insets",NSEqualRects(b.contentView.frame,NSMakeRect(7,7,106,66)));
    NSRect old=b.contentView.frame;b.contentViewMargins=NSMakeSize(8,6);
    CHECK("changing margins does not immediately resize content",NSEqualRects(b.contentView.frame,old));
    NSRect requested=NSMakeRect(100,120,80,60);
    [b setFrameFromContentFrame:requested];
    CHECK("box wraps requested parent-space content rectangle",NSEqualRects(b.frame,NSMakeRect(90,112,100,76)));
    CHECK("actual content conversion matches requested rectangle",NSEqualRects([b.contentView convertRect:b.contentView.bounds toView:parent],requested));
    [b setFrameSize:NSMakeSize(120,86)];
    CHECK("resizing box resizes content and retains margins",NSEqualRects(b.contentView.frame,NSMakeRect(10,8,100,70)));
    [b setFrameSize:NSMakeSize(2,4)];
    CHECK("small box's content dimensions cannot turn negative",b.contentView.frame.size.width==0&&b.contentView.frame.size.height==0);
    [b setFrameFromContentFrame:requested];
    NSView *content=b.contentView;
    NSView *a=[[NSView alloc]initWithFrame:NSMakeRect(5,8,20,10)],*c=[[NSView alloc]initWithFrame:NSMakeRect(38,29,12,16)];
    [content addSubview:a];[content addSubview:c];
    NSRect aFrame=a.frame,cFrame=c.frame;
    NSRect aParent=[a convertRect:a.bounds toView:parent],cParent=[c convertRect:c.bounds toView:parent];
    [b sizeToFit];
    CHECK("sizeToFit encloses union of child frame extents",NSEqualSizes(content.frame.size,NSMakeSize(45,37))&&NSEqualSizes(b.frame.size,NSMakeSize(65,53)));
    CHECK("fitting preserves child frames and parent positions",NSEqualRects(a.frame,aFrame)&&NSEqualRects(c.frame,cFrame)&&NSEqualRects([a convertRect:a.bounds toView:parent],aParent)&&NSEqualRects([c convertRect:c.bounds toView:parent],cParent));
    [b sizeToFit];CHECK("fitting a second time is idempotent",NSEqualSizes(content.frame.size,NSMakeSize(45,37))&&NSEqualRects([a convertRect:a.bounds toView:parent],aParent));
    b.contentViewMargins=NSMakeSize(4,3);[b sizeToFit];
    CHECK("margin change fits box around unchanged child content",NSEqualSizes(content.frame.size,NSMakeSize(45,37))&&NSEqualSizes(b.frame.size,NSMakeSize(57,47))&&NSEqualRects([a convertRect:a.bounds toView:parent],aParent));
    NSView *replacement=[[NSView alloc]initWithFrame:NSMakeRect(0,0,1,1)];
    [content retain];b.contentView=replacement;
    CHECK("replacement is attached with fitted content geometry",replacement.superview==b&&content.superview==nil&&NSEqualSizes(replacement.frame.size,NSMakeSize(45,37)));
    b.contentView=replacement;CHECK("setting same content does not change attachment",replacement.superview==b&&b.contentView==replacement);
    CHECK("self or ancestor cannot be assigned as content",invalidContent(b,b)&&invalidContent(b,parent)&&b.contentView==replacement);
    [content release];[a release];[c release];[replacement release];
    [parent release];[b release];
    FlippedBoxParent *flip=[[FlippedBoxParent alloc]initWithFrame:NSMakeRect(0,0,300,300)];
    b=[[NSBox alloc]initWithFrame:NSZeroRect];[flip addSubview:b];b.titlePosition=NSNoTitle;
    [b setFrameFromContentFrame:NSMakeRect(15,35,77,33)];
    CHECK("requested content frame is also honored in flipped superview",NSEqualRects([b.contentView convertRect:b.contentView.bounds toView:flip],NSMakeRect(15,35,77,33)));
    [flip release];[b release];return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(geometry()||guest())return 1;puts("BOX CONTENT FITTING OK");}
#else
    if(geometry())return 1;
    puts("BOX CONTENT FITTING HOST OK");
#endif
    return 0;
}
