#include "../../src/appkit/fonts/design_metrics.h"
#include <stdio.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}} while(0)
static int host(void) {
    uint8_t t[90]={0};t[1]=2;
    for(unsigned x=0;x<65536;x++){
        t[86]=t[88]=(uint8_t)(x>>8);t[87]=t[89]=(uint8_t)x;
        int e=x&&x<32768?(int)x:123;
        CHECK(mw_font_os2_height(t,sizeof(t),0,123)==e);
        CHECK(mw_font_os2_height(t,sizeof(t),1,123)==e);
    }
    for(unsigned n=0;n<90;n++)CHECK(mw_font_os2_height(t,n,0,17)==17);
    t[1]=1;CHECK(mw_font_os2_height(t,90,1,18)==18);
    puts("PASS 65536 signed OS/2 cap/x values, 90 length boundaries, version fallback");return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
extern CGFontRef CTFontCopyGraphicsFont(CTFontRef,CTFontDescriptorRef *);
extern void CGFontRelease(CGFontRef);
static int rect(CGRect r,int x,int y,int right,int top){return r.origin.x==x&&r.origin.y==y&&r.size.width==right-x&&r.size.height==top-y;}
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CFStringRef names[]={CFSTR("Helvetica"),CFSTR("Helvetica-Bold"),CFSTR("Menlo-Regular")};
    int xmin[]={-621,-644,-616},xmax[]={2800,2800,1800}, ymax[]={1067,1069,1229},xh[]={536,546,536};
    int adv[]={639,690,600},left[]={0,0,20},right[]={638,690,580};
    for(unsigned i=0;i<3;i++)for(unsigned k=0;k<2;k++){
        CTFontRef ct=CTFontCreateWithName(names[i],k?65.5:9.25,NULL);
        CGFontRef f=CTFontCopyGraphicsFont(ct,NULL);CHECK(f);
        CHECK(CGFontGetAscent(f)==1069&&CGFontGetDescent(f)==-293&&CGFontGetLeading(f)==0);
        CHECK(CGFontGetCapHeight(f)==714&&CGFontGetXHeight(f)==xh[i]);
        CHECK(rect(CGFontGetFontBBox(f),xmin[i],-389,xmax[i],ymax[i]));
        const CGGlyph gs[]={0,1,36};int a[3];CGRect r[3];
        CHECK(CGFontGetGlyphAdvances(f,gs,3,a)&&a[0]==600&&a[1]==0&&a[2]==adv[i]);
        CHECK(CGFontGetGlyphBBoxes(f,gs,3,r)&&rect(r[0],94,0,505,714)&&rect(r[1],0,0,0,0)&&rect(r[2],left[i],0,right[i],717));
        const CGGlyph bad[]={0,65535};a[0]=192;
        CHECK(!CGFontGetGlyphAdvances(f,bad,2,a)&&a[0]==192&&!CGFontGetGlyphBBoxes(f,bad,2,r));
        CHECK(CGFontGetGlyphAdvances(f,NULL,0,NULL)&&CGFontGetGlyphBBoxes(f,NULL,0,NULL));
        CGFontRelease(f);CFRelease(ct);
    }return 0;
}
#endif
int main(void){
    if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool{if(guest())return 1; puts("CG FONT DESIGN METRICS OK");}
#endif
    return 0;
}
