/* Host-runnable scalar tests exercise the very same implementation as NSView.
 * The Objective-C companion separately checks dispatch, hierarchy and hit tests. */
#include "../../src/appkit/view_axis.h"
#include <stdio.h>
#define EXPECT(n, val, exp) do { double got_=(val), expected_=(exp); \
    if (!isfinite(got_) || fabs(got_-expected_) > 1e-9) { \
        fprintf(stderr,"%s: expected %.12g got %.12g\n",n,expected_,got_); return 1; } \
    puts("PASS: " n); } while(0)
int main(void) {
    MWViewAxis x=mw_view_axis(3,60,10,120,0,1), y=mw_view_axis(7,160,20,80,1,1);
    EXPECT("translated and scaled x", mw_view_axis_out(x,13),30);
    EXPECT("translated, flipped and scaled y", mw_view_axis_out(y,27),90);
    EXPECT("x inverse", mw_view_axis_in(x,30),13);
    EXPECT("y inverse", mw_view_axis_in(y,90),27);
    EXPECT("minimum flipped bound reaches maximum frame", mw_view_axis_out(y,7),100);
    EXPECT("maximum flipped bound reaches minimum frame", mw_view_axis_out(y,167),20);
    EXPECT("absolute width", mw_view_axis_length_out(x,-4),8);
    EXPECT("absolute flipped height", mw_view_axis_length_in(y,-3),6);
    MWViewAxis leaf=mw_view_axis(0,40,27,40,1,1);
    EXPECT("nested opposite flips", mw_view_axis_out(y,mw_view_axis_out(leaf,5)),72.5);
    EXPECT("nested inverse", mw_view_axis_in(leaf,mw_view_axis_in(y,72.5)),5);
    MWViewAxis collapsed=mw_view_axis(10,5,40,0,1,1);
    EXPECT("zero frame projects to one point", mw_view_axis_out(collapsed,83),40);
    EXPECT("zero frame inverse stays finite", mw_view_axis_in(collapsed,40),10);
    EXPECT("zero frame has no drawable length", mw_view_axis_length_out(collapsed,10),0);
    EXPECT("zero frame inverse length is finite", mw_view_axis_length_in(collapsed,10),0);
    MWViewAxis invalid=mw_view_axis(3,0,5,7,0,0);
    EXPECT("zero bounds follows compositor fallback", mw_view_axis_out(invalid,9),11);
    MWViewAxis huge=mw_view_axis(1e18,32,-1e18,64,1,1);
    EXPECT("length independent of very large origins", mw_view_axis_length_out(huge,.125),.25);
    puts("VIEW AXIS REFERENCE OK"); return 0;
}
