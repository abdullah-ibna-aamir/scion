#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned n=0;
 for(int m=0;m<2;m++)for(int f=0;f<2;f++)for(int w=0;w<2;w++)for(int x=-1;x<10;x++)for(int y=-1;y<10;y++){
  CHECK(mw_tk_truncate_enabled(m,f,w,x,y)==(m&&f&&w&&x>0&&y>0));n++;
 }
 for(int bottom=0;bottom<=100;bottom++)for(int h=-1;h<=100;h++){
  CHECK(mw_tk_line_fits(bottom,h)==(h<=0||bottom<=h));n++;
 }
 printf("PASS %u truncation eligibility and last-line height boundaries\n",n);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
enum{W=150,H=90};
static unsigned char actual[W*H*4],reference[W*H*4];
static CGContextRef bitmap(unsigned char *p){memset(p,0,W*H*4);CGColorSpaceRef s=CGColorSpaceCreateDeviceRGB();CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,s,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(s);return c;}
static BOOL compare(NSString *src,NSString *expected,NSDictionary *attrs,NSRect r,NSStringDrawingOptions a,NSStringDrawingOptions b){
 CGContextRef x=bitmap(actual),y=bitmap(reference);NSGraphicsContext *previous=[[NSGraphicsContext currentContext]retain];
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:x flipped:NO]];[src drawWithRect:r options:a attributes:attrs];
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:y flipped:NO]];[expected drawWithRect:r options:b attributes:attrs];
 [NSGraphicsContext setCurrentContext:previous];[previous release];CGContextRelease(x);CGContextRelease(y);
 BOOL ink=NO;for(size_t i=0;i<sizeof(reference);i++)if(reference[i])ink=YES;
 return ink&&memcmp(actual,reference,sizeof(actual))==0;
}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSDictionary *attrs=@{NSFontAttributeName:[NSFont fontWithName:@"Menlo-Regular" size:20],NSForegroundColorAttributeName:[NSColor whiteColor]};
 NSStringDrawingOptions wrapped=NSStringDrawingUsesLineFragmentOrigin,truncate=wrapped|NSStringDrawingTruncatesLastVisibleLine;
 CHECK(compare(@"ABC\nDEF",@"ABC…",attrs,NSMakeRect(10,75,75,30),truncate,wrapped));
 CHECK(compare(@"ABC\nDEF",@"AB…",attrs,NSMakeRect(10,75,40,30),truncate,wrapped));
 CHECK(compare(@"ABC\nDEF",@"ABC",attrs,NSMakeRect(10,50,75,1),NSStringDrawingTruncatesLastVisibleLine,0));
 CHECK(compare(@"ABC",@"ABC",attrs,NSMakeRect(10,75,75,80),truncate,wrapped));
 NSRect bound=[@"ABC\nDEF" boundingRectWithSize:NSMakeSize(40,30) options:truncate attributes:attrs];
 CHECK(bound.size.width<=40&&bound.size.height<=30.01);
 return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("STRING DRAWING LAST LINE ELLIPSIS OK");}
#endif
return 0;}
