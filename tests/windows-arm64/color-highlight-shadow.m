#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#c);return 1;}printf("PASS %d: %s\n",__LINE__,#c);}while(0)
static BOOL blend_matches(NSColor *actual,NSColor *a,NSColor *b,CGFloat f){
    if(!actual||!a||!b)return NO;
    CGFloat x[4],y[4],z[4];
    [actual getRed:x green:x+1 blue:x+2 alpha:x+3];
    [a getRed:y green:y+1 blue:y+2 alpha:y+3];
    [b getRed:z green:z+1 blue:z+2 alpha:z+3];
    for(int i=0;i<4;++i)if(fabs(x[i]-(y[i]*(1-f)+z[i]*f))>1e-7)return NO;
    return YES;
}
static int current(void){
    NSColor *base=[NSColor colorWithSRGBRed:.2 green:.4 blue:.6 alpha:.5],*highlight=[NSColor highlightColor],*shadow=[NSColor shadowColor];
    CHECK(blend_matches([base highlightWithLevel:-.25],base,highlight,0));
    CHECK(blend_matches([base highlightWithLevel:.5],base,highlight,.5));
    CHECK(blend_matches([base highlightWithLevel:1.25],base,highlight,1));
    CHECK(blend_matches([base shadowWithLevel:-.25],base,shadow,0));
    CHECK(blend_matches([base shadowWithLevel:.5],base,shadow,.5));
    CHECK(blend_matches([base shadowWithLevel:1.25],base,shadow,1));
    return 0;
}
int main(void){
    @autoreleasepool{
        NSAppearance *light=[NSAppearance appearanceNamed:NSAppearanceNameAqua],*dark=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        CHECK(light&&dark);
        __block int status=1;
        [light performAsCurrentDrawingAppearance:^{status=current();}];
        CHECK(status==0);
        status=1;
        [dark performAsCurrentDrawingAppearance:^{status=current();}];
        CHECK(status==0);
        puts("COLOR HIGHLIGHT SHADOW OK");
        return 0;
    }
}
