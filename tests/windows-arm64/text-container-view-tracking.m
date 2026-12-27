#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned cases=0;
 for(int view=1;view<=80;view++)for(int pad=0;pad<=20;pad++)for(int fixed=0;fixed<=10;fixed++)for(int track=0;track<2;track++){
  double extent=mw_tk_tracked_extent(view,pad,fixed,track);
  if(!track)CHECK(extent==fixed);
  else if(view>2*pad)CHECK(extent>0&&extent+pad+pad==view);
  else CHECK(extent>0&&extent<1);
  cases++;
 }
 printf("PASS %u tracked dimensions with fixed-axis retention and both margins\n",cases);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
static int eq(NSSize s,double w,double h){return fabs(s.width-w)<.01&&fabs(s.height-h)<.01;}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSTextContainer *c=[[NSTextContainer alloc]initWithSize:NSMakeSize(120,180)];
 NSTextView *v=[[NSTextView alloc]initWithFrame:NSMakeRect(0,0,240,300) textContainer:c];v.verticallyResizable=NO;
 v.textContainerInset=NSMakeSize(10,15);CHECK(eq(c.size,120,180));
 CHECK(v.textContainerOrigin.x==10&&v.textContainerOrigin.y==15);
 c.widthTracksTextView=YES;CHECK(eq(c.size,220,180));
 c.heightTracksTextView=YES;CHECK(eq(c.size,220,270));
 [v setFrameSize:NSMakeSize(260,340)];CHECK(eq(c.size,240,310));
 v.textContainerInset=NSMakeSize(14,20);CHECK(eq(c.size,232,300)&&v.textContainerOrigin.x==14&&v.textContainerOrigin.y==20);
 c.widthTracksTextView=NO;[v setFrameSize:NSMakeSize(300,380)];CHECK(eq(c.size,232,340));
 c.lineFragmentPadding=9;v.font=[NSFont fontWithName:@"Menlo-Regular" size:20];v.string=@"ABC";
 NSPoint g=[v.layoutManager locationForGlyphAtIndex:0];CHECK(g.x==9);
 CHECK([v characterIndexForInsertionAtPoint:NSMakePoint(v.textContainerOrigin.x+g.x,v.textContainerOrigin.y+g.y)]==0);
 c.heightTracksTextView=NO;c.containerSize=NSMakeSize(180,200);[v setFrameSize:NSMakeSize(310,400)];CHECK(eq(c.size,180,200));
 NSTextView *autoView=[[NSTextView alloc]initWithFrame:NSMakeRect(0,0,100,100)];
 CHECK(autoView.textContainer.widthTracksTextView&&!autoView.textContainer.heightTracksTextView);
 autoView.textContainerInset=NSMakeSize(8,9);CHECK(autoView.textContainer.size.width==84);
 [autoView release];[v release];[c release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("TEXT CONTAINER VIEW TRACKING OK");}
#endif
 return 0;
}
