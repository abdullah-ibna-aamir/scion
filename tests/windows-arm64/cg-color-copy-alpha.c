/* Pure ordinary color object copy semantics and bounded replacement alpha. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"cg-color-copy-alpha:%d: %s\n",__LINE__,#x); return 1; } } while (0)

static bool components(CGColorRef color,const CGFloat *values,size_t n) {
    if(!color||CGColorGetNumberOfComponents(color)!=n)return false;
    const CGFloat *actual=CGColorGetComponents(color);
    for(size_t i=0;i<n;i++)if(actual[i]!=values[i])return false;
    return true;
}

int main(void) {
    CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
    CHECK(cs);
    const CGFloat extended[]={-.25,1.25,.5,.75};
    CGColorRef original=CGColorCreate(cs,extended);CGColorSpaceRelease(cs);
    CHECK(original && components(original,extended,4));
    CGColorRef copy=CGColorCreateCopy(original);
    CHECK(copy && CGColorEqualToColor(original,copy));
    CGColorRelease(original);
    CHECK(components(copy,extended,4));
    const CGFloat requested[]={-10,0,.125,.625,1,2.5};
    const CGFloat expected[]={0,0,.125,.625,1,1};
    for(size_t i=0;i<sizeof requested/sizeof requested[0];i++) {
        CGColorRef a=CGColorCreateCopyWithAlpha(copy,requested[i]);CHECK(a);
        const CGFloat want[]={extended[0],extended[1],extended[2],expected[i]};
        CHECK(components(a,want,4) && CGColorGetAlpha(a)==expected[i]);
        CFStringRef name=CGColorSpaceCopyName(CGColorGetColorSpace(a));
        CHECK(name&&CFEqual(name,kCGColorSpaceExtendedLinearSRGB));CFRelease(name);
        CHECK(components(copy,extended,4));
        CGColorRelease(a);
    }
    CGColorRelease(copy);
    CGColorRef gray=CGColorCreateGenericGray(.25,.5);CHECK(gray);
    copy=CGColorCreateCopy(gray); CHECK(copy && CGColorEqualToColor(copy,gray));
    CGColorRelease(gray);
    CHECK(components(copy,(CGFloat[]){.25,.5},2));
    CGColorRef low=CGColorCreateCopyWithAlpha(copy,-1),high=CGColorCreateCopyWithAlpha(copy,4);
    CHECK(components(low,(CGFloat[]){.25,0},2));
    CHECK(components(high,(CGFloat[]){.25,1},2));
    CHECK(!CGColorEqualToColor(low,high) && CGColorGetAlpha(copy)==.5);
    CGColorRelease(copy);CGColorRelease(low);CGColorRelease(high);
    CGColorRef black=CGColorGetConstantColor(kCGColorBlack);CHECK(black);
    copy=CGColorCreateCopy(black);CHECK(copy&&CGColorEqualToColor(black,copy));CGColorRelease(copy);
    CHECK(CGColorGetAlpha(black)==1);
    puts("PASS cg-color-copy-alpha: immutable ownership, gray/RGB alpha limits, preserved represented space");
    return 0;
}
