/* Portable layout arithmetic and detached public push-button model. */
#include <stdio.h>
#include <math.h>
#include "../../src/appkit/button_content_layout.h"
#define CHECK(name,expr) do { if(!(expr)){fprintf(stderr,"FAIL: %s\n",name);return 1;} puts("PASS: " name); } while(0)
static int near(double a,double b){return fabs(a-b)<1e-8;}
static int rect(MWButtonRect b,double x,double y,double w,double h) {return near(b.x,x)&&near(b.y,y)&&near(b.w,w)&&near(b.h,h);}
static int contained(MWButtonRect parent,MWButtonRect child) {
    return child.w==0||child.h==0||
        (child.x>=parent.x-1e-8&&child.y>=parent.y-1e-8&&child.x+child.w<=parent.x+parent.w+1e-8&&child.y+child.h<=parent.y+parent.h+1e-8);
}
static int geometry(void) {
    MWButtonRect b={10,20,100,50}; MWButtonSize img={20,10},title={30,12};
    MWButtonContents p;
    p=mw_button_place(b,img,title,MWButtonNoImage,4,1,0,0);
    CHECK("no-image hides image and centers title",p.image.w==0&&rect(p.title,45,39,30,12));
    p=mw_button_place(b,img,title,MWButtonImageOnly,4,1,0,0);
    CHECK("image-only centers image and hides title",p.title.w==0&&rect(p.image,50,40,20,10));
    p=mw_button_place(b,img,title,MWButtonImageLeft,4,1,0,0);
    CHECK("left hugging placement",rect(p.image,33,40,20,10)&&rect(p.title,57,39,30,12));
    p=mw_button_place(b,img,title,MWButtonImageRight,4,1,0,0);
    CHECK("right hugging placement",rect(p.image,67,40,20,10)&&rect(p.title,33,39,30,12));
    p=mw_button_place(b,img,title,MWButtonImageLeft,4,0,0,0);
    CHECK("nonhugging left edge and title in remaining space",rect(p.image,10,40,20,10)&&rect(p.title,57,39,30,12));
    p=mw_button_place(b,img,title,MWButtonImageRight,4,0,0,0);
    CHECK("nonhugging right edge and title in remaining space",rect(p.image,90,40,20,10)&&rect(p.title,33,39,30,12));
    p=mw_button_place(b,img,title,MWButtonImageAbove,4,1,0,0);
    CHECK("above in conventional coordinates",rect(p.image,50,48,20,10)&&rect(p.title,45,32,30,12));
    p=mw_button_place(b,img,title,MWButtonImageBelow,4,1,0,0);
    CHECK("below in conventional coordinates",rect(p.image,50,32,20,10)&&rect(p.title,45,46,30,12));
    p=mw_button_place(b,img,title,MWButtonImageAbove,4,1,1,0);
    CHECK("above honors flipped coordinates",rect(p.image,50,32,20,10)&&rect(p.title,45,46,30,12));
    p=mw_button_place(b,img,title,MWButtonImageOverlaps,4,1,0,0);
    CHECK("overlap centers both content items",rect(p.image,50,40,20,10)&&rect(p.title,45,39,30,12));
    p=mw_button_place(b,img,title,MWButtonImageLeading,4,1,0,1);
    CHECK("leading honors RTL",rect(p.image,67,40,20,10)&&rect(p.title,33,39,30,12));
    p=mw_button_place(b,img,title,MWButtonImageTrailing,4,1,0,1);
    CHECK("trailing honors RTL",rect(p.image,33,40,20,10)&&rect(p.title,57,39,30,12));
    MWButtonSize n=mw_button_natural(img,title,MWButtonImageAbove,4);
    CHECK("vertical ideal size stacks content",near(n.w,30)&&near(n.h,26));
    n=mw_button_natural(img,title,MWButtonImageRight,4);
    CHECK("horizontal ideal size sums content",near(n.w,54)&&near(n.h,12));
    n=mw_button_natural(img,title,MWButtonImageOverlaps,4);
    CHECK("overlap ideal size is max dimensions",near(n.w,30)&&near(n.h,12));
    /* Same intrinsic-width and inner-padding helpers as the real button.
       Include its actual 1pt horizontal bezel inset before drawing. */
    MWButtonSize horizontal=mw_button_natural(img,title,MWButtonImageLeft,4);
    double width=mw_button_fitting_width(horizontal,1,1,1);
    MWButtonRect fitted=mw_button_inset((MWButtonRect){1,0,width-2,horizontal.h+4},
                                      mw_button_horizontal_padding(1,1,1),2);
    p=mw_button_place(fitted,img,title,MWButtonImageLeft,4,0,0,0);
    CHECK("bordered image-title exact fit retains both natural content sizes",
          near(fitted.w,horizontal.w)&&rect(p.image,13,3,20,10)&&rect(p.title,37,2,30,12));
    width=mw_button_fitting_width(img,0,1,1);
    fitted=mw_button_inset((MWButtonRect){1,0,width-2,img.h+4},mw_button_horizontal_padding(0,1,1),2);
    p=mw_button_place(fitted,img,title,MWButtonImageOnly,4,0,0,0);
    CHECK("bordered image-only exact fit does not shrink image",near(fitted.w,img.w)&&rect(p.image,6,2,20,10));
    unsigned cases=0;
    for(unsigned mode=0;mode<=8;mode++)for(int hug=0;hug<2;hug++)for(int flip=0;flip<2;flip++)for(int rtl=0;rtl<2;rtl++)
        for(int w=1;w<=120;w+=7)for(int h=1;h<=50;h+=5){
            MWButtonRect small={-13,8,w,h};p=mw_button_place(small,img,title,mode,4,hug,flip,rtl);
            if(!contained(small,p.image)||!contained(small,p.title)||p.image.w<0||p.image.h<0||p.title.w<0||p.title.h<0||
                (p.image.w>0&&!near(p.image.w/p.image.h,img.w/img.h))||
                (mode==MWButtonNoImage&&p.image.w!=0)||(mode==MWButtonImageOnly&&p.title.w!=0)){
                fprintf(stderr,"FAIL bounded placement, mode %u size %d x %d\n",mode,w,h);return 1;
            }cases++;
        }
    printf("PASS %u bounded placement combinations\n",cases);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
static int guest(void) {
    NSImage *i=[[NSImage alloc] initWithSize:NSMakeSize(20,28)];
    NSButton *b=[NSButton buttonWithTitle:@"Example" image:i target:nil action:NULL];
    CHECK("image-title factory shows image",b.image==i&&b.imagePosition!=NSNoImage&&b.imagePosition!=NSImageOnly);
    CHECK("imageHugsTitle defaults false",!b.imageHugsTitle);
    b.imagePosition=NSNoImage;NSSize title=b.intrinsicContentSize;
    NSButton *plain=[NSButton buttonWithTitle:@"Example" target:nil action:NULL];
    CHECK("NSNoImage excludes attached image from intrinsic size",NSEqualSizes(title,plain.intrinsicContentSize));
    b.imagePosition=NSImageLeft;NSSize left=b.intrinsicContentSize;
    CHECK("horizontal button requires width for visible image",left.width>title.width);
    b.imagePosition=NSImageRight;CHECK("right and left intrinsic dimensions agree",NSEqualSizes(b.intrinsicContentSize,left));
    b.imagePosition=NSImageLeading;CHECK("leading and left share intrinsic dimensions",NSEqualSizes(b.intrinsicContentSize,left));
    b.imagePosition=NSImageTrailing;CHECK("trailing and right share intrinsic dimensions",NSEqualSizes(b.intrinsicContentSize,left));
    b.imagePosition=NSImageAbove;NSSize above=b.intrinsicContentSize;
    CHECK("above uses greater height and smaller width",above.height>left.height&&above.width<left.width);
    b.imagePosition=NSImageBelow;CHECK("below and above share natural size",NSEqualSizes(b.intrinsicContentSize,above));
    b.imagePosition=NSImageOverlaps;CHECK("overlap needs less height than vertical stacking",b.intrinsicContentSize.height<above.height&&b.intrinsicContentSize.width<left.width);
    b.imagePosition=NSImageOnly;NSSize only=b.intrinsicContentSize;
    CHECK("bordered image-only fit reserves bezel and content padding",b.isBordered&&near(only.width,20+12)&&only.height>=32);
    b.title=@"A drastically longer title";
    CHECK("image-only intrinsic size ignores stored title",NSEqualSizes(b.intrinsicContentSize,only));
    [b sizeToFit];CHECK("sizeToFit uses selected position's natural size",NSEqualSizes(b.frame.size,only));
    NSButton *icon=[NSButton buttonWithImage:i target:nil action:NULL];
    CHECK("image-only factory chooses image-only mode",icon.image==i&&icon.imagePosition==NSImageOnly);
    b.imageHugsTitle=YES;CHECK("style property retains explicit hug setting",b.imageHugsTitle);
    [i release];return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool{if(geometry()||guest())return 1;puts("BUTTON CONTENT POSITION OK");}
#else
    if(geometry())return 1;
    puts("BUTTON CONTENT POSITION HOST OK");
#endif
    return 0;
}
