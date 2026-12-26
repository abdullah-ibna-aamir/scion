/* Original synthetic two-colour PNG, exercising ordinary icon decode and draw. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <math.h>
#define CHECK(x) do { if(!(x)){fprintf(stderr,"FAIL icon line %d: %s\n",__LINE__,#x);return 1;} } while(0)
static const unsigned char png[]={
0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a,0x00,0x00,0x00,0x0d,0x49,0x48,0x44,0x52,0x00,0x00,0x00,0x04,0x00,0x00,0x00,0x04,0x08,0x06,0x00,0x00,0x00,0xa9,0xf1,0x9e,0x7e,0x00,0x00,0x00,0x16,0x49,0x44,0x41,0x54,0x78,0xda,0x63,0xf8,0xaf,0x20,0xf0,0x1f,0x84,0x05,0x0c,0x3e,0x80,0x31,0x03,0xe9,0x02,0x00,0x95,0x3c,0x22,0xe9,0x5c,0x64,0x51,0xce,0x00,0x00,0x00,0x00,0x49,0x45,0x4e,0x44,0xae,0x42,0x60,0x82};
static BOOL red(NSColor *c){return c && c.redComponent>0.90 && c.blueComponent<0.20 && c.alphaComponent>0.90;}
static BOOL blue(NSColor *c){return c && c.redComponent<0.20 && c.blueComponent>0.85 && c.alphaComponent>0.90;}
int main(void){@autoreleasepool {
    NSData *data=[NSData dataWithBytes:png length:sizeof(png)];
    NSBitmapImageRep *source=[NSBitmapImageRep imageRepWithData:data];
    CHECK(source && source.pixelsWide==4 && source.pixelsHigh==4);
    CHECK(red([source colorAtX:0 y:1]) && blue([source colorAtX:3 y:1]));
    NSImage *icon=[[NSImage alloc] initWithData:data];
    CHECK(icon && fabs(icon.size.width-4)<0.01 && fabs(icon.size.height-4)<0.01);
    NSBitmapImageRep *target=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:12 pixelsHigh:8 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
    CHECK(target);
    NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithBitmapImageRep:target];
    CHECK(ctx);
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:ctx];
    ctx.imageInterpolation=NSImageInterpolationNone;
    [[NSColor clearColor] setFill];NSRectFill(NSMakeRect(0,0,12,8));
    [icon drawInRect:NSMakeRect(2,0,8,8) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    CHECK(red([target colorAtX:3 y:3]) && blue([target colorAtX:8 y:3]));
    CHECK([target colorAtX:0 y:3].alphaComponent<0.05 && [target colorAtX:11 y:3].alphaComponent<0.05);
    puts("APPKIT ICON OK: PNG decode, colour samples, scaling, transparent margins");
    return 37;
}}
