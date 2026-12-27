#include "../../src/appkit/clip_viewport_model.h"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned long cases=0;
 for(int o=-10;o<=10;o++)for(int n=0;n<=40;n++)for(int v=0;v<=40;v++)for(int r=-20;r<=70;r+=3){
    MWClipAxis d=mw_clip_document_axis(o,n,v);
    int best=o;int distance=abs(r-o);
    for(int z=o;z<=o+(n>v?n-v:0);z++)if(abs(r-z)<distance){distance=abs(r-z);best=z;}
    CHECK(d.min==o&&d.length==(n>v?n:v)&&mw_clip_constrain_axis(o,n,v,r)==best);
    cases++;
 }
 CHECK(mw_clip_constrain_axis(-4,2,8,NAN)==-4&&mw_clip_constrain_axis(3,-2,8,10)==3);
 printf("PASS %lu endpoint and nearest valid integer viewport positions plus finite guards\n",cases);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface ViewportScroll : NSScrollView
@property NSUInteger reflects;
@end
@implementation ViewportScroll
- (void)reflectScrolledClipView:(NSClipView *)v {_reflects++;[super reflectScrolledClipView:v];}
@end
@interface ViewportWitness : NSObject
@property NSUInteger notices;
- (void)changed:(NSNotification *)n;
@end
@implementation ViewportWitness
- (void)changed:(NSNotification *)n {_notices++;}
@end
@interface ViewportDocument : NSView @end
@implementation ViewportDocument
- (BOOL)isFlipped{return YES;}
@end
static int rect(NSRect r,double x,double y,double w,double h){return r.origin.x==x&&r.origin.y==y&&r.size.width==w&&r.size.height==h;}
static int guest(void){
 ViewportScroll *s=[[ViewportScroll alloc]initWithFrame:NSMakeRect(0,0,100,80)];NSClipView *c=s.contentView;
 ViewportWitness *w=[ViewportWitness new];NSNotificationCenter *nc=[NSNotificationCenter defaultCenter];
 [nc addObserver:w selector:@selector(changed:) name:NSViewBoundsDidChangeNotification object:c];
 ViewportDocument *a=[[ViewportDocument alloc]initWithFrame:NSMakeRect(10,20,300,250)];
 NSUInteger before=s.reflects;s.documentView=a;
 CHECK(rect(c.bounds,10,20,100,80)&&rect(c.documentRect,10,20,300,250)&&s.reflects==before+1&&w.notices==1);
 [c scrollToPoint:NSMakePoint(999,999)];
 CHECK(rect(c.bounds,210,190,100,80)&&rect(c.documentRect,10,20,300,250)&&w.notices==2);
 before=s.reflects;[c scrollToPoint:NSMakePoint(999,999)];CHECK(s.reflects==before&&w.notices==2);
 [a setFrameSize:NSMakeSize(140,110)];
 CHECK(rect(c.bounds,50,50,100,80)&&rect(c.documentRect,10,20,140,110)&&s.reflects==before+1&&w.notices==3);
 before=s.reflects;
 a.bounds=NSMakeRect(5,6,70,55);
 CHECK(rect(c.documentVisibleRect,25,21,50,40)&&s.reflects==before+1&&w.notices==3);
 ViewportDocument *b=[[ViewportDocument alloc]initWithFrame:NSMakeRect(-6,9,30,20)];
 s.documentView=b;CHECK(rect(c.bounds,-6,9,100,80)&&rect(c.documentRect,-6,9,100,80)&&w.notices==4);
 before=s.reflects;[a setFrameOrigin:NSMakePoint(9,9)];CHECK(s.reflects==before&&w.notices==4);
 s.documentView=b;CHECK(s.reflects==before&&w.notices==4&&b.superview==c);
 [b setFrameSize:NSMakeSize(200,200)];CHECK(s.reflects==before+1&&rect(c.documentRect,-6,9,200,200));
 [c scrollToPoint:NSMakePoint(90,115)];CHECK(rect(c.bounds,90,115,100,80));
 before=s.reflects;[c setFrameSize:NSMakeSize(150,130)];CHECK(rect(c.bounds,44,79,150,130)&&s.reflects==before+1);
 c.postsBoundsChangedNotifications=NO;NSUInteger notices=w.notices;[c scrollToPoint:NSMakePoint(-6,9)];CHECK(w.notices==notices&&rect(c.bounds,-6,9,150,130));
 s.documentView=nil;CHECK(c.documentView==nil&&NSIsEmptyRect(c.documentVisibleRect)&&b.superview==nil);
 [nc removeObserver:w];[w release];[a release];[b release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("CLIP DOCUMENT VIEWPORT LIFECYCLE OK");}
#endif
 return 0;
}
