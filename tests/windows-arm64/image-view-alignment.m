/* Host runs the exact geometry helper used by NSImageView's drawRect.
 * Guest additionally checks the public alignment property on a detached view. */
#include <stdio.h>
#include <math.h>
#include "../../src/appkit/image_view_layout.h"
#ifdef __OBJC__
#import <AppKit/AppKit.h>
#endif
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while(0)
static int near(double a,double b) { return fabs(a-b)<1e-9; }
static int rectEqual(MWImageViewRect a, MWImageViewRect b) {
    return near(a.x,b.x)&&near(a.y,b.y)&&near(a.w,b.w)&&near(a.h,b.h);
}
typedef struct { MWImageViewRect b; double iw,ih; double expected[4][2]; } Sample;
static int placement(void) {
    /* Independent tabulated output sizes for the public order of scaling modes:
     * proportionally down, stretch, unchanged, proportionally up/down. */
    const Sample samples[]={
        {{10,20,100,80},40,20,{{40,20},{100,80},{40,20},{100,50}}},
        {{10,20,100,80},160,120,{{100,75},{100,80},{160,120},{100,75}}},
        {{10,20,100,80},20,40,{{20,40},{100,80},{20,40},{40,80}}},
        {{-3.5,7.25,12.5,8.5},2.5,1.25,{{2.5,1.25},{12.5,8.5},{2.5,1.25},{12.5,6.25}}},
        {{10,20,100,80},0,20,{{100,80},{100,80},{100,80},{100,80}}},
    };
    /* Fractions from the left/top edge, indexed by public NSImageAlignment. */
    const double left[]={.5,.5,0,1,0,.5,0,1,1};
    const double top[]={.5,0,0,0,.5,1,1,1,.5};
    unsigned checks=0;
    for(unsigned n=0;n<sizeof samples/sizeof samples[0];n++)
    for(unsigned scale=0;scale<4;scale++)
    for(unsigned align=0;align<9;align++)
    for(int flip=0;flip<2;flip++) {
        const Sample *s=&samples[n]; double w=s->expected[scale][0],h=s->expected[scale][1];
        MWImageViewRect expect={s->b.x+(s->b.w-w)*left[align],
            s->b.y+(s->b.h-h)*(flip?top[align]:1-top[align]),w,h};
        MWImageViewRect got=mw_image_view_layout(s->b,s->iw,s->ih,scale,align,flip);
        if(!rectEqual(got,expect)) {
            printf("FAIL sample=%u scale=%u align=%u flipped=%d\n",n,scale,align,flip);
            return 1;
        }
        checks++;
    }
    const MWImageViewRect empty={0,0,0,0};
    CHECK(rectEqual(mw_image_view_layout((MWImageViewRect){0,0,0,20},10,10,0,0,0),empty)); checks++;
    CHECK(rectEqual(mw_image_view_layout((MWImageViewRect){0,0,20,0},10,10,3,2,1),empty)); checks++;
    CHECK(rectEqual(mw_image_view_layout((MWImageViewRect){0,0,-2,20},10,10,2,5,0),empty)); checks++;
    CHECK(rectEqual(mw_image_view_layout((MWImageViewRect){0,0,NAN,20},10,10,0,0,0),empty)); checks++;
    printf("PASS %u image placement cases\n",checks);
    return 0;
}
#ifdef __OBJC__
static int viewProperty(void) {
    NSImageView *view=[[NSImageView alloc] initWithFrame:NSMakeRect(10,20,100,80)];
    CHECK(view.imageAlignment==NSImageAlignCenter && view.imageScaling==NSImageScaleProportionallyDown);
    view.imageScaling=NSImageScaleNone;
    for(unsigned a=0;a<9;a++) {
        view.needsDisplay=NO;
        view.imageAlignment=(NSImageAlignment)a;
        CHECK((unsigned)view.imageAlignment==a && view.needsDisplay && view.imageScaling==NSImageScaleNone);
    }
    CHECK(NSEqualRects(view.frame,NSMakeRect(10,20,100,80)));
    [view release];
    puts("PASS detached image-alignment property, display invalidation and unaffected scaling/frame");
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(placement() || viewProperty())return 1; puts("IMAGE VIEW ALIGNMENT OK"); }
#else
    if(placement())return 1;
    puts("IMAGE VIEW ALIGNMENT HOST OK");
#endif
    return 0;
}
