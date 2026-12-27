#include "../../src/appkit/scroll_indicator_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double a,double b){return fabs(a-b)<1e-9;}
static int host(void){
 unsigned long cases=0,ind=0;
 for(int w=0;w<=28;w+=2)for(int h=0;h<=28;h+=2)for(int dw=0;dw<=32;dw+=3)for(int dh=0;dh<=32;dh+=3)
 for(int flags=0;flags<4;flags++)for(int border=0;border<2;border++)for(int hide=0;hide<2;hide++){
    int x=w>2*border?w-2*border:0,y=h>2*border?h-2*border:0,v=x<5?x:5,k=y<5?y:5;
    int best=flags;
    if(hide){int score=3;for(int mask=0;mask<4;mask++){
        if(mask&~flags)continue;
        int needV=(flags&1)&&dh>y-((mask&2)?k:0);
        int needH=(flags&2)&&dw>x-((mask&1)?v:0);
        if((needV&&!(mask&1))||(needH&&!(mask&2)))continue;
        int bits=!!(mask&1)+!!(mask&2);if(bits<score){score=bits;best=mask;}
    }}
    MWScrollTile t=mw_scroll_tile(w,h,border,5,dw,dh,flags&1,flags&2,hide);
    CHECK(t.vertical==((best&1)?v:0)&&t.horizontal==((best&2)?k:0)&&t.width==x-t.vertical&&t.height==y-t.horizontal);cases++;
 }
 for(int d=0;d<=100;d+=2)for(int v=0;v<=100;v+=2)for(int offset=-5;offset<=105;offset+=5){
    MWScrollIndicator r=mw_scroll_indicator(d,v,offset);
    int actual=d>v;double expected=actual?fmin(1,fmax(0,(double)offset/(d-v))):0;
    CHECK(r.enabled==actual&&near(r.proportion,actual?(double)v/d:1)&&near(r.value,expected));ind++;
 }
 CHECK(mw_scroll_knob_length(10,0.5)==10&&mw_scroll_knob_length(25,0.1)==16&&mw_scroll_knob_length(50,0.5)==25);
 printf("PASS %lu independent tiling fixed points, %lu indicator states and 3 minimum-knob cases\n",cases,ind);
 return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
static int rect(NSRect r,double x,double y,double w,double h){return near(r.origin.x,x)&&near(r.origin.y,y)&&near(r.size.width,w)&&near(r.size.height,h);}
static int guest(void){
 NSScrollView *s=[[NSScrollView alloc]initWithFrame:NSMakeRect(0,0,200,150)];
 NSView *doc=[[NSView alloc]initWithFrame:NSMakeRect(10,20,400,300)];s.documentView=doc;
 CHECK(s.verticalScroller==nil&&s.horizontalScroller==nil&&rect(s.contentView.frame,0,0,200,150));
 s.hasVerticalScroller=YES;s.hasHorizontalScroller=YES;
 NSScroller *v=s.verticalScroller,*h=s.horizontalScroller;
 CHECK(v&&h&&v.superview==s&&h.superview==s&&rect(s.contentView.frame,0,15,185,135));
 CHECK(rect(v.frame,185,15,15,135)&&rect(h.frame,0,0,185,15)&&near(v.knobProportion,.45)&&near(h.knobProportion,.4625)&&v.enabled&&h.enabled);
 [s.contentView scrollToPoint:NSMakePoint(117.5,102.5)];CHECK(near(v.doubleValue,.5)&&near(h.doubleValue,.5));
 NSRect knob=[v rectForPart:NSScrollerKnob];CHECK(near(knob.size.height,60.75)&&near(knob.origin.y,37.125));
 [s.contentView scrollToPoint:NSMakePoint(500,900)];CHECK(near(v.doubleValue,1)&&near(h.doubleValue,1));
 NSClipView *unrelated=[[NSClipView alloc]initWithFrame:NSMakeRect(0,0,9,9)];[s reflectScrolledClipView:unrelated];[unrelated release];
 CHECK(near(v.doubleValue,1)&&near(h.doubleValue,1));
 s.autohidesScrollers=YES;[doc setFrameSize:NSMakeSize(100,80)];
 CHECK(v.hidden&&h.hidden&&rect(s.contentView.frame,0,0,200,150)&&!v.enabled&&!h.enabled&&near(v.knobProportion,1));
 [doc setFrameSize:NSMakeSize(190,140)];CHECK(v.hidden&&h.hidden);
 [doc setFrameSize:NSMakeSize(190,160)];CHECK(!v.hidden&&!h.hidden&&rect(s.contentView.frame,0,15,185,135));
 [v retain];NSScroller *replacement=[[NSScroller alloc]initWithFrame:NSZeroRect];s.verticalScroller=replacement;
 CHECK(v.superview==nil&&replacement.superview==s&&s.verticalScroller==replacement);[v release];
 s.autohidesScrollers=NO;s.hasHorizontalScroller=NO;
 CHECK(h.superview==nil&&rect(s.contentView.frame,0,0,185,150)&&rect(replacement.frame,185,0,15,150));
 s.borderType=NSLineBorder;
 CHECK(rect(s.contentView.frame,1,1,183,148)&&rect(replacement.frame,184,1,15,148));
 [replacement release];[doc release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("SCROLLVIEW INDICATOR TILING OK");}
#endif
 return 0;}
