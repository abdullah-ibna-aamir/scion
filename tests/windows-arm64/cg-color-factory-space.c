/* Ordinary in-memory CoreGraphics colors. No display, device profile,
 * transform, gamut conversion or external file. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

#define CHECK(c) do{if(!(c)){fprintf(stderr,"cg-color-factory-space:%d: %s\n",__LINE__,#c);return 1;}}while(0)
static bool hasName(CGColorRef c, CFStringRef expected, size_t components) {
    if(!c)return false;
    CGColorSpaceRef space=CGColorGetColorSpace(c);
    if(!space || CGColorSpaceGetNumberOfComponents(space)!=components)return false;
    CFStringRef name=CGColorSpaceCopyName(space);
    bool equal=name&&CFEqual(name,expected);
    if(name)CFRelease(name);
    return equal;
}
static bool samples(CGColorRef c,const CGFloat *v,size_t n) {
    if(!c || CGColorGetNumberOfComponents(c)!=n)return false;
    const CGFloat *values=CGColorGetComponents(c);
    for(size_t i=0;i<n;i++)if(values[i]!=v[i])return false;
    return true;
}
int main(void) {
    const CGFloat rgba[]={.25,.5,.75,.375}, ga[]={.5,.375};
    CGColorRef generic=CGColorCreateGenericRGB(rgba[0],rgba[1],rgba[2],rgba[3]);
    CGColorRef srgb=CGColorCreateSRGB(rgba[0],rgba[1],rgba[2],rgba[3]);
    CGColorRef gray=CGColorCreateGenericGray(ga[0],ga[1]);
    CHECK(generic&&srgb&&gray);
    CHECK(hasName(generic,kCGColorSpaceGenericRGB,3)&&hasName(srgb,kCGColorSpaceSRGB,3));
    CHECK(hasName(gray,kCGColorSpaceGenericGray,1));
    CHECK(samples(generic,rgba,4)&&samples(srgb,rgba,4)&&samples(gray,ga,2));
    CHECK(!CGColorEqualToColor(generic,srgb)); /* same numbers, different named spaces */
    CGColorSpaceRef gspace=CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB);
    CGColorSpaceRef sspace=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef wspace=CGColorSpaceCreateWithName(kCGColorSpaceGenericGray);
    CGColorSpaceRef pspace=CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CGColorSpaceRef lspace=CGColorSpaceCreateWithName(kCGColorSpaceLinearGray);
    CGColorRef gexplicit=CGColorCreate(gspace,rgba), sexplicit=CGColorCreate(sspace,rgba),
        wexplicit=CGColorCreate(wspace,ga), pexplicit=CGColorCreate(pspace,rgba), lexplicit=CGColorCreate(lspace,ga);
    CHECK(gexplicit&&sexplicit&&wexplicit&&pexplicit&&lexplicit);
    CGColorSpaceRelease(gspace);CGColorSpaceRelease(sspace);CGColorSpaceRelease(wspace);
    CGColorSpaceRelease(pspace);CGColorSpaceRelease(lspace);
    CHECK(CGColorEqualToColor(generic,gexplicit)&&CGColorEqualToColor(srgb,sexplicit)&&CGColorEqualToColor(gray,wexplicit));
    CHECK(!CGColorEqualToColor(generic,sexplicit)&&!CGColorEqualToColor(generic,pexplicit));
    CHECK(hasName(pexplicit,kCGColorSpaceDisplayP3,3)&&hasName(lexplicit,kCGColorSpaceLinearGray,1));
    CHECK(!CGColorEqualToColor(gray,lexplicit));
    /* Alpha copies must retain the nominal space after originals are
     * released. The numerical colors are not converted. */
    CGColorRef gc=CGColorCreateCopyWithAlpha(generic,.875),sc=CGColorCreateCopyWithAlpha(srgb,.875),
               wc=CGColorCreateCopyWithAlpha(gray,.875);
    CHECK(gc&&sc&&wc);
    CGColorRelease(generic);CGColorRelease(srgb);CGColorRelease(gray);
    CHECK(hasName(gc,kCGColorSpaceGenericRGB,3)&&hasName(sc,kCGColorSpaceSRGB,3)&&hasName(wc,kCGColorSpaceGenericGray,1));
    CHECK(samples(gc,(CGFloat[]){.25,.5,.75,.875},4)&&samples(sc,(CGFloat[]){.25,.5,.75,.875},4));
    CHECK(samples(wc,(CGFloat[]){.5,.875},2)&&!CGColorEqualToColor(gc,sc));
    CHECK(!CGColorEqualToColor(gc,gexplicit)&&CGColorGetAlpha(gexplicit)==.375);
    /* Constant gray colors use the same generic-gray identity. They
     * are borrowed constants, so release only the test-created colors. */
    CGColorRef black=CGColorGetConstantColor(kCGColorBlack),white=CGColorGetConstantColor(kCGColorWhite),clear=CGColorGetConstantColor(kCGColorClear);
    CGColorRef b=CGColorCreateGenericGray(0,1),w=CGColorCreateGenericGray(1,1),z=CGColorCreateGenericGray(0,0);
    CHECK(hasName(black,kCGColorSpaceGenericGray,1)&&hasName(white,kCGColorSpaceGenericGray,1)&&hasName(clear,kCGColorSpaceGenericGray,1));
    CHECK(CGColorEqualToColor(black,b)&&CGColorEqualToColor(white,w)&&CGColorEqualToColor(clear,z));
    CHECK(!CGColorEqualToColor(black,clear)&&!CGColorEqualToColor(black,white));
    CGColorRelease(b);CGColorRelease(w);CGColorRelease(z);
    CGColorRelease(gexplicit);CGColorRelease(sexplicit);CGColorRelease(wexplicit);
    CGColorRelease(pexplicit);CGColorRelease(lexplicit);CGColorRelease(gc);CGColorRelease(sc);CGColorRelease(wc);
    puts("PASS cg-color-factory-space: correct factory names, equality and retained alpha-copy spaces");
    return 0;
}
