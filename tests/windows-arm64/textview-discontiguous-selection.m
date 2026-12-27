#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned cases=0;
 for(size_t len=0;len<=13;len++)for(size_t a=0;a<=15;a++)for(size_t b=0;b<=15;b++)for(size_t d=0;d<=6;d++){
  MWTKRange r[3]={{a,d},{b,6-d},{a/2,b%4}};unsigned char want[16]={0},got[16]={0};
  for(size_t k=0;k<3;k++)for(size_t i=0;i<len;i++)if(i>=r[k].location&&i-r[k].location<r[k].length)want[i]=1;
  size_t n=mw_tk_selection_normalize(r,3,len,0);CHECK(n>=1&&n<=3);
  for(size_t k=0;k<n;k++){
   CHECK(r[k].location<=len&&r[k].length<=len-r[k].location);
   if(k)CHECK(r[k-1].location+r[k-1].length<r[k].location&&r[k].length>0);
   for(size_t i=r[k].location;i<r[k].location+r[k].length;i++)got[i]=1;
  }
  CHECK(!memcmp(want,got,sizeof(want)));cases++;
 }
 printf("PASS %u ordered selection unions independently compared to selected slot sets\n",cases);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
enum {W=140,H=45};static unsigned char pix[W*H*4],before[W*H*4];
static void render(NSTextView *v,unsigned char *p){
 memset(p,0,W*H*4);CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(cs);
 NSGraphicsContext *prior=[[NSGraphicsContext currentContext] retain];
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:YES]];
 [v drawRect:v.bounds];[NSGraphicsContext setCurrentContext:prior];[prior release];CGContextRelease(c);
}
static int changed(int l,int r){for(int y=0;y<H;y++)for(int x=l;x<r;x++)if(memcmp(pix+4*(y*W+x),before+4*(y*W+x),4))return 1;return 0;}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSTextView *v=[[NSTextView alloc]initWithFrame:NSMakeRect(0,0,W,H)];v.verticallyResizable=NO;v.drawsBackground=NO;
 v.font=[NSFont fontWithName:@"Menlo-Regular" size:20];v.string=@"ABCDEFGH";
 v.selectedRange=NSMakeRange(0,0);render(v,before);
 NSMutableArray *ranges=[NSMutableArray arrayWithObjects:[NSValue valueWithRange:NSMakeRange(0,1)],[NSValue valueWithRange:NSMakeRange(5,1)],nil];
 v.selectedRanges=ranges;[ranges removeAllObjects];NSArray *snapshot=[[v.selectedRanges retain] autorelease];
 CHECK(snapshot.count==2&&NSEqualRanges([snapshot[0] rangeValue],NSMakeRange(0,1))&&NSEqualRanges([snapshot[1] rangeValue],NSMakeRange(5,1)));
 CHECK(NSEqualRanges(v.selectedRange,NSMakeRange(0,1)));
 render(v,pix);CHECK(changed(5,17)&&changed(65,77)&&!changed(31,52));
 v.selectedRanges=@[[NSValue valueWithRange:NSMakeRange(4,2)],[NSValue valueWithRange:NSMakeRange(1,3)],[NSValue valueWithRange:NSMakeRange(7,1)]];
 CHECK(v.selectedRanges.count==2&&NSEqualRanges([v.selectedRanges[0] rangeValue],NSMakeRange(1,5)));
 v.selectedRange=NSMakeRange(2,1);CHECK(v.selectedRanges.count==1&&NSEqualRanges([v.selectedRanges[0] rangeValue],NSMakeRange(2,1))&&snapshot.count==2);
 v.string=@"A";CHECK(v.selectedRanges.count==1&&NSEqualRanges(v.selectedRange,NSMakeRange(1,0)));
 [v release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("TEXTVIEW DISCONTIGUOUS SELECTION OK");}
#endif
 return 0;
}
