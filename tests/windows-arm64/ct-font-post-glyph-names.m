#include <stdio.h>
#include <stdlib.h>
#include "../../src/appkit/coretext_post_table.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
/* Existing tiny SDK bridge declarations intentionally remain local so the
 * older coretext fixture's void* prototypes stay untouched. */
extern CGFontRef CTFontCopyGraphicsFont(CTFontRef,CTFontDescriptorRef *);
extern void CGFontRelease(CGFontRef);
extern CGGlyph CGFontGetGlyphWithGlyphName(CGFontRef,CFStringRef);
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static void put(unsigned char *p,unsigned n){p[0]=(unsigned char)(n>>8);p[1]=(unsigned char)n;}
static unsigned lookup(const MWCTPostTable *p,const char *s){return mw_ct_post_lookup(p,(const unsigned char *)s,strlen(s));}
static int named(MWCTPostName n,const char *s){return n.length==strlen(s)&&!memcmp(n.bytes,s,n.length);}
static int synthetic(void){
    unsigned char b[80]={0};MWCTPostTable p;MWCTPostName name;
    put(b,1);CHECK(mw_ct_post_open(b,32,258,&p));
    for(unsigned g=0;g<258;g++){CHECK(mw_ct_post_name(&p,g,&name));CHECK(mw_ct_post_lookup(&p,name.bytes,name.length)==g);}
    CHECK(lookup(&p,"A")==36&&lookup(&p,"space")==3);CHECK(!mw_ct_post_name(&p,258,&name));
    CHECK(!mw_ct_post_open(b,32,257,&p));put(b,2);put(b+32,6);
    unsigned idx[]={0,36,258,259,3,257};for(unsigned i=0;i<6;i++)put(b+34+i*2,idx[i]);
    b[46]=7;memcpy(b+47,"uni03A9",7);b[54]=7;memcpy(b+55,"foo.alt",7);
    CHECK(mw_ct_post_open(b,62,6,&p));
    CHECK(lookup(&p,"A")==1&&lookup(&p,"uni03A9")==2&&lookup(&p,"foo.alt")==3&&lookup(&p,"space")==4);
    CHECK(lookup(&p,"FOO.ALT")==0&&lookup(&p,"missing")==0);
    CHECK(mw_ct_post_name(&p,2,&name)&&named(name,"uni03A9"));CHECK(mw_ct_post_name(&p,3,&name)&&named(name,"foo.alt"));
    CHECK(mw_ct_post_name(&p,0,&name)&&named(name,".notdef"));CHECK(!mw_ct_post_name(&p,6,&name));
    unsigned known=99;
    CHECK(mw_ct_post_lookup_found(&p,(const unsigned char *)".notdef",7,&known)&&known==0);
    CHECK(!mw_ct_post_lookup_found(&p,(const unsigned char *)"missing",7,&known)&&known==0);
    for(size_t n=0;n<62;n++)CHECK(!mw_ct_post_open(b,n,6,&p));
    CHECK(!mw_ct_post_open(b,62,7,&p));put(b+40,0xffff);CHECK(!mw_ct_post_open(b,62,6,&p));put(b+40,259);
    b[54]=0;CHECK(!mw_ct_post_open(b,62,6,&p));b[54]=7;
    b[50]=0;CHECK(!mw_ct_post_open(b,62,6,&p));b[50]='0';
    put(b,3);CHECK(!mw_ct_post_open(b,62,6,&p));
    printf("PASS 258 standard-order roundtrips, 62 truncated table boundaries and custom/malformed cases\n");return 0;
}
#ifndef __OBJC__
static uint32_t u32(const unsigned char *p){return ((uint32_t)p[0]<<24)|((uint32_t)p[1]<<16)|((uint32_t)p[2]<<8)|p[3];}
static int realFont(const char *path,unsigned count,unsigned cyr,unsigned fi){
    FILE *f=fopen(path,"rb");CHECK(f);
    CHECK(!fseek(f,0,SEEK_END));long size=ftell(f);CHECK(size>12&&size<10000000&&!fseek(f,0,SEEK_SET));
    unsigned char *d=malloc((size_t)size);CHECK(d);CHECK(fread(d,1,(size_t)size,f)==(size_t)size);fclose(f);
    unsigned tables=mw_ct_post_u16(d+4),actualCount=0;const unsigned char *post=NULL;size_t len=0;
    CHECK(tables<=((size_t)size-12)/16);
    for(unsigned i=0;i<tables;i++){
        const unsigned char *row=d+12+i*16;size_t offset=u32(row+8),n=u32(row+12);
        CHECK(offset<=(size_t)size&&n<=(size_t)size-offset);
        if(!memcmp(row,"post",4)){post=d+offset;len=n;}
        if(!memcmp(row,"maxp",4)&&n>=6)actualCount=mw_ct_post_u16(d+offset+4);
    }
    CHECK(actualCount==count);MWCTPostTable p;CHECK(mw_ct_post_open(post,len,count,&p));
    CHECK(lookup(&p,"A")==36&&lookup(&p,"space")==3&&lookup(&p,"eacute")==171&&lookup(&p,"uni03A9")==373);
    CHECK(lookup(&p,"uni0410")==cyr&&lookup(&p,"fi")==fi);
    for(unsigned g=0;g<count;g++){MWCTPostName n;unsigned found=0;CHECK(mw_ct_post_name(&p,g,&n));CHECK(mw_ct_post_lookup_found(&p,n.bytes,n.length,&found)&&found==g);}
    printf("PASS %u actual bundled glyph-name roundtrips: %s\n",count,path);free(d);return 0;
}
#endif
#ifdef __OBJC__
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    const CFStringRef aliases[]={CFSTR("Helvetica"),CFSTR("Helvetica-Bold"),CFSTR("Menlo-Regular")};
    const CFStringRef names[]={CFSTR(".notdef"),CFSTR("A"),CFSTR("space"),CFSTR("eacute"),CFSTR("uni03A9"),CFSTR("uni0410"),CFSTR("period")};
    const unsigned ids[][7]={{0,36,3,171,373,424,17},{0,36,3,171,373,424,17},{0,36,3,171,373,425,17}};
    for(unsigned k=0;k<3;k++){
        CTFontRef font=CTFontCreateWithName(aliases[k],19,NULL);CHECK(font);
        CGFontRef cg=CTFontCopyGraphicsFont(font,NULL);CHECK(cg);
        for(unsigned i=0;i<7;i++){
            CGGlyph g=CTFontGetGlyphWithName(font,names[i]);CHECK(g==ids[k][i]);
            CHECK(CGFontGetGlyphWithGlyphName(cg,names[i])==g&&[(NSFont *)font glyphWithName:(NSString *)names[i]]==g);
            CFStringRef back=CGFontCopyGlyphNameForGlyph(cg,g);CHECK(back&&CFEqual(back,names[i]));CFRelease(back);
        }
        CGGlyph fi=CTFontGetGlyphWithName(font,CFSTR("fi"));CHECK(fi==(k==2?0:1652));
        if(fi){CFStringRef back=CGFontCopyGlyphNameForGlyph(cg,fi);CHECK(CFEqual(back,CFSTR("fi")));CFRelease(back);}
        UniChar chars[]={'A',' ',0x00E9,0x03A9,0x0410,'.'};CGGlyph glyphs[6];
        CHECK(CTFontGetGlyphsForCharacters(font,chars,glyphs,6));
        for(unsigned i=0;i<6;i++)CHECK(glyphs[i]==ids[k][i+1]);
        CHECK(!CTFontGetGlyphWithName(font,CFSTR("ScionMissingGlyph"))&&!CTFontGetGlyphWithName(font,CFSTR("eAcute")));
        CHECK(CGFontGetGlyphWithGlyphName(cg,CFSTR("ScionMissingGlyph"))==0);
        CHECK([(NSFont *)font glyphWithName:@"ScionMissingGlyph"]==(NSGlyph)-1);
        CHECK([(NSFont *)font glyphWithName:@".notdef"]==0);
        CHECK(!CGFontCopyGlyphNameForGlyph(cg,(CGGlyph)65535));
        CGFontRelease(cg);CFRelease(font);
    }return 0;
}
#endif
int main(int argc,char **argv){
#ifdef __OBJC__
    (void)argc;(void)argv;@autoreleasepool{if(synthetic()||guest())return 1;puts("CT FONT POST GLYPH NAMES OK");}
#else
    if(synthetic())return 1;
    if(argc==4&&(realFont(argv[1],3748,424,1652)||realFont(argv[2],3748,424,1652)||realFont(argv[3],3787,425,0)))return 1;
    puts("CT FONT POST GLYPH NAMES HOST OK");
#endif
    return 0;
}
