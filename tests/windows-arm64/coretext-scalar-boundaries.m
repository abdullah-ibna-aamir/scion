/* App-owned, detached CoreText layout and bitmap regression. Uses bundled OFL
 * fonts. No application or physical screen is needed. Compile without ARC. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(v) do { if (!(v)) { fprintf(stderr,"FAIL scalar-boundaries %d: %s\n",__LINE__,#v); return 1; } } while(0)
static BOOL near(CGFloat a,CGFloat b){ return fabs(a-b)<0.01; }
static CGFloat width(CTLineRef line){ return CTLineGetTypographicBounds(line,NULL,NULL,NULL); }
static NSMutableAttributedString *attr(CTFontRef font, const UniChar *u, NSUInteger n, CGFloat kern){
    return [[[NSMutableAttributedString alloc] initWithString:[NSString stringWithCharacters:u length:n]
        attributes:@{(id)kCTFontAttributeName:(id)font,(id)kCTKernAttributeName:@(kern),
                     (id)kCTForegroundColorFromContextAttributeName:@YES}] autorelease];
}
static CTLineRef make(CTFontRef font,const UniChar *u,NSUInteger n,CGFloat kern){
    return CTLineCreateWithAttributedString((CFAttributedStringRef)attr(font,u,n,kern));
}
/* Compare per-run glyph sequences using the same font's public direct cmap.
 * Keeping continuation slots is part of Scion's current model. Don't assume
 * one run: attributed spans and custom truncation tokens may be separated. */
static BOOL holds(CTLineRef line,CTFontRef f,const UniChar *expected,NSUInteger n){
    if(!line || CTLineGetGlyphCount(line)!=(CFIndex)n || n>16)return NO;
    CGGlyph direct[16]={0}; if(n && !CTFontGetGlyphsForCharacters(f,expected,direct,n))return NO;
    CFArrayRef runs=CTLineGetGlyphRuns(line); NSUInteger off=0;
    for(CFIndex i=0;i<CFArrayGetCount(runs);i++){
        CTRunRef r=(CTRunRef)CFArrayGetValueAtIndex(runs,i); CFIndex count=CTRunGetGlyphCount(r);
        if(count<0 || (NSUInteger)count>n-off)return NO;
        const CGGlyph *p=CTRunGetGlyphsPtr(r);
        if(count && (!p || memcmp(p,direct+off,(size_t)count*sizeof(*p))))return NO;
        off+=(NSUInteger)count;
    }
    return off==n;
}
static BOOL truncates(CTLineRef input,CGFloat w,CTLineTruncationType kind,CTLineRef tok,CTFontRef f,
                      const UniChar *expected,NSUInteger n){
    CTLineRef got=CTLineCreateTruncatedLine(input,w,kind,tok);
    BOOL ok=holds(got,f,expected,n) && width(got)<=w+0.01;
    if(got)CFRelease(got);return ok;
}
static BOOL bitmapMatches(CTLineRef line,CTFontRef f,CGGlyph pairGlyph,CGGlyph letter,CGFloat secondOrigin){
    enum{W=144,H=88}; static unsigned char actual[W*H*4],expected[W*H*4];
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB(); if(!cs)return NO;
    CGContextRef a=CGBitmapContextCreate(actual,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);
    CGContextRef b=CGBitmapContextCreate(expected,W,H,8,W*4,cs,kCGImageAlphaPremultipliedLast);
    if(!a || !b){if(a)CGContextRelease(a);if(b)CGContextRelease(b);CGColorSpaceRelease(cs);return NO;}
    CGContextSetRGBFillColor(a,1,1,1,1); CGContextSetRGBFillColor(b,1,1,1,1);
    CGContextSetTextPosition(a,10,35); CTLineDraw(line,a);
    CGGlyph gs[]={pairGlyph,letter}; CGPoint points[]={{10,35},{10+secondOrigin,35}};
    CTFontDrawGlyphs(f,gs,points,2,b); CGContextRelease(a);CGContextRelease(b);CGColorSpaceRelease(cs);
    BOOL ink=NO;for(size_t i=0;i<sizeof actual;i++)if(actual[i]){ink=YES;break;}
    return ink && memcmp(actual,expected,sizeof actual)==0;
}
int main(void){ @autoreleasepool{
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef mono=CTFontCreateWithName(CFSTR("Menlo"),24,NULL);CHECK(mono);
    UniChar pairA[]={0xd83d,0xde7c,'A'}, split[]={'Z',0xd83d,0xde7c,'X'};
    CGGlyph glyphs[3]={0};CHECK(CTFontGetGlyphsForCharacters(mono,pairA,glyphs,3));
    CGSize adv[2];CGGlyph measured[]={glyphs[0],glyphs[2]};CTFontGetAdvancesForGlyphs(mono,0,measured,adv,2);
    /* Noto Sans Mono maps U+1F67C to a double-cell glyph. Derive all
     * clipping and caret thresholds from actual glyph metrics. */
    CHECK(adv[0].width>0 && adv[1].width>0);
    CTLineRef plain=make(mono,pairA,3,0),spaced=make(mono,pairA,3,7); CHECK(plain && spaced);
    CHECK(near(width(spaced)-width(plain),14));
    CHECK(near(CTLineGetOffsetForStringIndex(spaced,2,NULL),adv[0].width+7));
    CHECK(bitmapMatches(spaced,mono,glyphs[0],glyphs[2],adv[0].width+7));
    CFRelease(spaced);CFRelease(plain);
    NSMutableAttributedString *cross=attr(mono,split,4,0);
    [cross addAttribute:(id)kCTKernAttributeName value:@5 range:NSMakeRange(2,2)];
    CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)cross);CHECK(line);
    CHECK(holds(line,mono,split,4)); CFArrayRef rs=CTLineGetGlyphRuns(line);CHECK(CFArrayGetCount(rs)==2);
    CFRange r0=CTRunGetStringRange((CTRunRef)CFArrayGetValueAtIndex(rs,0));
    CFRange r1=CTRunGetStringRange((CTRunRef)CFArrayGetValueAtIndex(rs,1));
    CHECK(r0.location==0 && r0.length==3 && r1.location==3 && r1.length==1);
    CHECK(near(width(line),adv[0].width+2*adv[1].width+5));
    CHECK(CTLineGetStringIndexForPosition(line,CGPointMake(adv[1].width + 0.8*adv[0].width,0))==3);
    __block BOOL interior=NO; CTLineEnumerateCaretOffsets(line,^(double x,CFIndex i,bool leading,bool *stop){
        (void)x;(void)leading;(void)stop;if(i==2)interior=YES;
    });CHECK(!interior);CFRelease(line);
    /* A different run ONLY on the trailing half must not duplicate or swallow
     * the following scalar, including when the pair is the entire line. */
    NSMutableAttributedString *just=attr(mono,pairA,2,0);
    [just addAttribute:(id)kCTKernAttributeName value:@9 range:NSMakeRange(1,1)];
    CTLineRef joined=CTLineCreateWithAttributedString((CFAttributedStringRef)just);
    CHECK(holds(joined,mono,pairA,2) && near(width(joined),adv[0].width));CFRelease(joined);
    UniChar longText[]={0xd83d,0xde7c,'A','B','C',0xd83d,0xde7c}, hash='#';
    CTLineRef input=make(mono,longText,7,0),token=make(mono,&hash,1,0);CHECK(input && token);
    const CGFloat edgeWidth=adv[0].width+adv[1].width+width(token)+0.1;
    const CGFloat middleWidth=2*adv[0].width+width(token)+0.1;
    UniChar end[]={0xd83d,0xde7c,'A','#'}, start[]={'#','C',0xd83d,0xde7c};
    UniChar middle[]={0xd83d,0xde7c,'#',0xd83d,0xde7c};
    CHECK(truncates(input,edgeWidth,kCTLineTruncationEnd,token,mono,end,4));
    CHECK(truncates(input,edgeWidth,kCTLineTruncationStart,token,mono,start,4));
    CHECK(truncates(input,middleWidth,kCTLineTruncationMiddle,token,mono,middle,5));
    CHECK(truncates(input,adv[0].width+0.1,kCTLineTruncationEnd,NULL,mono,longText,2));
    CHECK(truncates(input,adv[0].width*0.25,kCTLineTruncationEnd,NULL,mono,NULL,0));
    CTLineRef noFit=CTLineCreateTruncatedLine(input,adv[0].width*0.25,kCTLineTruncationEnd,token);CHECK(!noFit);
    CFRelease(input);CFRelease(token);CFRelease(mono);
    puts("PASS coretext-scalar-boundaries: attributed pairs, kerned bitmap, start/middle/end clipping");return 37;
} }
