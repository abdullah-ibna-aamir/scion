/* Deterministic public CoreText/CoreGraphics fixture using Scion's OFL fonts.
 * No desktop, display, user data, or installed application is required. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x); return 1; } } while (0)
#define NEAR(a,b,t) (fabs((double)(a)-(double)(b)) <= (t))

typedef struct { unsigned count; int minx,miny,maxx,maxy; } Ink;
static Ink ink_bounds(const uint8_t *p, int w, int h) {
    Ink ink={0,w,h,-1,-1};
    for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
        const uint8_t *q=p+4*(y*w+x);
        if (!(q[0]|q[1]|q[2]|q[3])) continue;
        ink.count++;
        if(x<ink.minx)ink.minx=x; if(x>ink.maxx)ink.maxx=x;
        if(y<ink.miny)ink.miny=y; if(y>ink.maxy)ink.maxy=y;
    }
    return ink;
}
static CTLineRef single_line(CTFontRef f, const UniChar *text, NSUInteger n) {
    NSString *s=[NSString stringWithCharacters:text length:n];
    NSAttributedString *a=[[[NSAttributedString alloc] initWithString:s attributes:
        @{(id)kCTFontAttributeName:(id)f,(id)kCTForegroundColorFromContextAttributeName:@YES}] autorelease];
    return CTLineCreateWithAttributedString((CFAttributedStringRef)a);
}
static CTTypesetterRef typesetter(CTFontRef f, const UniChar *text, NSUInteger n) {
    NSString *s=[NSString stringWithCharacters:text length:n];
    NSAttributedString *a=[[[NSAttributedString alloc] initWithString:s attributes:
        @{(id)kCTFontAttributeName:(id)f}] autorelease];
    return CTTypesetterCreateWithAttributedString((CFAttributedStringRef)a);
}
static Ink render(uint8_t *p, int w,int h, int scale, CTFontRef font, CGGlyph glyph, CTLineRef line) {
    Ink empty={0,w,h,-1,-1};
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    if (!cs) return empty;
    CGContextRef c=CGBitmapContextCreate(p,w,h,8,(size_t)w*4,cs,kCGImageAlphaPremultipliedLast);
    if(!c){CGColorSpaceRelease(cs);return empty;}
    CGContextScaleCTM(c,scale,scale);
    CGContextSetRGBFillColor(c,1,1,1,1);
    if(line){CGContextSetTextPosition(c,12,32);CTLineDraw(line,c);}
    else {CGPoint pos={12,32};CTFontDrawGlyphs(font,&glyph,&pos,1,c);}
    CGContextRelease(c);CGColorSpaceRelease(cs);
    return ink_bounds(p,w,h);
}
int main(void) { @autoreleasepool {
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef sans=CTFontCreateWithName(CFSTR("Helvetica"),24,NULL);
    CTFontRef mono=CTFontCreateWithName(CFSTR("Menlo"),24,NULL);
    CTFontRef small=CTFontCreateWithName(CFSTR("Menlo"),12,NULL);
    CHECK(sans&&mono&&small);
    /* Real BMP characters from three scripts and one missing codepoint. */
    UniChar bmp[]={0x00E9,0x03A9,0x0416,0x20AC};CGGlyph bg[4]={0};
    CHECK(CTFontGetGlyphsForCharacters(sans,bmp,bg,4));
    for(int i=0;i<4;i++){CHECK(bg[i]!=0);for(int j=0;j<i;j++)CHECK(bg[i]!=bg[j]);}
    UniChar missing=0xFFFF;CGGlyph missingGlyph=99;
    CHECK(!CTFontGetGlyphsForCharacters(sans,&missing,&missingGlyph,1)&&missingGlyph==0);
    /* U+1F67C is present in the pinned Noto Sans Mono cmap. It is not an emoji fallback claim. */
    UniChar pair[]={0xD83D,0xDE7C};CGGlyph glyph[2]={0},smallGlyph[2]={0};
    CHECK(CTFontGetGlyphsForCharacters(mono,pair,glyph,2)&&glyph[0]!=0&&glyph[1]==0);
    CHECK(CTFontGetGlyphsForCharacters(small,pair,smallGlyph,2)&&smallGlyph[0]==glyph[0]&&smallGlyph[1]==0);
    CGSize advance={0},sa={0};
    CTFontGetAdvancesForGlyphs(mono,0,glyph,&advance,1);
    CTFontGetAdvancesForGlyphs(small,0,smallGlyph,&sa,1);
    CHECK(advance.width>0&&sa.width>0&&NEAR(advance.width,2*sa.width,0.002));
    CGRect big=CTFontGetBoundingRectsForGlyphs(mono,0,glyph,NULL,1);
    CGRect little=CTFontGetBoundingRectsForGlyphs(small,0,smallGlyph,NULL,1);
    CHECK(big.size.width>0&&big.size.height>0&&NEAR(big.size.width,2*little.size.width,0.002)&&NEAR(big.size.height,2*little.size.height,0.002));
    CTLineRef line=single_line(mono,pair,2);CHECK(line);
    CFArrayRef runs=CTLineGetGlyphRuns(line);CHECK(runs&&CFArrayGetCount(runs)==1);
    CTRunRef run=(CTRunRef)CFArrayGetValueAtIndex(runs,0);
    CHECK(CTRunGetStringRange(run).location==0&&CTRunGetStringRange(run).length==2&&CTRunGetGlyphCount(run)>0);
    CGGlyph actual=0;CTRunGetGlyphs(run,CFRangeMake(0,1),&actual);
    CHECK(actual==glyph[0]);
    CHECK(NEAR(CTLineGetTypographicBounds(line,NULL,NULL,NULL),advance.width,0.01));
    CHECK(CTLineGetStringIndexForPosition(line,CGPointMake(advance.width*0.25,0))==0);
    CHECK(CTLineGetStringIndexForPosition(line,CGPointMake(advance.width*0.75,0))==2);
    __block int stops=0;__block BOOL inside=NO;
    CTLineEnumerateCaretOffsets(line,^(double off,CFIndex index,bool leading,bool *stop){(void)off;(void)leading;(void)stop;stops++;if(index==1)inside=YES;});
    CHECK(stops>=2&&!inside);
    /* Narrow lines must still consume a complete supplementary scalar, even with a prefix. */
    UniChar prefix[]={'X',0xD83D,0xDE7C,'Y'};
    CTTypesetterRef t=typesetter(mono,prefix,4);CHECK(t);
    CHECK(CTTypesetterSuggestClusterBreak(t,1,1)==2);
    CHECK(CTTypesetterSuggestLineBreak(t,1,1)==2);
    CHECK(CTTypesetterSuggestClusterBreak(t,0,1)==1);
    CHECK(CTTypesetterSuggestLineBreak(t,0,1)==1);
    CFRelease(t);
    t=typesetter(mono,pair,2);CHECK(t);
    CHECK(CTTypesetterSuggestClusterBreak(t,0,1)==2&&CTTypesetterSuggestLineBreak(t,0,1)==2);
    CFRelease(t);
    /* Same actual contour through public glyph and attributed-line drawing, then 2× CTM. */
    uint8_t *direct=calloc(128*80,4),*line1=calloc(128*80,4),*line2=calloc(256*160,4);
    CHECK(direct&&line1&&line2);
    Ink d=render(direct,128,80,1,mono,glyph[0],NULL);
    Ink one=render(line1,128,80,1,mono,glyph[0],line);
    Ink two=render(line2,256,160,2,mono,glyph[0],line);
    CHECK(d.count>0&&one.count>0&&two.count>0);
    CHECK(!memcmp(direct,line1,128*80*4));
    CHECK(one.minx>=0&&one.maxx<127&&one.miny>=0&&one.maxy<79);
    CHECK(two.minx>=0&&two.maxx<255&&two.miny>=0&&two.maxy<159);
    CHECK(NEAR(two.maxx-two.minx+1,2*(one.maxx-one.minx+1),3));
    CHECK(NEAR(two.maxy-two.miny+1,2*(one.maxy-one.miny+1),3));
    CHECK(two.count>2*one.count);
    free(direct);free(line1);free(line2);CFRelease(line);CFRelease(sans);CFRelease(mono);CFRelease(small);
    printf("PASS coretext-unicode-scale: supplemental glyph, whole-pair breaks/carets, 2x bitmap ink=%u/%u\n",one.count,two.count);
    return 37;
} }
