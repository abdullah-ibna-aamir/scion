#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned n=0;
 for(int x=-8;x<=8;x++)for(int y=-8;y<=8;y++)for(int x2=-4;x2<=4;x2++)for(int y2=-4;y2<=4;y2++){
  MWTKBounds b={0};mw_tk_include(&b,x,y,6,10);mw_tk_include(&b,x2,y2,9,12);
  MWTKRect r=mw_tk_reveal_rect(b,5,11);
  int lo=x<x2?x:x2,top=y<y2?y:y2,hi=x+6>x2+9?x+6:x2+9,bottom=y+10>y2+12?y+10:y2+12;
  CHECK(r.x==lo+5&&r.y==top+11&&r.w==hi-lo&&r.h==bottom-top);n++;
 }
 printf("PASS %u combined reveal geometry with inset translation cases\n",n);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
@interface RevealView : NSTextView
@property NSRect requested;
@property NSUInteger calls;
@end
@implementation RevealView
- (BOOL)scrollRectToVisible:(NSRect)r {_requested=r;_calls++;return [super scrollRectToVisible:r];}
@end
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSScrollView *scroll=[[NSScrollView alloc]initWithFrame:NSMakeRect(0,0,160,55)];
 RevealView *v=[[RevealView alloc]initWithFrame:NSMakeRect(0,0,160,250)];
 v.verticallyResizable=NO;v.textContainerInset=NSMakeSize(8,10);v.textContainer.lineFragmentPadding=6;
 v.font=[NSFont fontWithName:@"Menlo-Regular" size:16];v.string=@"one\ntwo\nthree\nfour\nfive";
 scroll.documentView=v;[scroll.contentView scrollToPoint:NSZeroPoint];
 NSRange original=v.selectedRange;NSUInteger calls=v.calls;
 [v scrollRangeToVisible:NSMakeRange(4,9)];
 NSRect target=v.requested,visible=scroll.documentVisibleRect;
 CHECK(v.calls==calls+1&&target.origin.x>=14&&target.origin.y>10&&target.size.height>30);
 CHECK(scroll.contentView.bounds.origin.y>0&&NSMinY(visible)<=NSMinY(target)+.5&&NSMaxY(visible)>=NSMaxY(target)-.5);
 CHECK(NSEqualRanges(v.selectedRange,original));
 [v scrollRangeToVisible:NSMakeRange(0,0)];
 CHECK(v.requested.size.width==1&&v.requested.origin.x==14&&fabs(v.requested.origin.y-10)<.1&&scroll.contentView.bounds.origin.y<=10+.5);
 calls=v.calls;[v scrollRangeToVisible:NSMakeRange(NSNotFound,0)];CHECK(v.calls==calls);
 [v release];[scroll release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXTVIEW FULL RANGE REVEAL OK");}
#endif
return 0;}
