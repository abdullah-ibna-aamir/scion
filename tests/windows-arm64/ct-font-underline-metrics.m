#include "../../src/appkit/fonts/design_metrics.h"
#include <stdio.h>
#include <math.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}} while(0)
static int host(void){
    uint8_t p[12]={0};p[8]=255;p[9]=156;p[11]=50;
    for(unsigned q=1;q<=1024;q++){
        double sz=q*.25,y=0,w=0;
        CHECK(mw_font_post_line(p,12,1000,sz,0,&y)&&mw_font_post_line(p,12,1000,sz,1,&w));
        CHECK(fabs(y+sz/10)<1e-10&&fabs(w-sz/20)<1e-10);
    }
    double x=128;
    for(unsigned n=0;n<12;n++)CHECK(!mw_font_post_line(p,n,1000,15,1,&x)&&x==128);
    CHECK(!mw_font_post_line(p,12,0,15,0,&x)&&!mw_font_post_line(p,12,1000,0,1,&x)&&x==128);
    puts("PASS 1024 point sizes, 12 post table boundaries and invalid dimensions");return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CFStringRef names[]={CFSTR("Helvetica"),CFSTR("Helvetica-Bold"),CFSTR("Menlo-Regular")};
    const double sizes[]={7,12.5,24,72};
    for(unsigned i=0;i<3;i++)for(unsigned k=0;k<4;k++){
        double s=sizes[k];
        CTFontRef f=CTFontCreateWithName(names[i],s,NULL);CHECK(f);
        CHECK(fabs(CTFontGetUnderlinePosition(f)+s/10)<1e-9&&fabs(CTFontGetUnderlineThickness(f)-s/20)<1e-9);
        CHECK(fabs([(NSFont *)f underlinePosition]+s/10)<1e-9&&fabs([(NSFont *)f underlineThickness]-s/20)<1e-9);
        CFRelease(f);
    }return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool{if(guest())return 1;puts("CT FONT UNDERLINE METRICS OK");}
#endif
    return 0;
}
