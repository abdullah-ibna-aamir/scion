#include "../../src/appkit/font_manager_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 unsigned n=0;
 for(unsigned a=0;a<2048;a++)for(unsigned b=0;b<16;b++){
  uint32_t req=(b&1?1:0)|(b&2?2:0)|(b&4?4:0)|(b&8?0x01000000:0);
  int yes=1;if((req&1)&&!(a&1))yes=0;if((req&2)&&!(a&2))yes=0;if((req&4)&&(a&2))yes=0;if((req&0x01000000)&&(a&1))yes=0;
  CHECK(mw_font_manager_match(a,req)==yes);n++;
 }
 for(int hint=-5;hint<21;hint++)for(int w=0;w<=15;w++){int h=hint<0?0:hint>15?15:hint;int d=w-h;if(d<0)d=-d;CHECK(mw_font_manager_weight_distance(w,hint)==d);n++;}
 for(int i=-100;i<=100;i++){int a=mw_font_manager_weight(i*.01,0),b=mw_font_manager_weight(i*.01,1);CHECK(a>=0&&a<=15&&b>=a&&b>=9);n++;}
 CHECK(mw_font_manager_weight(0,0)==5&&mw_font_manager_weight(0,1)==9);
 printf("PASS %u face mask, weight matching, and logical weight cases\n",n);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
static int guest(void){
 NSFontManager *m=[NSFontManager sharedFontManager];
 NSFont *r=[m fontWithFamily:@"Helvetica" traits:NSUnboldFontMask|NSUnitalicFontMask weight:5 size:19];
 NSFont *b=[m fontWithFamily:@"Helvetica" traits:NSBoldFontMask weight:9 size:19];
 CHECK(r&&b&&[r.fontName isEqual:@"Helvetica"]&&[b.fontName isEqual:@"Helvetica-Bold"]);
 CHECK(r.pointSize==19&&b.pointSize==19&&[m weightOfFont:r]==5&&[m weightOfFont:b]>=9);
 CHECK([m traitsOfFont:b]&NSBoldFontMask);
 CHECK([[m convertFont:r toHaveTrait:NSBoldFontMask].fontName isEqual:b.fontName]);
 CHECK([[m convertFont:b toNotHaveTrait:NSBoldFontMask].fontName isEqual:r.fontName]);
 CHECK([m convertFont:r toHaveTrait:NSItalicFontMask]==r);
 CHECK(![m fontWithFamily:@"UnknownScionFamily" traits:0 weight:5 size:19]);
 CHECK(![m fontWithFamily:@"Helvetica" traits:NSItalicFontMask weight:5 size:19]);
 NSFont *mono=[m convertFont:b toFamily:@"Menlo"];
 CHECK([mono.fontName isEqual:@"Menlo-Bold"]&&mono.pointSize==19&&([m traitsOfFont:mono]&NSFixedPitchFontMask));
 CHECK([m convertFont:r toFamily:@"UnknownScionFamily"]==r);
 NSArray *bold=[m availableFontNamesWithTraits:NSBoldFontMask],*notBold=[m availableFontNamesWithTraits:NSUnboldFontMask];
 CHECK([bold containsObject:@"Helvetica-Bold"]&&![bold containsObject:@"Helvetica"]&&[notBold containsObject:@"Helvetica"]&&![notBold containsObject:@"Helvetica-Bold"]);
 NSFont *ui=[NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightSemibold];
 NSFont *resized=[m convertFont:ui toSize:26];CHECK(resized.pointSize==26&&resized.weight==ui.weight&&resized.isFixedPitch);
 return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("FONT MANAGER FACE CONVERSION OK");}
#endif
return 0;}
