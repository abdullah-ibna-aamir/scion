#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned n=0;
 for(int w=1;w<60;w+=2)for(int a=1;a<14;a++)for(int d=0;d<8;d++)for(int l=0;l<5;l++)for(int constraint=0;constraint<=60;constraint+=10)for(int use=0;use<2;use++){
  MWTKDrawing r=mw_tk_drawing_single(w,a,d,l,constraint,use);
  int width=constraint&&constraint<w?constraint:w;
  CHECK(r.y==-d&&r.width==width&&r.height==a+d+(use?l:0));n++;
 }
 for(int lead=0;lead<10;lead++)for(int prior=0;prior<10;prior++)for(int flag=0;flag<2;flag++){
  CHECK(mw_tk_include_line_leading(lead,prior,flag)==(flag&&lead>prior?lead-prior:0));n++;
 }
 printf("PASS %u baseline width/height and optional leading cases\n",n);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
enum{W=180,H=120};
static unsigned char actual[W*H*4],expected[W*H*4],multi[W*H*4];
static CGContextRef bitmap(unsigned char *p){
 memset(p,0,W*H*4);CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(cs);
 CGContextSetRGBFillColor(c,1,1,1,1);return c;
}
static BOOL ink(const unsigned char *p){for(size_t i=0;i<W*H*4;i++)if(p[i])return YES;return NO;}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 CTFontRef font=CTFontCreateWithName(CFSTR("Menlo-Regular"),20,NULL);
 NSDictionary *attrs=@{NSFontAttributeName:(id)font,(id)kCTForegroundColorFromContextAttributeName:@YES};
 NSString *text=@"A\nB";
 NSAttributedString *s=[[[NSAttributedString alloc]initWithString:text attributes:attrs]autorelease];
 NSRect one=[text boundingRectWithSize:NSMakeSize(100,1) options:0 attributes:attrs],
        lines=[text boundingRectWithSize:NSMakeSize(100,100) options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs],
        attr=[s boundingRectWithSize:NSMakeSize(100,1) options:0];
 CHECK(fabs(one.size.width-12)<.01&&lines.size.height>one.size.height&&NSEqualRects(one,attr)&&one.origin.y<0);
 NSRect wrap=[@"ABCDE" boundingRectWithSize:NSMakeSize(25,200) options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs];
 CHECK(wrap.size.width<=25&&wrap.size.height>one.size.height);
 NSRect leading=[s boundingRectWithSize:NSMakeSize(100,100) options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingUsesFontLeading];
 CHECK(leading.size.height>=lines.size.height);
 CGContextRef a=bitmap(actual),b=bitmap(expected),c=bitmap(multi);NSGraphicsContext *prior=[[NSGraphicsContext currentContext] retain];
 NSRect rect=NSMakeRect(12,90,100,1);
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:a flipped:NO]];
 [text drawWithRect:rect options:0 attributes:attrs];
 UniChar u='A';CGGlyph g=0;CHECK(CTFontGetGlyphsForCharacters(font,&u,&g,1));
 CGPoint pt=CGPointMake(12,90);CTFontDrawGlyphs(font,&g,&pt,1,b);
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
 [s drawWithRect:NSMakeRect(12,90,100,100) options:NSStringDrawingUsesLineFragmentOrigin];
 [NSGraphicsContext setCurrentContext:prior];CGContextRelease(a);CGContextRelease(b);CGContextRelease(c);
 CHECK(ink(expected)&&memcmp(actual,expected,sizeof actual)==0&&ink(multi)&&memcmp(multi,actual,sizeof actual)!=0);
 a=bitmap(actual);b=bitmap(expected);
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:a flipped:NO]];
 [text drawWithRect:NSMakeRect(12,90,100,1) options:0 attributes:attrs];
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:b flipped:NO]];
 [s drawWithRect:NSMakeRect(12,90,100,999) options:0];
 [NSGraphicsContext setCurrentContext:prior];CGContextRelease(a);CGContextRelease(b);CHECK(memcmp(actual,expected,sizeof actual)==0);
 [prior release];CFRelease(font);return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("STRING DRAWING OPTIONS OK");}
#endif
return 0;}
