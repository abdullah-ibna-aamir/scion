/* NSBitmapImageRep raw-sample access using only known, small, synthetic
 * local/owned pixel buffers. No image decoding, files, display/window data,
 * user content, target application or GPU configuration. */
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"RAW BITMAP FAIL line %d: %s\n",__LINE__,#__VA_ARGS__); return NO; } } while(0)
static BOOL raises(NSString *name, void (^operation)(void)) {
    @try { operation(); return NO; }
    @catch (NSException *e) { return [e.name isEqualToString:name]; }
}
static BOOL dataEquals(CGImageRef image, const uint8_t *bytes, size_t size) {
    NSData *d=(NSData *)CGDataProviderCopyData(CGImageGetDataProvider(image));
    BOOL result=d && d.length==size && !memcmp(d.bytes,bytes,size);
    if (d) CFRelease((CFTypeRef)d);
    return result;
}
static BOOL rgbaSamplesAndSnapshots(void) {
    // Two rows, three RGBA pixels per row, with four padding bytes each.
    uint8_t pixels[32]={
        8,16,24,64, 100,110,120,255, 9,10,11,255, 0xa1,0xa2,0xa3,0xa4,
        50,60,70,255, 180,190,200,255, 2,3,4,255, 0xb1,0xb2,0xb3,0xb4
    };
    unsigned char *planes[]={pixels};
    NSBitmapImageRep *rep=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:planes pixelsWide:3 pixelsHigh:2 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:16 bitsPerPixel:32];
    CHECK(rep && rep.bitmapData==pixels && rep.bytesPerRow==16 && rep.bitsPerPixel==32 && rep.samplesPerPixel==4);
    NSUInteger values[5]={0,0,0,0,999};
    [rep getPixel:values atX:0 y:0];
    CHECK(values[0]==8 && values[1]==16 && values[2]==24 && values[3]==64 && values[4]==999);
    [rep getPixel:values atX:1 y:1];
    CHECK(values[0]==180 && values[1]==190 && values[2]==200 && values[3]==255 && values[4]==999);
    // Existing caller-owned storage stays shared; row orientation is top-left.
    pixels[16]=51; [rep getPixel:values atX:0 y:1]; CHECK(values[0]==51 && values[1]==60);
    NSUInteger sample[4]={16,32,48,64};
    [rep setPixel:sample atX:0 y:0];
    CHECK(pixels[0]==16 && pixels[1]==32 && pixels[2]==48 && pixels[3]==64);
    CGFloat r,g,b,a; [[rep colorAtX:0 y:0] getRed:&r green:&g blue:&b alpha:&a];
    CHECK(fabs(r-.25)<.01 && fabs(g-.5)<.01 && fabs(b-.75)<.01 && fabs(a-64.0/255.0)<.01);
    // Validate the entire sample before changing anything; preserve padding.
    uint8_t before[sizeof pixels]; memcpy(before,pixels,sizeof pixels);
    CHECK(raises(NSInvalidArgumentException,^{ NSUInteger bad[]={1,300,3,4}; [rep setPixel:bad atX:0 y:0]; }));
    CHECK(!memcmp(before,pixels,sizeof pixels));
    CHECK(raises(NSRangeException,^{ NSUInteger out[4]; [rep getPixel:out atX:-1 y:0]; }));
    CHECK(raises(NSRangeException,^{ NSUInteger in[]={1,2,3,4}; [rep setPixel:in atX:0 y:2]; }));
    CHECK(raises(NSInvalidArgumentException,^{ [rep getPixel:(NSUInteger *)NULL atX:0 y:0]; }));
    rep.pixelsWide=4; // changing metadata does not enlarge the existing storage
    CHECK(raises(NSRangeException,^{ NSUInteger out[4]; [rep getPixel:out atX:3 y:0]; }));
    rep.pixelsWide=3;
    CHECK(!memcmp(before,pixels,sizeof pixels));
    puts("RAW RGBA OK: top-left samples, premultiplied bytes, external storage, valid ranges and atomic invalid sample");

    CGImageRef older=CGImageRetain([rep CGImage]); CHECK(older && dataEquals(older,before,sizeof before));
    NSUInteger top[]={21,41,61,255}, bottom[]={81,101,121,255};
    [rep setPixel:top atX:1 y:0]; [rep setPixel:bottom atX:1 y:1];
    uint8_t after[sizeof pixels]; memcpy(after,pixels,sizeof pixels);
    CHECK(!memcmp(after+12,before+12,4) && !memcmp(after+28,before+28,4));
    CGImageRef current=CGImageRetain([rep CGImage]); CHECK(current && dataEquals(older,before,sizeof before) && dataEquals(current,after,sizeof after));
    [rep release];  // retained images must remain valid independently
    CHECK(dataEquals(older,before,sizeof before) && dataEquals(current,after,sizeof after));
    CGImageRef crop=CGImageCreateWithImageInRect(current,CGRectMake(1,0,1,2));
    CHECK(crop && CGImageGetWidth(crop)==1 && CGImageGetHeight(crop)==2);
    CGImageRelease(current); CGImageRelease(older);
    uint8_t rendered[16]={0,0,0,0, 0x55,0x55,0x55,0x55, 0,0,0,0, 0x55,0x55,0x55,0x55};
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef context=CGBitmapContextCreate(rendered,1,2,8,8,rgb,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb); CHECK(context);
    CGContextSetInterpolationQuality(context,kCGInterpolationNone);
    CGContextDrawImage(context,CGRectMake(0,0,1,2),crop);
    CHECK(!memcmp(rendered,after+4,4) && !memcmp(rendered+8,after+20,4));
    CHECK(rendered[4]==0x55 && rendered[7]==0x55 && rendered[12]==0x55 && rendered[15]==0x55);
    CGContextRelease(context); CGImageRelease(crop);
    puts("RAW SNAPSHOT CROP OK: retained earlier/current samples, released source, actual drawn crop and padding");
    return YES;
}
static BOOL otherSampleLayouts(void) {
    // Three actual RGB samples followed by one unused byte per pixel.
    uint8_t padded[24]={
        1,2,3,0x7a, 4,5,6,0x7b, 0x11,0x12,0x13,0x14,
        7,8,9,0x7c, 10,11,12,0x7d, 0x21,0x22,0x23,0x24
    };
    unsigned char *planes[]={padded};
    NSBitmapImageRep *pad=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:planes pixelsWide:2 pixelsHigh:2 bitsPerSample:8 samplesPerPixel:3 hasAlpha:NO isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:12 bitsPerPixel:32] autorelease];
    CHECK(pad);
    NSUInteger out[4]={0,0,0,777}; [pad getPixel:out atX:1 y:1];
    CHECK(out[0]==10 && out[1]==11 && out[2]==12 && out[3]==777);
    NSUInteger in[]={55,66,77}; [pad setPixel:in atX:1 y:1];
    CHECK(padded[16]==55 && padded[17]==66 && padded[18]==77 && padded[19]==0x7d && padded[20]==0x21 && padded[23]==0x24 && padded[15]==0x7c);
    NSBitmapImageRep *rgb=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:1 bitsPerSample:8 samplesPerPixel:3 hasAlpha:NO isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:6 bitsPerPixel:24] autorelease];
    CHECK(rgb && rgb.bitmapData);
    [rgb setPixel:in atX:1 y:0]; [rgb getPixel:out atX:1 y:0];
    CHECK(out[0]==55 && out[1]==66 && out[2]==77 && rgb.bitmapData[0]==0 && rgb.bitmapData[3]==55);
    NSBitmapImageRep *gray=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:1 bitsPerSample:8 samplesPerPixel:1 hasAlpha:NO isPlanar:NO colorSpaceName:@"NSDeviceWhiteColorSpace" bytesPerRow:2 bitsPerPixel:8] autorelease];
    CHECK(gray); NSUInteger g[]={72}; out[1]=777; [gray setPixel:g atX:1 y:0]; [gray getPixel:out atX:1 y:0];
    CHECK(out[0]==72 && out[1]==777 && gray.bitmapData[0]==0 && gray.bitmapData[1]==72);
    NSBitmapImageRep *grayAlpha=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:1 pixelsHigh:1 bitsPerSample:8 samplesPerPixel:2 hasAlpha:YES isPlanar:NO colorSpaceName:@"NSDeviceWhiteColorSpace" bytesPerRow:2 bitsPerPixel:16] autorelease];
    CHECK(grayAlpha); NSUInteger ga[]={40,128}; out[2]=777; [grayAlpha setPixel:ga atX:0 y:0]; [grayAlpha getPixel:out atX:0 y:0];
    CHECK(out[0]==40 && out[1]==128 && out[2]==777 && grayAlpha.bitmapData[0]==40 && grayAlpha.bitmapData[1]==128);
    puts("RAW SUPPORTED LAYOUTS OK: owned RGB/gray/gray-alpha, unused RGB byte and row stride preserved");
    return YES;
}
static BOOL unsupportedLayouts(void) {
    // Such formats are not implemented by the existing software bitmap class.
    // No claim of reading them as 8-bit samples; new raw APIs reject them.
    uint8_t sixteen[2]={0x21,0x43}; unsigned char *p16[]={sixteen};
    NSBitmapImageRep *wide=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:p16 pixelsWide:1 pixelsHigh:1 bitsPerSample:16 samplesPerPixel:1 hasAlpha:NO isPlanar:NO colorSpaceName:@"NSDeviceWhiteColorSpace" bytesPerRow:2 bitsPerPixel:16] autorelease];
    CHECK(wide);
    CHECK(raises(NSInvalidArgumentException,^{ NSUInteger out[1]; [wide getPixel:out atX:0 y:0]; }));
    CHECK(raises(NSInvalidArgumentException,^{ NSUInteger in[1]={42}; [wide setPixel:in atX:0 y:0]; }));
    CHECK(sixteen[0]==0x21 && sixteen[1]==0x43);
    uint8_t first[4]={255,10,20,30}; unsigned char *pfirst[]={first};
    NSBitmapImageRep *ignored=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:pfirst pixelsWide:1 pixelsHigh:1 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bitmapFormat:NSBitmapFormatAlphaFirst bytesPerRow:4 bitsPerPixel:32] autorelease];
    CHECK(ignored);
    CHECK(raises(NSInvalidArgumentException,^{ NSUInteger out[4]; [ignored getPixel:out atX:0 y:0]; }));
    CHECK(raises(NSInvalidArgumentException,^{ NSUInteger in[4]={1,2,3,4}; [ignored setPixel:in atX:0 y:0]; }));
    CHECK(first[0]==255 && first[1]==10 && first[2]==20 && first[3]==30);
    puts("RAW UNSUPPORTED OK: no fabricated 16-bit / ignored alpha-first sample interpretation");
    return YES;
}
int main(void) { @autoreleasepool {
    if (!rgbaSamplesAndSnapshots() || !otherSampleLayouts() || !unsupportedLayouts()) return 1;
    puts("BITMAP_RAW_SAMPLES_OK");
} return 0; }
