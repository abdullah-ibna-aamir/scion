#include <stdio.h>
#include "../../src/appkit/coretext_optical_bounds.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int near(double x,double y){return fabs(x-y)<.0001;}
static int opticalGeometry(void){
    unsigned cases=0;
    for(int a=1;a<=25;a+=3)for(int d=0;d<=8;d+=2)for(int w=0;w<=17;w++)
    for(int z=0;z<=19;z+=3){
        MWCTOpticalRect r=mw_ct_optical_rect(w*.25,a*.5,d*.25),s=mw_ct_optical_rect(z*.5,a*.5,d*.25);
        MWCTOpticalRect u=mw_ct_optical_union(r,s);
        CHECK(near(r.x,0)&&near(r.y,-d*.25)&&near(r.w,w*.25)&&near(r.h,a*.5+d*.25));
        CHECK(near(u.x,0)&&near(u.y,r.y)&&near(u.w,fmax(w*.25,z*.5))&&near(u.h,r.h));cases++;
    }
    MWCTOpticalRect mark=mw_ct_optical_rect(0,15,3);CHECK(mark.w==0&&mark.h==18&&mark.y==-3);
    printf("PASS %u optical extent/union pairs and zero-width mark\n",cases);return 0;
}
#ifdef __OBJC__
static BOOL rectEquals(CGRect a,CGRect b){return near(a.origin.x,b.origin.x)&&near(a.origin.y,b.origin.y)&&near(a.size.width,b.size.width)&&near(a.size.height,b.size.height);}
static int fontModel(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CFStringRef names[]={CFSTR("Helvetica"),CFSTR("Helvetica-Bold"),CFSTR("Menlo")};
    const CGFloat sizes[]={11,26,42};
    UniChar chars[]={'W','i',' ','g'};
    for(unsigned k=0;k<3;k++)for(unsigned j=0;j<3;j++){
        CTFontRef font=CTFontCreateWithName(names[k],sizes[j],NULL);CHECK(font);
        CGGlyph glyphs[4];CHECK(CTFontGetGlyphsForCharacters(font,chars,glyphs,4));
        CGSize advances[4];CTFontGetAdvancesForGlyphs(font,kCTFontOrientationHorizontal,glyphs,advances,4);
        CGFloat a=CTFontGetAscent(font),d=CTFontGetDescent(font),largest=0;
        CGRect rects[5];rects[4]=CGRectMake(500,500,500,500);
        CGRect both=CTFontGetOpticalBoundsForGlyphs(font,glyphs,rects,4,0);
        for(unsigned i=0;i<4;i++){
            CGRect expected=CGRectMake(0,-d,advances[i].width,a+d);CHECK(rectEquals(rects[i],expected));
            largest=fmax(largest,advances[i].width);
        }
        CHECK(rectEquals(both,CGRectMake(0,-d,largest,a+d)));
        CHECK(rectEquals(both,CTFontGetOpticalBoundsForGlyphs(font,glyphs,NULL,4,0)));
        CHECK(rectEquals(rects[4],CGRectMake(500,500,500,500)));
        CHECK(rects[2].size.width>0&&rects[2].size.height>0);
        CHECK(CGRectIsNull(CTFontGetOpticalBoundsForGlyphs(font,glyphs,&rects[4],0,0)));
        CHECK(rectEquals(rects[4],CGRectMake(500,500,500,500)));
        CFRelease(font);
    }return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(opticalGeometry()||fontModel())return 1;puts("CT FONT OPTICAL BOUNDS OK");}
#else
    if(opticalGeometry())return 1;
    puts("CT FONT OPTICAL BOUNDS HOST OK");
#endif
    return 0;
}
