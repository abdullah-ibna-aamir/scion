#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
    unsigned count=0;
    for(size_t n=0;n<=10;n++)for(size_t a=0;a<=12;a++)for(size_t al=0;al<=12;al++)
    for(size_t b=0;b<=12;b++)for(size_t bl=0;bl<=12;bl++){
        MWTKRange got=mw_tk_intersect((MWTKRange){a,al},(MWTKRange){b,bl},n);
        size_t first=0,total=0;
        for(size_t i=0;i<n;i++)if(i>=a&&i-a<al&&i>=b&&i-b<bl){if(!total)first=i;total++;}
        CHECK(got.length==total&&(!total||got.location==first));count++;
    }
    MWTKRange r=mw_tk_intersect((MWTKRange){SIZE_MAX,17},(MWTKRange){0,SIZE_MAX},40);CHECK(!r.length);
    printf("PASS %u independent slot intersection cases and overflow boundary\n",count);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
enum{W=160,H=110};static unsigned char actual[W*H*4],expected[W*H*4];
static CGContextRef bitmap(unsigned char *p){
    memset(p,0,W*H*4);CGColorSpaceRef s=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(p,W,H,8,W*4,s,kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(s);
    if(c)CGContextSetRGBFillColor(c,1,1,1,1);return c;
}
static BOOL ink(const unsigned char *p){for(size_t i=0;i<W*H*4;i++)if(p[i])return YES;return NO;}
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef font=CTFontCreateWithName(CFSTR("Menlo-Regular"),20,NULL);
    NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"ABCD" attributes:@{(id)kCTFontAttributeName:(id)font,(id)kCTForegroundColorFromContextAttributeName:@YES,NSBackgroundColorAttributeName:[NSColor redColor]}];
    NSLayoutManager *m=[NSLayoutManager new];NSTextContainer *tc=[[NSTextContainer alloc]initWithSize:NSMakeSize(130,100)];
    [s addLayoutManager:m];[m addTextContainer:tc];tc.lineFragmentPadding=7;
    CTLineRef l=CTLineCreateWithAttributedString((CFAttributedStringRef)s);CHECK(l);
    CTRunRef run=(CTRunRef)CFArrayGetValueAtIndex(CTLineGetGlyphRuns(l),0);
    const CGPoint *p=CTRunGetPositionsPtr(run);const CGSize *adv=CTRunGetAdvancesPtr(run);
    const CGGlyph *g=CTRunGetGlyphsPtr(run);CGFloat ascent=0,descent=0;
    CTLineGetTypographicBounds(l,&ascent,&descent,NULL);CHECK(p&&adv&&g);
    NSPoint origin=NSMakePoint(12,90);double base=origin.y-ascent;
    NSGraphicsContext *prior=[[NSGraphicsContext currentContext] retain];
    CGContextRef a=bitmap(actual),b=bitmap(expected);CHECK(a&&b);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:a flipped:NO]];
    [m drawGlyphsForGlyphRange:NSMakeRange(1,1) atPoint:origin];
    CGPoint point=CGPointMake(origin.x+7+p[1].x,base+p[1].y);CTFontDrawGlyphs(font,g+1,&point,1,b);
    [NSGraphicsContext setCurrentContext:prior];CGContextRelease(a);CGContextRelease(b);
    CHECK(ink(expected)&&memcmp(actual,expected,sizeof actual)==0);
    a=bitmap(actual);b=bitmap(expected);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:a flipped:NO]];
    [m drawBackgroundForGlyphRange:NSMakeRange(2,1) atPoint:origin];
    CGContextSetFillColorWithColor(b,[NSColor redColor].CGColor);
    CGContextFillRect(b,CGRectMake(origin.x+7+p[2].x,base-descent,adv[2].width,ascent+descent));
    [NSGraphicsContext setCurrentContext:prior];CGContextRelease(a);CGContextRelease(b);
    CHECK(ink(expected)&&memcmp(actual,expected,sizeof actual)==0);
    a=bitmap(actual);[NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:a flipped:NO]];
    [m drawGlyphsForGlyphRange:NSMakeRange(1,0) atPoint:origin];[m drawBackgroundForGlyphRange:NSMakeRange(99,8) atPoint:origin];
    [NSGraphicsContext setCurrentContext:prior];CGContextRelease(a);CHECK(!ink(actual));
    [prior release];CFRelease(l);CFRelease(font);[tc release];[m release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXTKIT SELECTION DRAW RANGE OK");}
#endif
return 0;}
