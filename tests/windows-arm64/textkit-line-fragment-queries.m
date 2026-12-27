#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
    unsigned count=0;
    for(int width=20;width<=120;width+=10)for(int pad=0;pad<=7;pad++)for(int x=0;x<=5;x++)
    for(int a=4;a<=12;a++)for(int d=0;d<=4;d++)for(int leading=0;leading<=2;leading++){
        int baseline=a+6,advance=width/2,trailing=2;
        MWTKRect f=mw_tk_fragment(width,x,baseline,a,d,leading,advance,trailing,pad,0);
        MWTKRect u=mw_tk_fragment(width,x,baseline,a,d,leading,advance,trailing,pad,1);
        CHECK(f.x==0&&f.y==6&&f.w==width&&f.y+f.h==baseline+d+leading);
        CHECK(u.x==x&&u.y==f.y&&u.h==f.h&&u.x+u.w==x+pad+advance-trailing+pad);count++;
    }
    printf("PASS %u full/used line rectangle geometry cases\n",count);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
static int near(double a,double b){return fabs(a-b)<.01;}
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"ABCD\nEF\nGHI" attributes:@{NSFontAttributeName:[NSFont fontWithName:@"Menlo-Regular" size:20]}];
    NSLayoutManager *m=[NSLayoutManager new];NSTextContainer *c=[[NSTextContainer alloc]initWithSize:NSMakeSize(150,300)];
    [s addLayoutManager:m];[m addTextContainer:c];c.lineFragmentPadding=7;
    NSRange a,b;NSRect f=[m lineFragmentRectForGlyphAtIndex:2 effectiveRange:&a],u=[m lineFragmentUsedRectForGlyphAtIndex:2 effectiveRange:&b];
    CHECK(NSEqualRanges(a,NSMakeRange(0,5))&&NSEqualRanges(a,b));
    CHECK(near(f.size.width,150)&&near(u.size.width,62)&&near(f.origin.y,0)&&near(u.size.height,f.size.height));
    NSPoint g0=[m locationForGlyphAtIndex:0],g2=[m locationForGlyphAtIndex:2];
    CHECK(near(g0.x,7)&&near(g2.x,31)&&near(g0.y,g2.y)&&g0.y>0);
    NSRect f2=[m lineFragmentRectForGlyphAtIndex:5 effectiveRange:&a];
    CHECK(NSEqualRanges(a,NSMakeRange(5,3))&&f2.origin.y>f.origin.y&&near(f2.size.width,150));
    CHECK(near([m locationForGlyphAtIndex:5].x,7));
    __block NSUInteger seen=0;__block BOOL valid=YES;
    [m enumerateLineFragmentsForGlyphRange:NSMakeRange(2,5) usingBlock:^(NSRect full,NSRect used,NSTextContainer *container,NSRange r,BOOL *stop){
        valid=valid&&container==c&&full.size.width==150&&used.size.width<full.size.width&&NSEqualRanges(r,seen?NSMakeRange(5,3):NSMakeRange(0,5));
        seen++;
    }];
    CHECK(valid&&seen==2);
    seen=0;[m enumerateLineFragmentsForGlyphRange:NSMakeRange(0,s.length) usingBlock:^(NSRect full,NSRect used,NSTextContainer *container,NSRange r,BOOL *stop){seen++;*stop=YES;}];CHECK(seen==1);
    seen=0;[m enumerateLineFragmentsForGlyphRange:NSMakeRange(1,0) usingBlock:^(NSRect full,NSRect used,NSTextContainer *container,NSRange r,BOOL *stop){seen++;}];CHECK(seen==0);
    CHECK(NSIsEmptyRect([m lineFragmentRectForGlyphAtIndex:s.length effectiveRange:&a])&&a.location==NSNotFound);
    c.lineFragmentPadding=11;CHECK(near([m locationForGlyphAtIndex:0].x,11));
    [c release];[m release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXTKIT LINE FRAGMENT QUERIES OK");}
#endif
return 0;}
