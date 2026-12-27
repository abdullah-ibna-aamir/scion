#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned n=0;
 for(int x=-6;x<=35;x++)for(int y=-5;y<=22;y++)for(int w=1;w<=12;w+=2)for(int h=1;h<=12;h+=2){
    MWTKRect v={x,y,w,h};MWTKRangeHull hull={0};size_t first=99,last=0;
    for(size_t i=0;i<8;i++){
      int gx=(int)(i%4)*8,gy=(int)(i/4)*10;MWTKBounds b={gx,gy,gx+6,gy+8,1};
      mw_tk_viewport_add(&hull,b,v,(MWTKRange){i,1});
      int found=0;
      for(int px=gx;px<gx+6;px++)for(int py=gy;py<gy+8;py++)if(px>=x&&px<x+w&&py>=y&&py<y+h)found=1;
      if(found){if(first==99)first=i;last=i+1;}
    }
    CHECK(hull.valid==(first!=99));if(hull.valid)CHECK(hull.lo==first&&hull.hi==last);n++;
 }
 printf("PASS %u viewport glyph hulls against independent integer-cell intersection oracle\n",n);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
static NSRect insetGlyph(NSLayoutManager *m,NSTextContainer *c,NSUInteger i){
 NSRect b=[m boundingRectForGlyphRange:NSMakeRange(i,1) inTextContainer:c];
 return NSMakeRect(NSMidX(b)-.2,NSMidY(b)-.2,.4,.4);
}
static int guest(void){
 setenv("SCION_BUNDLED_FONTS","1",1);
 NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"ABCD\nEFGH\nIJKL" attributes:@{NSFontAttributeName:[NSFont fontWithName:@"Menlo-Regular" size:20]}];
 NSLayoutManager *m=[NSLayoutManager new];NSTextContainer *c=[[NSTextContainer alloc]initWithSize:NSMakeSize(150,200)];c.lineFragmentPadding=9;[s addLayoutManager:m];[m addTextContainer:c];
 NSRect single=insetGlyph(m,c,2);CHECK(single.origin.x>20&&NSEqualRanges([m glyphRangeForBoundingRect:single inTextContainer:c],NSMakeRange(2,1)));
 NSRect b3=[m boundingRectForGlyphRange:NSMakeRange(3,1) inTextContainer:c];NSRect cross=NSUnionRect(single,NSMakeRect(NSMidX(b3)-.2,NSMidY(b3)-.2,.4,.4));
 CHECK(NSEqualRanges([m glyphRangeForBoundingRect:cross inTextContainer:c],NSMakeRange(2,2)));
 NSRect second=insetGlyph(m,c,7);NSRect two=NSUnionRect(single,second);
 CHECK(NSEqualRanges([m glyphRangeForBoundingRect:two inTextContainer:c],NSMakeRange(2,6)));
 CHECK([m glyphRangeForBoundingRect:NSMakeRect(130,0,10,100) inTextContainer:c].length==0);
 CHECK([m glyphRangeForBoundingRect:NSZeroRect inTextContainer:c].length==0);
 c.maximumNumberOfLines=1;CHECK([m glyphRangeForBoundingRect:second inTextContainer:c].length==0);
 CHECK(NSEqualRanges([m glyphRangeForBoundingRect:two inTextContainer:c],NSMakeRange(2,1)));
 c.maximumNumberOfLines=0;[s replaceCharactersInRange:NSMakeRange(0,s.length) withString:@"A😀B"];
 NSRect pair=[m boundingRectForGlyphRange:NSMakeRange(1,2) inTextContainer:c];
 CHECK(pair.size.width>0);
 NSRange hit=[m glyphRangeForBoundingRect:NSMakeRect(NSMidX(pair)-.1,NSMidY(pair)-.1,.2,.2) inTextContainer:c];
 CHECK(NSEqualRanges(hit,NSMakeRange(1,2)));
 [c release];[m release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("TEXTKIT VIEWPORT GLYPH RANGE OK");}
#endif
 return 0;
}
