#include "../../src/appkit/coretext_tab_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double a,double b){return fabs(a-b)<.01;}
static int host(void){
 unsigned cases=0;
 for(int pen=0;pen<=90;pen+=2)for(int field=0;field<=60;field+=2)for(int anchor=10;anchor<=150;anchor+=5)for(int mode=0;mode<3;mode++){
  MWCTAlignedTab b={INFINITY,INFINITY};
  b=mw_ct_aligned_tab_consider(b,pen,anchor,field,mode);
  double advance=mw_ct_aligned_tab_advance(b,pen,20);
  double origin=pen+advance,expected=anchor-(mode==1?field:mode==2?field/2.0:0);
  if(expected>pen){
   CHECK(near(origin,expected));
   CHECK(near(mode==1?origin+field:mode==2?origin+field/2.0:origin,anchor));
  }else CHECK(near(origin,(floor(pen/20.0)+1)*20));
  cases++;
 }
 MWCTAlignedTab b={INFINITY,INFINITY};
 b=mw_ct_aligned_tab_consider(b,20,100,30,1);b=mw_ct_aligned_tab_consider(b,20,40,50,1);b=mw_ct_aligned_tab_consider(b,20,60,30,2);
 CHECK(b.anchor==60&&b.start==45);
 printf("PASS %u aligned field anchors, overlap fallbacks and unsorted candidate choice\n",cases);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdlib.h>
#include <string.h>
enum {W=200,H=60};static unsigned char px[W*H*4];
static int colorIn(int l,int r,int component){for(int y=0;y<H;y++)for(int x=l;x<r;x++){unsigned char *q=px+(W*y+x)*4;if(q[3]>64&&q[component]>48&&q[(component+1)%3]<q[component]/2&&q[(component+2)%3]<q[component]/2)return 1;}return 0;}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSMutableParagraphStyle *p=[NSMutableParagraphStyle new];p.defaultTabInterval=40;
 NSTextTab *right=[[[NSTextTab alloc]initWithTextAlignment:NSTextAlignmentRight location:80 options:@{}] autorelease];
 NSTextTab *center=[[[NSTextTab alloc]initWithTextAlignment:NSTextAlignmentCenter location:130 options:@{}] autorelease];
 p.tabStops=@[center,right];
 NSFont *font=[NSFont fontWithName:@"Menlo-Regular" size:20];
 NSMutableAttributedString *s=[[NSMutableAttributedString alloc]initWithString:@"A\tBCD\tEF" attributes:@{NSFontAttributeName:font,NSParagraphStyleAttributeName:p,NSForegroundColorAttributeName:[NSColor blackColor]}];
 [s addAttribute:NSForegroundColorAttributeName value:[NSColor redColor] range:NSMakeRange(2,3)];
 [s addAttribute:NSForegroundColorAttributeName value:[NSColor blueColor] range:NSMakeRange(6,2)];
 CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)s);CHECK(line);
 double x2=CTLineGetOffsetForStringIndex(line,2,NULL),x5=CTLineGetOffsetForStringIndex(line,5,NULL);
 double x6=CTLineGetOffsetForStringIndex(line,6,NULL),end=CTLineGetTypographicBounds(line,NULL,NULL,NULL);
 CHECK(near(x2,44)&&near(x5,80)&&near(x6,118)&&near(end,142)&&near((x6+end)/2,130));
 CTTypesetterRef ts=CTTypesetterCreateWithAttributedString((CFAttributedStringRef)s);
 CTLineRef shifted=CTTypesetterCreateLineWithOffset(ts,CFRangeMake(0,0),10);CHECK(shifted);
 CHECK(near(CTLineGetOffsetForStringIndex(shifted,5,NULL)+10,80)&&near((CTLineGetOffsetForStringIndex(shifted,6,NULL)+CTLineGetTypographicBounds(shifted,NULL,NULL,NULL))/2+10,130));
 CHECK(CTTypesetterSuggestLineBreak(ts,0,end+.1)==s.length&&CTTypesetterSuggestLineBreak(ts,0,end-.1)<s.length);
 NSGraphicsContext *prior=[[NSGraphicsContext currentContext] retain];CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(px,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(cs);
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
 CGContextSetTextPosition(c,0,30);CTLineDraw(line,c);[NSGraphicsContext setCurrentContext:prior];[prior release];CGContextRelease(c);
 CHECK(colorIn(44,80,0)&&colorIn(118,142,2)&&!colorIn(90,110,0)&&!colorIn(85,105,2));
 CFRelease(shifted);CFRelease(ts);CFRelease(line);[s release];[p release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("CORETEXT ALIGNED TAB FIELDS OK");}
#endif
 return 0;
}
