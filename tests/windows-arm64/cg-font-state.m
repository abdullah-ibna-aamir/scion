/* Guest-only CoreGraphics font state and subpixel positioning regression. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
extern CGFontRef CTFontCopyGraphicsFont(CTFontRef,CTFontDescriptorRef*);
extern void CGFontRelease(CGFontRef);
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);return 1;}}while(0)
#define LEN (96*48*4)
static unsigned render(CGContextRef c,unsigned char *pixels,CGGlyph g,CGPoint p){
    memset(pixels,0,LEN);CGContextShowGlyphsAtPositions(c,&g,&p,1);unsigned n=0;
    for(unsigned i=0;i<LEN;i++)if(pixels[i])n++;return n;
}
int main(void){@autoreleasepool{
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef f=CTFontCreateWithName(CFSTR("Helvetica"),18,NULL),mono=CTFontCreateWithName(CFSTR("Menlo"),18,NULL);
    CHECK(f&&mono);CGFontRef cg=CTFontCopyGraphicsFont(f,NULL),m=CTFontCopyGraphicsFont(mono,NULL);CHECK(cg&&m);
    UniChar ch='A';CGGlyph g=0,mg=0;CHECK(CTFontGetGlyphsForCharacters(f,&ch,&g,1)&&CTFontGetGlyphsForCharacters(mono,&ch,&mg,1));
    unsigned char pixels[LEN]={0},small[LEN],large[LEN],fraction[LEN],integer[LEN];
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();CGContextRef ctx=CGBitmapContextCreate(pixels,96,48,8,96*4,cs,kCGImageAlphaPremultipliedLast);CHECK(ctx);
    CGContextSetRGBFillColor(ctx,1,1,1,1);CGContextSetFont(ctx,cg);CGContextSetFontSize(ctx,12);
    CGFontRelease(cg);CFRelease(f); /* context retains face */
    CGPoint origin={10,12};unsigned s=render(ctx,pixels,g,origin);CHECK(s>0);memcpy(small,pixels,LEN);
    CGContextSaveGState(ctx);CGContextSetFontSize(ctx,30);unsigned l=render(ctx,pixels,g,origin);CHECK(l>s*2);memcpy(large,pixels,LEN);
    CGContextSetFont(ctx,m);CHECK(render(ctx,pixels,mg,origin)>s);CHECK(memcmp(large,pixels,LEN)!=0);
    CGFontRelease(m);CFRelease(mono);CGContextRestoreGState(ctx);CHECK(render(ctx,pixels,g,origin)==s&&!memcmp(pixels,small,LEN));
    CGContextSetFontSize(ctx,24);CGContextSetAllowsFontSubpixelPositioning(ctx,true);CGContextSetShouldSubpixelPositionFonts(ctx,true);
    CGContextSetAllowsFontSubpixelQuantization(ctx,false);CGContextSetShouldSubpixelQuantizeFonts(ctx,true);
    CGPoint p={10.37,12.31};CHECK(render(ctx,pixels,g,p)>0);memcpy(fraction,pixels,LEN);
    CHECK(render(ctx,pixels,g,origin)>0);memcpy(integer,pixels,LEN);CHECK(memcmp(fraction,integer,LEN));
    CGContextSaveGState(ctx);CGContextSetShouldSubpixelPositionFonts(ctx,false);CHECK(render(ctx,pixels,g,p)>0&&!memcmp(pixels,integer,LEN));
    CGContextRestoreGState(ctx);CHECK(render(ctx,pixels,g,p)>0&&!memcmp(pixels,fraction,LEN));
    CGContextSaveGState(ctx);CGContextSetAllowsFontSubpixelPositioning(ctx,false);CGContextRestoreGState(ctx);CHECK(render(ctx,pixels,g,p)>0&&!memcmp(pixels,integer,LEN));
    CGContextSetAllowsFontSubpixelPositioning(ctx,true);CGContextSetAllowsFontSubpixelQuantization(ctx,true);
    CGContextSaveGState(ctx);CGContextSetShouldSubpixelQuantizeFonts(ctx,false);CHECK(render(ctx,pixels,g,p)>0&&!memcmp(pixels,fraction,LEN));CGContextRestoreGState(ctx);
    CHECK(render(ctx,pixels,g,p)>0&&memcmp(pixels,fraction,LEN));
    CGContextSaveGState(ctx);CGContextSetAllowsFontSubpixelQuantization(ctx,false);CGContextRestoreGState(ctx);CHECK(render(ctx,pixels,g,p)>0&&!memcmp(pixels,fraction,LEN));
    CGContextRelease(ctx);CGColorSpaceRelease(cs);
    printf("PASS CGContext fonts: size ink=%u/%u, retained face, save/restore, device-origin positioning and quantization\n",s,l);return 37;
}}
