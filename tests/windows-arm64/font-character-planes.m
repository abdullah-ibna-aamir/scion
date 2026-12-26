/* Verify the public CoreText coverage API agrees with glyphs that can actually
 * draw, plus Foundation copy and plane storage semantics. Only shipped OFL
 * fonts, a local bitmap, and synthetic data are used. Build without ARC. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL font-character-planes %d: %s\n",__LINE__,#x);return 1;}}while(0)
static BOOL has(CFCharacterSetRef s,uint32_t cp){return CFCharacterSetIsLongCharacterMember(s,cp);}
static BOOL direct(CTFontRef f,uint32_t cp,CGGlyph *out){
    UniChar u[2];CGGlyph g[2]={0};int n=1;
    if(cp<=65535)u[0]=cp;else{cp-=0x10000;u[0]=0xd800+(cp>>10);u[1]=0xdc00+(cp&1023);n=2;}
    BOOL result=CTFontGetGlyphsForCharacters(f,u,g,n);
    *out=g[0];return result && g[0] && (n==1 || !g[1]);
}
static BOOL draws(CTFontRef f,CGGlyph g){
    unsigned char bitmap[64*64*4]={0};CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();if(!cs)return NO;
    CGContextRef c=CGBitmapContextCreate(bitmap,64,64,8,64*4,cs,kCGImageAlphaPremultipliedLast);
    if(!c){CGColorSpaceRelease(cs);return NO;}CGContextSetRGBFillColor(c,1,1,1,1);
    CGPoint p={4,30};CTFontDrawGlyphs(f,&g,&p,1,c);CGContextRelease(c);CGColorSpaceRelease(cs);
    for(size_t i=0;i<sizeof bitmap;i++)if(bitmap[i])return YES;return NO;
}
int main(void){@autoreleasepool{
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef mono=CTFontCreateWithName(CFSTR("Menlo"),24,NULL);
    CTFontRef sans=CTFontCreateWithName(CFSTR("Helvetica"),24,NULL);CHECK(mono&&sans);
    CFCharacterSetRef m=CTFontCopyCharacterSet(mono),s=CTFontCopyCharacterSet(sans);CHECK(m&&s);
    CHECK(CFCharacterSetHasMemberInPlane(m,0)&&CFCharacterSetHasMemberInPlane(m,1));
    CHECK(!CFCharacterSetHasMemberInPlane(s,1)&&!CFCharacterSetHasMemberInPlane(m,2));
    for(uint32_t cp=0x1f67b;cp<=0x1f680;cp++){
        BOOL expected=cp>=0x1f67c && cp<=0x1f67f;CGGlyph g=0;
        CHECK(has(m,cp)==expected && direct(mono,cp,&g)==expected);
        if(expected)CHECK(draws(mono,g));
        CHECK(!has(s,cp)&&!direct(sans,cp,&g));
    }
    CHECK(has(m,'A')&&has(s,'A')&&!has(m,0xf67c)&&!has(m,0xd83d)&&!has(m,0xde7c));
    CFDataRef encoded=CFCharacterSetCreateBitmapRepresentation(NULL,m);CHECK(encoded);
    NSData *data=(NSData *)encoded;CHECK(data.length==8192+1+8192);
    const uint8_t *raw=data.bytes;CHECK(raw[8192]==1);
    CHECK(raw['A'>>3]&(1u<<('A'&7))); CHECK(raw[8193+(0xf67c>>3)]&(1u<<(0xf67c&7)));
    CFCharacterSetRef decoded=CFCharacterSetCreateWithBitmapRepresentation(NULL,encoded);CHECK(decoded);
    CHECK(CFCharacterSetIsSupersetOfSet(m,decoded)&&CFCharacterSetIsSupersetOfSet(decoded,m));
    CFMutableCharacterSetRef edit=CFCharacterSetCreateMutableCopy(NULL,decoded);CHECK(edit);
    CFCharacterSetRemoveCharactersInRange(edit,CFRangeMake(0x1f67c,2));CHECK(!has(edit,0x1f67c)&&has(m,0x1f67c));
    NSCharacterSet *snapshot=[(NSCharacterSet *)edit copy];
    CFCharacterSetAddCharactersInRange(edit,CFRangeMake(0x1ffff,2));
    CHECK(has(edit,0x1ffff)&&has(edit,0x20000)&&!has((CFCharacterSetRef)snapshot,0x20000));
    CHECK(!CFCharacterSetIsSupersetOfSet((CFCharacterSetRef)snapshot,edit));
    CFCharacterSetRef inverse=CFCharacterSetCreateInvertedSet(NULL,decoded);CHECK(inverse);
    CHECK(!has(inverse,0x1f67c)&&has(inverse,0x1f67b)&&has(inverse,0x10fffd));
    CFCharacterSetIntersect(edit,inverse);CHECK(has(edit,0x20000)&&!has(edit,0x1f67f)&&!has(edit,'A'));
    UniChar u[]={0xd83d,0xde7c,'A',0xdbff,0xdffd};NSString *str=[NSString stringWithCharacters:u length:5];
    CFCharacterSetRef fromString=CFCharacterSetCreateWithCharactersInString(NULL,(CFStringRef)str);
    CHECK(has(fromString,0x1f67c)&&has(fromString,0x10fffd)&&has(fromString,'A'));
    CHECK(!has(fromString,0xd83d)&&!has(fromString,0xde7c)&&!has(fromString,0xf67c));
    CFCharacterSetUnion(edit,fromString);CHECK(has(edit,0x20000)&&has(edit,0x1f67c)&&has(edit,0x10fffd));
    CFDataRef multiple=CFCharacterSetCreateBitmapRepresentation(NULL,edit);
    const uint8_t *out=[(NSData *)multiple bytes];CHECK([(NSData *)multiple length]==8192+3*8193);
    CHECK(out[8192]==1&&out[8192+8193]==2&&out[8192+2*8193]==16);
    CFCharacterSetRef back=CFCharacterSetCreateWithBitmapRepresentation(NULL,multiple);CHECK(back);
    CHECK(CFCharacterSetIsSupersetOfSet(edit,back)&&CFCharacterSetIsSupersetOfSet(back,edit));
    CFRelease(back);CFRelease(multiple);CFRelease(fromString);CFRelease(inverse);[snapshot release];
    CFRelease(edit);CFRelease(decoded);CFRelease(encoded);CFRelease(s);CFRelease(m);CFRelease(sans);CFRelease(mono);
    puts("PASS font-character-planes: cmap, drawn glyphs, sparse Unicode sets and bitmap round trip");return 37;
}}
