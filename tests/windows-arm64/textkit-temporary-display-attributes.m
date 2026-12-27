#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned cases=0;
 for(size_t before=0;before<=20;before++)for(size_t p=0;p<=before;p++)for(size_t del=0;del<=before-p;del++)for(size_t ins=0;ins<=7;ins++){
   size_t after=before-del+ins;MWTKRange old;
   CHECK(mw_tk_temp_splice((MWTKRange){p,ins},(ptrdiff_t)ins-(ptrdiff_t)del,before,after,&old)&&old.location==p&&old.length==del);cases++;
 }
 MWTKRange old;CHECK(!mw_tk_temp_splice((MWTKRange){0,1},4,4,5,&old));CHECK(!mw_tk_temp_splice((MWTKRange){3,5},0,4,4,&old));
 printf("PASS %u temporary attribute splice mappings and invalid states\n",cases);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
enum{W=120,H=70};static unsigned char px[W*H*4];
static CGContextRef bitmap(void){memset(px,0,sizeof(px));CGColorSpaceRef s=CGColorSpaceCreateDeviceRGB();CGContextRef c=CGBitmapContextCreate(px,W,H,8,W*4,s,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(s);return c;}
static int ink(void){for(size_t i=0;i<sizeof(px);i++)if(px[i])return 1;return 0;}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"ABCD" attributes:@{NSFontAttributeName:[NSFont fontWithName:@"Menlo-Regular" size:20]}];
 NSLayoutManager *m=[NSLayoutManager new];NSTextContainer *c=[[NSTextContainer alloc]initWithSize:NSMakeSize(100,70)];[s addLayoutManager:m];[m addTextContainer:c];
 [m setTemporaryAttributes:@{NSBackgroundColorAttributeName:[NSColor redColor]} forCharacterRange:NSMakeRange(1,2)];
 [m addTemporaryAttribute:NSUnderlineStyleAttributeName value:@1 forCharacterRange:NSMakeRange(2,1)];
 NSRange effective;NSDictionary *a=[m temporaryAttributesAtCharacterIndex:1 effectiveRange:&effective];
 CHECK(a.count==1&&NSEqualRanges(effective,NSMakeRange(1,1)));
 CHECK([[m temporaryAttribute:NSUnderlineStyleAttributeName atCharacterIndex:2 effectiveRange:&effective] isEqual:@1]);
 CHECK(![s attribute:NSBackgroundColorAttributeName atIndex:1 effectiveRange:NULL]&&![s attribute:NSUnderlineStyleAttributeName atIndex:2 effectiveRange:NULL]);
 NSGraphicsContext *prior=[[NSGraphicsContext currentContext] retain];CGContextRef ctx=bitmap();
 [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
 [m drawBackgroundForGlyphRange:NSMakeRange(1,1) atPoint:NSMakePoint(8,60)];[NSGraphicsContext setCurrentContext:prior];CGContextRelease(ctx);CHECK(ink());
 [s replaceCharactersInRange:NSMakeRange(0,0) withString:@"X"];
 CHECK(![m temporaryAttribute:NSBackgroundColorAttributeName atCharacterIndex:1 effectiveRange:NULL]);
 CHECK([m temporaryAttribute:NSBackgroundColorAttributeName atCharacterIndex:2 effectiveRange:NULL]!=nil);
 CHECK([[m temporaryAttribute:NSUnderlineStyleAttributeName atCharacterIndex:3 effectiveRange:NULL] isEqual:@1]);
 [m removeTemporaryAttribute:NSBackgroundColorAttributeName forCharacterRange:NSMakeRange(0,s.length)];
 ctx=bitmap();[NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
 [m drawBackgroundForGlyphRange:NSMakeRange(0,s.length) atPoint:NSMakePoint(8,60)];
 [NSGraphicsContext setCurrentContext:prior];CGContextRelease(ctx);CHECK(!ink());
 CHECK([[m temporaryAttribute:NSUnderlineStyleAttributeName atCharacterIndex:3 effectiveRange:NULL] isEqual:@1]&&![s attribute:NSUnderlineStyleAttributeName atIndex:3 effectiveRange:NULL]);
 [prior release];[c release];[m release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXTKIT TEMPORARY DISPLAY ATTRIBUTES OK");}
#endif
return 0;}
