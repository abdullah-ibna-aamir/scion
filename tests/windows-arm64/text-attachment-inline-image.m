#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned n=0;
 for(int x=-5;x<=5;x++)for(int y=-5;y<=5;y++)for(int w=0;w<=9;w++)for(int h=0;h<=9;h++){
  MWTKAttachment r=mw_tk_attachment(x,y,w,h,7,8);double advance=0,a=4,d=3;
  int ordinary=w>0&&h>0;
  CHECK(r.x==(ordinary?x:0)&&r.y==(ordinary?y:0)&&r.width==(ordinary?w:7)&&r.height==(ordinary?h:8));
  CHECK(mw_tk_attachment_advance(r,&advance,&a,&d)&&advance==r.width&&a==fmax(4,r.y+r.height)&&d==fmax(3,-r.y));n++;
 }
 printf("PASS %u inline attachment bounds/advance/vertical extent cases\n",n);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#include <string.h>
enum{W=100,H=80};static unsigned char actual[W*H*4],expected[W*H*4];
static CGContextRef bitmap(unsigned char *p,size_t w,size_t h){
 CGContextRef c;CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();memset(p,0,w*h*4);
 c=CGBitmapContextCreate(p,w,h,8,w*4,cs,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(cs);return c;
}
static int red(const unsigned char *p){return p[0]>220&&p[1]<20&&p[2]<20&&p[3]>220;}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 unsigned char tiny[16];CGContextRef seed=bitmap(tiny,2,2);CGContextSetRGBFillColor(seed,1,0,0,1);CGContextFillRect(seed,CGRectMake(0,0,2,2));CGImageRef image=CGBitmapContextCreateImage(seed);CHECK(image);
 NSImage *ns=[[NSImage alloc]initWithCGImage:image size:NSMakeSize(12,8)];
 NSTextAttachment *attach=[NSTextAttachment new];attach.image=ns;
 NSRect natural=[attach attachmentBoundsForTextContainer:nil proposedLineFragment:NSZeroRect glyphPosition:NSZeroPoint characterIndex:0];
 CHECK(natural.size.width==12&&natural.size.height==8);attach.bounds=NSMakeRect(0,-2,12,8);
 NSAttributedString *item=[NSAttributedString attributedStringWithAttachment:attach];
 CHECK(item.length==1&&[item.string characterAtIndex:0]==0xfffc&&[item attribute:NSAttachmentAttributeName atIndex:0 effectiveRange:NULL]==attach);
 CTFontRef font=CTFontCreateWithName(CFSTR("Menlo-Regular"),20,NULL);
 NSDictionary *attrs=@{(id)kCTFontAttributeName:(id)font,(id)kCTForegroundColorFromContextAttributeName:@YES};
 NSMutableAttributedString *s=[[[NSMutableAttributedString alloc]initWithString:@"A" attributes:attrs]autorelease];
 [s appendAttributedString:item];[s appendAttributedString:[[[NSAttributedString alloc]initWithString:@"B" attributes:attrs]autorelease]];
 [s addAttributes:attrs range:NSMakeRange(0,s.length)];
 CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)s);CHECK(line);
 CGFloat a,d;double width=CTLineGetTypographicBounds(line,&a,&d,NULL);
 CHECK(fabs(width-36)<.01&&fabs(CTLineGetOffsetForStringIndex(line,2,NULL)-24)<.01&&a>=6&&d>=2);
 CGContextRef c=bitmap(actual,W,H),ref=bitmap(expected,W,H);CGContextSetRGBFillColor(c,1,1,1,1);
 CGContextSetTextPosition(c,12,50);CTLineDraw(line,c);CGContextDrawImage(ref,CGRectMake(24,48,12,8),image);
 CGContextRelease(c);CGContextRelease(ref);unsigned seen=0;
 for(size_t i=0;i<W*H*4;i+=4){CHECK(red(actual+i)==red(expected+i));if(red(actual+i))seen++;}
 CHECK(seen==96);
 CFRelease(line);CFRelease(font);[attach release];[ns release];CGImageRelease(image);CGContextRelease(seed);return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXT ATTACHMENT INLINE IMAGE OK");}
#endif
return 0;}
