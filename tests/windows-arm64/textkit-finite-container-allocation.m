#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned cases=0;
 for(size_t lines=0;lines<=18;lines++)for(size_t cap=0;cap<=20;cap++)for(int h=0;h<=130;h++){
  size_t used=0;while(used<lines&&mw_tk_allocate_line(used,cap,7.0*(used+1),h))used++;
  size_t want=lines;if(cap&&cap<want)want=cap;if(h>0&&(size_t)(h/7)<want)want=h/7;
  CHECK(used==want);cases++;
 }
 printf("PASS %u finite-height and maximum-line prefix allocation cases\n",cases);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
enum {W=160,H=180};static unsigned char px[W*H*4];
static int draw(NSLayoutManager *m,NSRange r){
 memset(px,0,sizeof(px));CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();CGContextRef c=CGBitmapContextCreate(px,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(cs);
 NSGraphicsContext *prior=[[NSGraphicsContext currentContext] retain];[NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
 [m drawGlyphsForGlyphRange:r atPoint:NSMakePoint(0,H-10)];[NSGraphicsContext setCurrentContext:prior];[prior release];CGContextRelease(c);
 for(size_t i=0;i<sizeof(px);i++)if(px[i])return 1;return 0;
}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"AB\nCD\nEF\nGH" attributes:@{NSFontAttributeName:[NSFont fontWithName:@"Menlo-Regular" size:20]}];
 NSLayoutManager *m=[NSLayoutManager new];NSTextContainer *c=[[NSTextContainer alloc]initWithSize:NSMakeSize(150,0)];
 [s addLayoutManager:m];[m addTextContainer:c];[m ensureLayoutForTextContainer:c];
 CHECK(NSEqualRanges([m glyphRangeForTextContainer:c],NSMakeRange(0,s.length)));
 NSRect first=[m lineFragmentRectForGlyphAtIndex:0 effectiveRange:NULL],second=[m lineFragmentRectForGlyphAtIndex:3 effectiveRange:NULL],third=[m lineFragmentRectForGlyphAtIndex:6 effectiveRange:NULL];
 CHECK(first.size.height>0&&second.origin.y>first.origin.y&&third.origin.y>second.origin.y);
 c.maximumNumberOfLines=2;CHECK(NSEqualRanges([m glyphRangeForTextContainer:c],NSMakeRange(0,6))&&m.numberOfGlyphs==s.length);
 NSRect used=[m usedRectForTextContainer:c];CHECK(used.size.height<=NSMaxY(second)+.1&&used.size.height>NSMaxY(first));
 CHECK(NSIsEmptyRect([m boundingRectForGlyphRange:NSMakeRange(6,2) inTextContainer:c])&&!NSIsEmptyRect([m boundingRectForGlyphRange:NSMakeRange(3,2) inTextContainer:c]));
 CHECK(draw(m,NSMakeRange(3,2))&&!draw(m,NSMakeRange(6,2)));
 __block NSUInteger count=0;[m enumerateLineFragmentsForGlyphRange:NSMakeRange(0,s.length) usingBlock:^(NSRect f,NSRect u,NSTextContainer *tc,NSRange r,BOOL *stop){count++;}];CHECK(count==2);
 c.maximumNumberOfLines=0;c.size=NSMakeSize(150,NSMaxY(first)+.01);CHECK(NSEqualRanges([m glyphRangeForTextContainer:c],NSMakeRange(0,3)));
 CHECK([m usedRectForTextContainer:c].size.height<=c.size.height);
 c.size=NSMakeSize(150,first.size.height/3);CHECK([m glyphRangeForTextContainer:c].length==0&&NSIsEmptyRect([m usedRectForTextContainer:c])&&!draw(m,NSMakeRange(0,s.length)));
 c.size=NSMakeSize(150,0);CHECK([m glyphRangeForTextContainer:c].length==s.length&&draw(m,NSMakeRange(6,2)));
 [c release];[m release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("TEXTKIT FINITE CONTAINER ALLOCATION OK");}
#endif
 return 0;
}
