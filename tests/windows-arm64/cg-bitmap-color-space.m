/* Ordinary synthetic CoreGraphics bitmap metadata and copy semantics.
 * All pixel data is from these local arrays. No windows, screen reads,
 * user files, real application, device configuration, or GPU operations. */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"BITMAP COLOR SPACE FAIL %d: %s\n",__LINE__,#__VA_ARGS__); return NO; } } while (0)
static BOOL named(CGColorSpaceRef cs, CFStringRef name, size_t components) {
    if (!cs || CGColorSpaceGetNumberOfComponents(cs) != components) return NO;
    CFStringRef actual = CGColorSpaceCopyName(cs);
    BOOL result = actual && [(NSString *)actual isEqual:(NSString *)name];
    if (actual) CFRelease(actual);
    return result;
}
static BOOL provider_bytes(CGImageRef image, const uint8_t *expect, size_t size) {
    NSData *data = (NSData *)CGDataProviderCopyData(CGImageGetDataProvider(image));
    BOOL ok = data && data.length == size && !memcmp(data.bytes, expect, size);
    if (data) CFRelease((CFTypeRef)data);
    return ok;
}
static BOOL rgb_snapshot_and_crop(void) {
    // BGRA, two rows of three opaque pixels with four bytes of row padding.
    const uint8_t original[32] = {
        0,0,255,255, 0,255,0,255, 255,0,0,255, 13,17,19,23,
        0,255,255,255, 255,0,255,255, 255,255,0,255, 29,31,33,35
    };
    uint8_t pixels[sizeof original]; memcpy(pixels, original, sizeof original);
    CGBitmapInfo info = kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little;
    CGColorSpaceRef sourceSpace=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CHECK(sourceSpace);
    CGContextRef context=CGBitmapContextCreate(pixels,3,2,8,16,sourceSpace,info);
    CHECK(context);
    CGColorSpaceRelease(sourceSpace); // context owns its independently retained space
    CHECK(named(CGBitmapContextGetColorSpace(context),kCGColorSpaceSRGB,3));
    CHECK(CGBitmapContextGetAlphaInfo(context)==kCGImageAlphaPremultipliedFirst);
    CHECK(CGBitmapContextGetBitmapInfo(context)==info && CGBitmapContextGetWidth(context)==3 && CGBitmapContextGetHeight(context)==2);
    CHECK(CGBitmapContextGetBytesPerRow(context)==16 && CGBitmapContextGetBitsPerPixel(context)==32 && CGBitmapContextGetBitsPerComponent(context)==8);
    CGContextSaveGState(context); CGContextRestoreGState(context);
    CHECK(named(CGBitmapContextGetColorSpace(context),kCGColorSpaceSRGB,3));
    CGImageRef snapshot=CGBitmapContextCreateImage(context);
    CHECK(snapshot && named(CGImageGetColorSpace(snapshot),kCGColorSpaceSRGB,3));
    CHECK(CGImageGetAlphaInfo(snapshot)==kCGImageAlphaPremultipliedFirst && CGImageGetBitmapInfo(snapshot)==info);
    CHECK(CGImageGetBytesPerRow(snapshot)==16 && CGImageGetBitsPerPixel(snapshot)==32 && provider_bytes(snapshot,original,sizeof original));
    memset(pixels,0,sizeof pixels);
    CGContextRelease(context);
    CHECK(named(CGImageGetColorSpace(snapshot),kCGColorSpaceSRGB,3) && provider_bytes(snapshot,original,sizeof original));
    puts("CG BITMAP SNAPSHOT OK: named RGB ownership, alpha/layout and immutable padded samples");

    CGColorSpaceRef replacement=CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CHECK(replacement);
    CGImageRef recolored=CGImageCreateCopyWithColorSpace(snapshot,replacement);
    CHECK(recolored && named(CGImageGetColorSpace(recolored),kCGColorSpaceDisplayP3,3));
    CHECK(named(CGImageGetColorSpace(snapshot),kCGColorSpaceSRGB,3) && provider_bytes(recolored,original,sizeof original));
    CHECK(CGImageGetWidth(recolored)==3 && CGImageGetHeight(recolored)==2 && CGImageGetBytesPerRow(recolored)==16 && CGImageGetBitsPerComponent(recolored)==8 && CGImageGetBitmapInfo(recolored)==info);
    CGColorSpaceRef incompatible=CGColorSpaceCreateDeviceGray();
    CHECK(incompatible && !CGImageCreateCopyWithColorSpace(snapshot,incompatible));
    CGColorSpaceRelease(incompatible);
    CGImageRef crop=CGImageCreateWithImageInRect(snapshot,CGRectMake(1,0,1,2));
    CHECK(crop && CGImageGetWidth(crop)==1 && CGImageGetHeight(crop)==2);
    CGImageRef cropCopy=CGImageCreateCopyWithColorSpace(crop,replacement);
    CHECK(cropCopy && named(CGImageGetColorSpace(cropCopy),kCGColorSpaceDisplayP3,3));
    CHECK(CGImageGetWidth(cropCopy)==1 && CGImageGetHeight(cropCopy)==2 && CGImageGetBytesPerRow(cropCopy)==16);
    CGImageRelease(crop); CGImageRelease(snapshot); CGColorSpaceRelease(replacement);
    CHECK(named(CGImageGetColorSpace(recolored),kCGColorSpaceDisplayP3,3) && provider_bytes(recolored,original,sizeof original));
    CGImageRelease(recolored);
    // Draw the copied crop into the same declared color space (no claim of
    // gamut conversion). Correct crop offset and padded stride must survive
    // releasing the original image and caller's replacement space.
    uint8_t dest[16]={0,0,0,0, 0x5a,0x5a,0x5a,0x5a, 0,0,0,0, 0x5a,0x5a,0x5a,0x5a};
    CGContextRef output=CGBitmapContextCreate(dest,1,2,8,8,CGImageGetColorSpace(cropCopy),info);
    CHECK(output);
    CGContextSetInterpolationQuality(output,kCGInterpolationNone);
    CGContextDrawImage(output,CGRectMake(0,0,1,2),cropCopy);
    CHECK(!memcmp(dest,original+4,4) && !memcmp(dest+8,original+20,4));
    CHECK(dest[4]==0x5a && dest[5]==0x5a && dest[6]==0x5a && dest[7]==0x5a &&
          dest[12]==0x5a && dest[13]==0x5a && dest[14]==0x5a && dest[15]==0x5a);
    CGImageRelease(cropCopy);
    CHECK(named(CGBitmapContextGetColorSpace(output),kCGColorSpaceDisplayP3,3));
    CGContextRelease(output);
    puts("CG BITMAP COPY CROP OK: sample preservation, component rejection, retained space/provider, actual crop drawing");
    return YES;
}
static BOOL gray_and_alpha(void) {
    const uint8_t graySamples[8]={33,99,0x42,0x42,66,132,0x42,0x42};
    uint8_t data[8];memcpy(data,graySamples,sizeof data);
    CGColorSpaceRef graySpace=CGColorSpaceCreateWithName(kCGColorSpaceGenericGray);
    CHECK(graySpace);
    CGContextRef gray=CGBitmapContextCreate(data,2,2,8,4,graySpace,kCGImageAlphaNone);
    CHECK(gray);
    CGColorSpaceRelease(graySpace);
    CHECK(named(CGBitmapContextGetColorSpace(gray),kCGColorSpaceGenericGray,1) && CGBitmapContextGetAlphaInfo(gray)==kCGImageAlphaNone);
    CGImageRef grayImage=CGBitmapContextCreateImage(gray);
    CGContextRelease(gray);
    CHECK(grayImage && named(CGImageGetColorSpace(grayImage),kCGColorSpaceGenericGray,1) && CGImageGetBitsPerPixel(grayImage)==8);
    CHECK(provider_bytes(grayImage,graySamples,sizeof graySamples));
    CGColorSpaceRef linear=CGColorSpaceCreateWithName(kCGColorSpaceLinearGray);
    CGImageRef grayCopy=CGImageCreateCopyWithColorSpace(grayImage,linear);
    CHECK(grayCopy && named(CGImageGetColorSpace(grayCopy),kCGColorSpaceLinearGray,1));
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CHECK(rgb && !CGImageCreateCopyWithColorSpace(grayImage,rgb));
    CGImageRelease(grayImage); CGColorSpaceRelease(linear);
    CHECK(named(CGImageGetColorSpace(grayCopy),kCGColorSpaceLinearGray,1) && provider_bytes(grayCopy,graySamples,sizeof graySamples));
    CGImageRelease(grayCopy);
    uint8_t alphaData[2]={64,192};
    CGContextRef alpha=CGBitmapContextCreate(alphaData,2,1,8,2,NULL,kCGImageAlphaOnly);
    CHECK(alpha && CGBitmapContextGetColorSpace(alpha)==NULL && CGBitmapContextGetAlphaInfo(alpha)==kCGImageAlphaOnly);
    CGImageRef alphaImage=CGBitmapContextCreateImage(alpha);
    CGContextRelease(alpha);
    CHECK(alphaImage && CGImageGetColorSpace(alphaImage)==NULL && provider_bytes(alphaImage,alphaData,sizeof alphaData));
    CGImageRelease(alphaImage);
    // Explicit CoreGraphics image mask is invalid for copy-with-colorspace.
    CGDataProviderRef provider=CGDataProviderCreateWithData(NULL,alphaData,2,NULL);
    CHECK(provider);
    CGImageRef mask=CGImageMaskCreate(2,1,8,8,2,provider,NULL,false);
    CGDataProviderRelease(provider);
    CHECK(mask && CGImageIsMask(mask) && !CGImageCreateCopyWithColorSpace(mask,rgb));
    CGImageRelease(mask);
    CGColorSpaceRelease(rgb);
    puts("CG BITMAP GRAY ALPHA OK: named gray copy, colorspace-free alpha, actual mask rejection");
    return YES;
}
int main(void) { @autoreleasepool {
    if (!rgb_snapshot_and_crop() || !gray_and_alpha()) return 1;
    puts("CG_BITMAP_COLOR_SPACE_OK");
} return 0; }
