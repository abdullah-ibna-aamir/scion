/* Synthetic model metadata; not a gamut-conversion test. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"cg-image-rendering-intent:%d: %s\n",__LINE__,#x);return 1;}}while(0)
int main(void){
    const uint8_t pixels[16]={11,22,33,255,44,55,66,255,77,88,99,255,111,122,133,255};
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB(),alternate=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef gray=CGColorSpaceCreateDeviceGray();
    CGDataProviderRef p=CGDataProviderCreateWithData(NULL,pixels,sizeof pixels,NULL);
    CHECK(rgb&&alternate&&gray&&p);
    const CGColorRenderingIntent intents[]={kCGRenderingIntentDefault,kCGRenderingIntentAbsoluteColorimetric,
        kCGRenderingIntentRelativeColorimetric,kCGRenderingIntentPerceptual,kCGRenderingIntentSaturation};
    for(size_t n=0;n<sizeof intents/sizeof intents[0];n++){
        CGColorRenderingIntent intent=intents[n];CHECK((int)intent==(int)n);
        CGImageRef original=CGImageCreate(2,2,8,32,8,rgb,kCGImageAlphaPremultipliedLast,p,NULL,false,intent);
        CHECK(original&&CGImageGetRenderingIntent(original)==intent);
        CGImageRef copy=CGImageCreateCopy(original);
        CGImageRef crop=CGImageCreateWithImageInRect(original,CGRectMake(1,0,1,2));
        CHECK(copy&&crop&&CGImageGetRenderingIntent(copy)==intent&&CGImageGetRenderingIntent(crop)==intent);
        CGImageRef relabeled=CGImageCreateCopyWithColorSpace(crop,alternate);
        CHECK(relabeled&&!CGImageCreateCopyWithColorSpace(crop,gray));
        CGImageRelease(original);CGImageRelease(crop);CGImageRelease(copy);
        CHECK(CGImageGetRenderingIntent(relabeled)==intent&&!CGImageGetShouldInterpolate(relabeled));
        CHECK(CGImageGetWidth(relabeled)==1&&CGImageGetHeight(relabeled)==2);
        CGImageRelease(relabeled);
    }
    CGImageRef mask=CGImageMaskCreate(2,1,8,8,2,p,NULL,false);
    CHECK(mask&&CGImageIsMask(mask)&&CGImageGetRenderingIntent(mask)==kCGRenderingIntentDefault);
    CGImageRef maskcopy=CGImageCreateCopy(mask);CHECK(maskcopy);
    CGImageRelease(mask);CHECK(CGImageGetRenderingIntent(maskcopy)==kCGRenderingIntentDefault);
    CGImageRelease(maskcopy);CGDataProviderRelease(p);
    CGColorSpaceRelease(gray);CGColorSpaceRelease(alternate);CGColorSpaceRelease(rgb);
    puts("PASS cg-image-rendering-intent: explicit intents, cropped/copied/relabelled images, mask default");
    return 0;
}
