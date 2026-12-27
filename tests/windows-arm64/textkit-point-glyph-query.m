#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
    unsigned tests=0;
    for(int a=1;a<=12;a++)for(int b=1;b<=12;b++)for(int gap=0;gap<=4;gap++)for(int q=-12;q<=92;q++){
        double x=q*.25;MWTKHit hit={0};
        mw_tk_hit_span(&hit,4,x,0,a);mw_tk_hit_span(&hit,5,x,a+gap,b);
        size_t expected=x<a+gap*.5?4:5;
        double left=expected==4?0:a+gap,width=expected==4?a:b;
        double f=x<left?0:x>left+width?1:(x-left)/width;
        CHECK(hit.valid&&hit.index==expected&&fabs(hit.fraction-f)<1e-12);tests++;
    }
    for(size_t n=0;n<=20;n++)for(size_t p=0;p<=n;p++)for(size_t d=0;d<=n-p;d++)for(int s=0;s<2;s++)for(int e=0;e<2;e++){
        MWTKRange r=mw_tk_expand_pair((MWTKRange){p,d},n,s,e);
        size_t a=p,z=p+d;if(d){if(s&&a)a--;if(e&&z<n)z++;}
        CHECK(r.location==a&&r.length==z-a);tests++;
    }
    printf("PASS %u inverse advance and range scalar-boundary cases\n",tests);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
static int near(double a,double b){return fabs(a-b)<0.01;}
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"ABCD\nEFGH" attributes:@{NSFontAttributeName:[NSFont fontWithName:@"Menlo-Regular" size:20]}];
    NSLayoutManager *m=[NSLayoutManager new];NSTextContainer *c=[[NSTextContainer alloc]initWithSize:NSMakeSize(160,200)];
    [s addLayoutManager:m];[m addTextContainer:c];c.lineFragmentPadding=7;
    NSRect first=[m boundingRectForGlyphRange:NSMakeRange(0,4) inTextContainer:c];
    NSRect second=[m boundingRectForGlyphRange:NSMakeRange(5,4) inTextContainer:c];
    CGFloat frac=0,y=NSMidY(first);
    CHECK([m glyphIndexForPoint:NSMakePoint(10,y) inTextContainer:c fractionOfDistanceThroughGlyph:&frac]==0&&near(frac,.25));
    CHECK([m glyphIndexForPoint:NSMakePoint(16,y) inTextContainer:c fractionOfDistanceThroughGlyph:&frac]==0&&near(frac,.75));
    CHECK([m glyphIndexForPoint:NSMakePoint(22,y) inTextContainer:c fractionOfDistanceThroughGlyph:&frac]==1&&near(frac,.25));
    CHECK([m glyphIndexForPoint:NSMakePoint(-30,y) inTextContainer:c fractionOfDistanceThroughGlyph:&frac]==0&&frac==0);
    CHECK([m glyphIndexForPoint:NSMakePoint(130,y) inTextContainer:c fractionOfDistanceThroughGlyph:&frac]==3&&frac==1);
    CHECK([m glyphIndexForPoint:NSMakePoint(34,NSMidY(second)) inTextContainer:c]==7);
    NSRange actual=NSMakeRange(99,99);
    CHECK(NSEqualRanges([m glyphRangeForCharacterRange:NSMakeRange(2,2) actualCharacterRange:&actual],NSMakeRange(2,2))&&NSEqualRanges(actual,NSMakeRange(2,2)));
    [s replaceCharactersInRange:NSMakeRange(0,s.length) withString:@"A\U0001F600Z"];
    CHECK(m.numberOfGlyphs==4);
    CHECK(NSEqualRanges([m glyphRangeForCharacterRange:NSMakeRange(2,1) actualCharacterRange:&actual],NSMakeRange(1,2))&&NSEqualRanges(actual,NSMakeRange(1,2)));
    CHECK(NSEqualRanges([m characterRangeForGlyphRange:NSMakeRange(1,1) actualGlyphRange:&actual],NSMakeRange(1,2))&&NSEqualRanges(actual,NSMakeRange(1,2)));
    CHECK(NSEqualRanges([m characterRangeForGlyphRange:NSMakeRange(2,0) actualGlyphRange:&actual],NSMakeRange(2,0)));
    [c release];[m release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXTKIT POINT GLYPH QUERY OK");}
#endif
return 0;}
