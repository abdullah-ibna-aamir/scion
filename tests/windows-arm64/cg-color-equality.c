/* Public CoreGraphics color objects only; no display, profiles or files. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#define CHECK(c) do { if(!(c)){fprintf(stderr,"cg-color-equality:%d: %s\n",__LINE__,#c);return 1;} }while(0)
int main(void) {
    CGColorSpaceRef s1=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef s2=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef p3=CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CGColorSpaceRef gray=CGColorSpaceCreateWithName(kCGColorSpaceGenericGray);
    CGColorSpaceRef linearGray=CGColorSpaceCreateWithName(kCGColorSpaceLinearGray);
    CGColorSpaceRef device1=CGColorSpaceCreateDeviceRGB(),device2=CGColorSpaceCreateDeviceRGB();
    CHECK(s1&&s2&&p3&&gray&&linearGray&&device1&&device2);
    const CGFloat rgba[]={.25,0,.75,.5}, signedZero[]={.25,-0.0,.75,.5};
    CGColorRef a=CGColorCreate(s1,rgba),b=CGColorCreate(s2,signedZero);
    CGColorRef wide=CGColorCreate(p3,rgba), d1=CGColorCreate(device1,rgba),d2=CGColorCreate(device2,rgba);
    CGColorRef g=CGColorCreate(gray,(CGFloat[]){.25,.5}),lg=CGColorCreate(linearGray,(CGFloat[]){.25,.5});
    CGColorRef altered=CGColorCreate(s2,(CGFloat[]){.25,0,.5,.5});
    CHECK(a&&b&&wide&&d1&&d2&&g&&lg&&altered);
    /* The color retains each supplied space; the getter is a borrowed
     * reference valid for the color's lifetime. */
    CGColorSpaceRelease(s1);CGColorSpaceRelease(s2);CGColorSpaceRelease(p3);
    CGColorSpaceRelease(gray);CGColorSpaceRelease(linearGray);
    CGColorSpaceRelease(device1);CGColorSpaceRelease(device2);
    CGColorSpaceRef held=CGColorGetColorSpace(a);CHECK(held);
    CFStringRef name=CGColorSpaceCopyName(held);
    CHECK(name&&CFEqual(name,kCGColorSpaceSRGB));CFRelease(name);
    CHECK(CGColorSpaceGetNumberOfComponents(held)==3);
    CHECK(CGColorEqualToColor(a,a)&&CGColorEqualToColor(a,b)&&CGColorEqualToColor(b,a));
    CHECK(!CGColorEqualToColor(a,wide)&&!CGColorEqualToColor(wide,a));
    CHECK(!CGColorEqualToColor(a,altered)&&!CGColorEqualToColor(a,g));
    CHECK(CGColorEqualToColor(d1,d2)&&!CGColorEqualToColor(a,d1));
    CHECK(!CGColorEqualToColor(g,lg));
    CGColorRef sameAlpha=CGColorCreateCopyWithAlpha(a,.5);
    CGColorRef newAlpha=CGColorCreateCopyWithAlpha(a,.25);
    CHECK(sameAlpha&&newAlpha&&CGColorEqualToColor(a,sameAlpha)&&!CGColorEqualToColor(a,newAlpha));
    CHECK(CGColorGetAlpha(a)==.5&&CGColorGetAlpha(newAlpha)==.25);
    /* Factory/lazy representation, compared against explicitly represented
     * same named colors rather than color-space conversion. */
    CGColorRef srgb=CGColorCreateSRGB(.25,0,.75,.5), grey=CGColorCreateGenericGray(.25,.5);
    CHECK(srgb&&grey&&CGColorEqualToColor(srgb,a)&&CGColorEqualToColor(grey,g));
    CGColorRelease(a);
    CHECK(CGColorEqualToColor(b,sameAlpha)&&!CGColorEqualToColor(b,newAlpha));
    CHECK(CGColorGetColorSpace(sameAlpha)&&CGColorGetNumberOfComponents(sameAlpha)==4);
    CGColorRelease(b);CGColorRelease(wide);CGColorRelease(d1);CGColorRelease(d2);
    CGColorRelease(g);CGColorRelease(lg);CGColorRelease(altered);CGColorRelease(sameAlpha);
    CGColorRelease(newAlpha);CGColorRelease(srgb);CGColorRelease(grey);
    puts("PASS cg-color-equality: numerical components, space identity, alpha and ownership");
    return 0;
}
