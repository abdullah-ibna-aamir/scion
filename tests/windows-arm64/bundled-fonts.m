/* No host font/desktop access: deterministic guest-only fallback smoke test. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <math.h>
extern CFArrayRef CTFontCopyAvailableTables(CTFontRef,uint32_t);
extern CFDataRef CTFontCopyTable(CTFontRef,uint32_t,uint32_t);
extern unsigned CTFontGetUnitsPerEm(CTFontRef);
extern CFIndex CTFontGetGlyphCount(CTFontRef);
extern CGPathRef CTFontCreatePathForGlyph(CTFontRef,CGGlyph,const CGAffineTransform*);
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);return 1;}}while(0)
static unsigned u16(const unsigned char *p){return ((unsigned)p[0]<<8)|p[1];}
int main(void){@autoreleasepool{
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef f=CTFontCreateWithName(CFSTR("Helvetica"),24,NULL);CHECK(f);
    CFArrayRef tags=CTFontCopyAvailableTables(f,0);CHECK(tags&&CFArrayGetCount(tags)>=5);
    uint32_t expected[]={'head','cmap','hhea','hmtx','maxp','glyf','loca','name'};
    for(unsigned t=0;t<sizeof(expected)/sizeof(*expected);t++){
        bool found=false;for(CFIndex i=0;i<CFArrayGetCount(tags);i++)if((uintptr_t)CFArrayGetValueAtIndex(tags,i)==expected[t])found=true;
        CHECK(found);CFDataRef data=CTFontCopyTable(f,expected[t],0);CHECK(data&&[(NSData*)data length]>0);CFRelease(data);
    }
    CFDataRef head=CTFontCopyTable(f,'head',0),maxp=CTFontCopyTable(f,'maxp',0);
    CHECK([(NSData*)head length]>=54&&CTFontGetUnitsPerEm(f)==u16((const unsigned char*)[(NSData*)head bytes]+18));
    CHECK([(NSData*)maxp length]>=6&&CTFontGetGlyphCount(f)==u16((const unsigned char*)[(NSData*)maxp bytes]+4));
    CHECK(!CTFontCopyTable(f,'xxxx',0));CFRelease(head);CFRelease(maxp);CFRelease(tags);
    UniChar chars[]={'A','B',' ','W','i'};CGGlyph glyphs[5];CHECK(CTFontGetGlyphsForCharacters(f,chars,glyphs,5));
    CHECK(glyphs[0]!=glyphs[1]&&glyphs[0]&&glyphs[1]&&glyphs[0]<CTFontGetGlyphCount(f));
    CGSize advances[5];CHECK(CTFontGetAdvancesForGlyphs(f,0,glyphs,advances,5)>0);
    CHECK(advances[0].width>0&&advances[2].width>0&&advances[3].width>advances[4].width);
    CHECK(CTFontGetAscent(f)>0&&CTFontGetDescent(f)>0&&CTFontGetCapHeight(f)>CTFontGetXHeight(f));
    CGRect bounds[5];CTFontGetBoundingRectsForGlyphs(f,0,glyphs,bounds,5);CHECK(bounds[0].size.width>0&&bounds[0].size.height>0);
    CGPathRef a=CTFontCreatePathForGlyph(f,glyphs[0],NULL),space=CTFontCreatePathForGlyph(f,glyphs[2],NULL);
    CHECK(a&&!CGPathIsEmpty(a));CHECK(space&&CGPathIsEmpty(space));CGPathRelease(a);CGPathRelease(space);
    UniChar missing=0xffff;CGGlyph absent=0xffff;CHECK(!CTFontGetGlyphsForCharacters(f,&missing,&absent,1)&&absent==0);
    CTFontRef mono=CTFontCreateWithName(CFSTR("Menlo"),24,NULL);CGGlyph mg[2];CHECK(CTFontGetGlyphsForCharacters(mono,chars+3,mg,2));
    CGSize ma[2];CTFontGetAdvancesForGlyphs(mono,0,mg,ma,2);CHECK(ma[0].width>0&&fabs(ma[0].width-ma[1].width)<0.001);CFRelease(mono);
    unsigned char pixels[96*48*4]={0};CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(pixels,96,48,8,96*4,cs,kCGImageAlphaPremultipliedLast);CHECK(ctx);
    CGContextSetRGBFillColor(ctx,1,1,1,1);CGPoint pos[]={{5,12},{35,12}};CTFontDrawGlyphs(f,glyphs,pos,2,ctx);
    unsigned ink=0;for(unsigned i=0;i<sizeof(pixels);i++)if(pixels[i])ink++;CHECK(ink>50&&ink<sizeof(pixels));
    CGContextRelease(ctx);CGColorSpaceRelease(cs);CFRelease(f);
    printf("PASS bundled-fonts: real SFNT tags, metrics, glyph IDs, outlines, mono advances, raster ink=%u\n",ink);
    return 37;
}}
