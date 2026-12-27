#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
    unsigned tests=0;
    for(size_t n=0;n<=24;n++)for(size_t p=0;p<=26;p++)for(size_t d=0;d<=27;d++){
        MWTKRange r=mw_tk_clip((MWTKRange){p,d},n);size_t expected=0;
        for(size_t j=0;j<n;j++)if(j>=p&&j-p<d)expected++;
        CHECK(r.length==expected&&r.location==(p>n?n:p));tests++;
    }
    for(int x=-5;x<=5;x++)for(int y=-5;y<=5;y++)for(int w=1;w<=5;w++)for(int h=1;h<=5;h++){
        MWTKBounds b={0};
        mw_tk_include(&b,0,0,2,3);mw_tk_include(&b,x,y,w,h);
        CHECK(b.minx==(x<0?x:0)&&b.miny==(y<0?y:0)&&b.maxx==(x+w>2?x+w:2)&&b.maxy==(y+h>3?y+h:3));
        tests++;
    }
    MWTKBounds b={0};mw_tk_include(&b,0,0,0,2);mw_tk_include(&b,NAN,2,1,1);CHECK(!b.valid);
    printf("PASS %u bounded range and geometry union cases\n",tests);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
static int near(double a,double b){return fabs(a-b)<0.01;}
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    NSFont *font=[NSFont fontWithName:@"Menlo-Regular" size:20];
    NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"ABCD\nEFGH" attributes:@{NSFontAttributeName:font}];
    NSLayoutManager *m=[NSLayoutManager new];NSTextContainer *c=[[NSTextContainer alloc]initWithSize:NSMakeSize(150,200)];
    [s addLayoutManager:m];[m addTextContainer:c];c.lineFragmentPadding=7;
    NSRect whole=[m boundingRectForGlyphRange:NSMakeRange(0,9) inTextContainer:c];
    NSRect a=[m boundingRectForGlyphRange:NSMakeRange(0,1) inTextContainer:c],b=[m boundingRectForGlyphRange:NSMakeRange(1,1) inTextContainer:c];
    NSRect first=[m boundingRectForGlyphRange:NSMakeRange(0,4) inTextContainer:c];
    NSRect second=[m boundingRectForGlyphRange:NSMakeRange(5,4) inTextContainer:c];
    CHECK(near(a.origin.x,7)&&near(b.origin.x,19)&&near(a.size.width,12)&&near(b.size.width,12));
    CHECK(near(first.size.width,48)&&near(second.size.width,48)&&second.origin.y>first.origin.y);
    CHECK(whole.size.height>first.size.height&&whole.size.height>second.size.height&&near(whole.size.width,first.size.width));
    CHECK(NSIsEmptyRect([m boundingRectForGlyphRange:NSMakeRange(3,0) inTextContainer:c]));
    CHECK(NSIsEmptyRect([m boundingRectForGlyphRange:NSMakeRange(NSUIntegerMax,3) inTextContainer:c]));
    NSRect tail=[m boundingRectForGlyphRange:NSMakeRange(7,10) inTextContainer:c];
    CHECK(near(tail.size.width,24)&&tail.origin.y==second.origin.y);
    c.lineFragmentPadding=14; NSRect shifted=[m boundingRectForGlyphRange:NSMakeRange(1,1) inTextContainer:c];
    CHECK(near(shifted.origin.x,b.origin.x+7)&&near(shifted.size.width,b.size.width));
    [s replaceCharactersInRange:NSMakeRange(0,s.length) withString:@"Z"];CHECK(NSIsEmptyRect([m boundingRectForGlyphRange:NSMakeRange(2,1) inTextContainer:c]));
    [c release];[m release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXTKIT GLYPH RANGE GEOMETRY OK");}
#endif
return 0;}
