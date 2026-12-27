#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned cases=0;
 for(size_t length=0;length<=12;length++)for(size_t pos=0;pos<=14;pos++)for(size_t n=0;n<=14;n++)
 for(unsigned style=0;style<16;style++)for(int secure=0;secure<2;secure++){
    MWTKSelectionPaint p=mw_tk_selection_paint((MWTKRange){pos,n},length,style,secure);
    for(size_t i=0;i<length;i++){
       unsigned expected=(i>=pos&&i-pos<n)?(style&(secure?2u:7u)):0;
       unsigned actual=(i>=p.range.location&&i-p.range.location<p.range.length)?p.styles:0;
       CHECK(actual==expected);
    }
    CHECK(p.range.location<=length&&p.range.length<=length-p.range.location);
    cases++;
 }
 printf("PASS %u display-only selection style plans with allocated slot clipping and masking\n",cases);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
enum{W=140,H=50};static unsigned char px[W*H*4],old[W*H*4];
static void draw(NSTextView *v,unsigned char *p){
 memset(p,0,W*H*4);CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(cs);
 NSGraphicsContext *prior=[[NSGraphicsContext currentContext] retain];[NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:YES]];
 [v drawRect:v.bounds];[NSGraphicsContext setCurrentContext:prior];[prior release];CGContextRelease(c);
}
static size_t colorCount(const unsigned char *p,int lo,int hi,int channel){
 size_t count=0;for(int y=0;y<H;y++)for(int x=lo;x<hi;x++){const unsigned char *q=p+(y*W+x)*4;if(q[3]>128&&q[channel]>150&&q[(channel+1)%3]<100&&q[(channel+2)%3]<100)count++;}return count;
}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSTextView *v=[[NSTextView alloc]initWithFrame:NSMakeRect(0,0,W,H)];v.verticallyResizable=NO;v.drawsBackground=NO;v.font=[NSFont fontWithName:@"Menlo-Regular" size:20];v.textColor=[NSColor blackColor];v.string=@"ABCDEFGH";
 v.selectedRange=NSMakeRange(1,2);NSAttributedString *original=[[v.textStorage copy] autorelease];draw(v,old);
 NSMutableDictionary *attrs=[NSMutableDictionary dictionaryWithDictionary:@{NSForegroundColorAttributeName:[NSColor greenColor],NSBackgroundColorAttributeName:[NSColor redColor],NSUnderlineStyleAttributeName:@1,NSFontAttributeName:[NSFont systemFontOfSize:50]}];
 v.selectedTextAttributes=attrs;[attrs removeAllObjects];
 CHECK(v.selectedTextAttributes.count==3&&[v.selectedTextAttributes[NSBackgroundColorAttributeName] isEqual:[NSColor redColor]]&&![v.selectedTextAttributes objectForKey:NSFontAttributeName]);
 draw(v,px);CHECK(colorCount(px,17,41,0)>100&&colorCount(px,17,41,1)>0&&!colorCount(px,50,98,0)&&!colorCount(px,50,98,1));
 CHECK(colorCount(old,17,41,0)==0&&colorCount(old,17,41,1)==0);
 CHECK([original isEqualToAttributedString:v.textStorage]&&NSEqualRanges(v.selectedRange,NSMakeRange(1,2)));
 CHECK(![v.textStorage attribute:NSUnderlineStyleAttributeName atIndex:1 effectiveRange:NULL]);
 v.selectedTextAttributes=@{NSForegroundColorAttributeName:[NSColor blueColor]};draw(v,px);
 CHECK(colorCount(px,17,41,2)>0&&colorCount(px,17,41,0)==0);
 v.selectedRange=NSMakeRange(0,0);draw(v,px);CHECK(!colorCount(px,0,W,2)&&[original isEqualToAttributedString:v.textStorage]);
 [v release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("TEXTVIEW SELECTED TEXT STYLE OK");}
#endif
 return 0;
}
