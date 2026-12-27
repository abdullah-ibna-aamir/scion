/* Ordinary push-button image/title placement and measurement. */
#pragma once
#include <math.h>
typedef struct { double w,h; } MWButtonSize;
typedef struct { double x,y,w,h; } MWButtonRect;
typedef struct { MWButtonRect image,title; } MWButtonContents;
enum { MWButtonNoImage,MWButtonImageOnly,MWButtonImageLeft,MWButtonImageRight,
       MWButtonImageBelow,MWButtonImageAbove,MWButtonImageOverlaps,
       MWButtonImageLeading,MWButtonImageTrailing };
static inline MWButtonSize mw_button_nonempty(MWButtonSize s) {
    return s.w>0&&s.h>0&&isfinite(s.w)&&isfinite(s.h)?s:(MWButtonSize){0,0};
}
static inline unsigned mw_button_position(unsigned p,int rtl) {
    if(p==MWButtonImageLeading)return rtl?MWButtonImageRight:MWButtonImageLeft;
    if(p==MWButtonImageTrailing)return rtl?MWButtonImageLeft:MWButtonImageRight;
    return p<=MWButtonImageOverlaps?p:MWButtonNoImage;
}
static inline MWButtonSize mw_button_natural(MWButtonSize image,MWButtonSize title,unsigned position,double gap) {
    unsigned p=mw_button_position(position,0);
    image=mw_button_nonempty(image);title=mw_button_nonempty(title);
    if(p==MWButtonNoImage)image=(MWButtonSize){0,0};
    if(p==MWButtonImageOnly)title=(MWButtonSize){0,0};
    if(!image.w)return title;
    if(!title.w)return image;
    if(p==MWButtonImageOverlaps)return (MWButtonSize){fmax(image.w,title.w),fmax(image.h,title.h)};
    if(p==MWButtonImageBelow||p==MWButtonImageAbove)
        return (MWButtonSize){fmax(image.w,title.w),image.h+fmax(0,gap)+title.h};
    return (MWButtonSize){image.w+fmax(0,gap)+title.w,fmax(image.h,title.h)};
}
/* A bordered button consumes one point on each side for its bezel, in
 * addition to the content padding. The intrinsic and drawing paths share
 * the content padding so sizeToFit leaves room for the complete content. */
static inline double mw_button_horizontal_padding(int titleShown,int imageShown,int bordered) {
    return titleShown?12:(!bordered&&imageShown?2:5);
}
static inline double mw_button_fitting_width(MWButtonSize natural,int titleShown,int imageShown,int bordered) {
    return ceil(natural.w)+2*(mw_button_horizontal_padding(titleShown,imageShown,bordered)+(bordered?1:0));
}
static inline MWButtonRect mw_button_inset(MWButtonRect r,double x,double y) {
    double w=fmax(0,r.w),h=fmax(0,r.h);
    x=fmin(w/2,fmax(0,x)); y=fmin(h/2,fmax(0,y));
    return (MWButtonRect){r.x+x,r.y+y,w-2*x,h-2*y};
}
static inline MWButtonRect mw_button_center(MWButtonRect b,MWButtonSize s) {
    return (MWButtonRect){b.x+(b.w-s.w)/2,b.y+(b.h-s.h)/2,s.w,s.h};
}
static inline MWButtonSize mw_button_clip_title(MWButtonSize s,MWButtonRect b) {
    return mw_button_nonempty((MWButtonSize){fmin(s.w,b.w),fmin(s.h,b.h)});
}
static inline MWButtonContents mw_button_place(MWButtonRect bounds,MWButtonSize image,MWButtonSize title,
                                                unsigned position,double gap,int hug,int flipped,int rtl) {
    MWButtonContents out={0};
    if(!(bounds.w>0&&bounds.h>0&&isfinite(bounds.w)&&isfinite(bounds.h)))return out;
    unsigned p=mw_button_position(position,rtl);
    image=mw_button_nonempty(image);title=mw_button_nonempty(title);
    if(p==MWButtonNoImage)image=(MWButtonSize){0,0};
    if(p==MWButtonImageOnly)title=(MWButtonSize){0,0};
    if(image.w) {
        double scale=fmin(1,fmin(bounds.w/image.w,bounds.h/image.h));
        image=mw_button_nonempty((MWButtonSize){image.w*scale,image.h*scale});
    }
    title=mw_button_clip_title(title,bounds);
    if(!image.w){out.title=mw_button_center(bounds,title);return out;}
    if(!title.w){out.image=mw_button_center(bounds,image);return out;}
    if(p==MWButtonImageOverlaps){out.image=mw_button_center(bounds,image);out.title=mw_button_center(bounds,title);return out;}
    int vertical=p==MWButtonImageAbove||p==MWButtonImageBelow;
    gap=fmax(0,gap);
    double available=vertical?bounds.h:bounds.w;
    double im=vertical?image.h:image.w,tm=vertical?title.h:title.w;
    gap=fmin(gap,fmax(0,available-im));
    tm=fmin(tm,fmax(0,available-im-gap));
    if(tm<=0){out.image=mw_button_center(bounds,image);return out;}
    if(vertical)title.h=tm;else title.w=tm;
    double span=im+gap+tm;
    double lead=vertical?bounds.y:bounds.x;
    if(hug){lead+=(available-span)/2;available=span;}
    int imageFirst=vertical?((p==MWButtonImageAbove)==!!flipped):(p==MWButtonImageLeft);
    double imageAt=imageFirst?lead:lead+available-im;
    double textStart=imageFirst?imageAt+im+gap:lead;
    double textSpan=available-im-gap;
    double textAt=textStart+(textSpan-tm)/2;
    out.image=mw_button_center(bounds,image);out.title=mw_button_center(bounds,title);
    if(vertical){out.image.y=imageAt;out.title.y=textAt;}else{out.image.x=imageAt;out.title.x=textAt;}
    return out;
}
