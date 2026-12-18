/* NSImage resolution and rendering checks in memory. No application or window. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/CAMetalLayer.h>
extern NSString *const kCATransactionDisableActions;
extern NSArray *MTLCopyAllDevicesWithObserver(id *, void (^)(id,NSString *));
extern void MTLRemoveDeviceObserver(id);
extern int CGLChoosePixelFormat(const int *, void **, int *);
extern int CGLQueryRendererInfo(unsigned, void **, int *);
extern void *CGLGetCurrentContext(void);
@interface CALayer (SizingTest)
- (void)setAutoresizingMask:(unsigned)mask;
- (void)resizeSublayersWithOldSize:(CGSize)size;
@end
@interface CATransaction (AppKitTransactionsTest)
+ (void)addCommitHandler:(void (^)(void))block forPhase:(unsigned)phase;
+ (BOOL)disableActions;
+ (CFTimeInterval)animationDuration;
+ (void)setValue:(id)value forKey:(NSString *)key;
@end
#include <stdio.h>
#include <math.h>
#include <unistd.h>
@interface NSAccessibilityRemoteUIElement : NSObject
+ (NSData *)remoteTokenForLocalUIElement:(id)element;
- (id)initWithRemoteToken:(NSData *)token;
- (int)processIdentifier;
- (void)setWindowUIElement:(id)window;
- (id)accessibilityWindow;
@end
extern CGColorRef CGColorCreateCopyByMatchingToColorSpace(CGColorSpaceRef, CGColorRenderingIntent, CGColorRef, CFDictionaryRef);
extern CGColorRef MACaptionAppearanceCopyForegroundColor(CFIndex, CFIndex *);
extern CGFloat MACaptionAppearanceGetRelativeCharacterSize(CFIndex, CFIndex *);
extern CGFloat MACaptionAppearanceGetWindowOpacity(CFIndex, CFIndex *);
@interface NSApplication (KeyboardPreferences)
- (BOOL)isFullKeyboardAccessEnabled;
@end

extern NSString *const NSImageHintCTM, *const NSImageHintInterpolation, *const NSImageHintUserInterfaceLayoutDirection;
extern NSString *const NSAppearanceNameAccessibilityHighContrastDarkAqua;
extern const CFStringRef kCGColorSpaceExtendedSRGB, kCGColorSpaceITUR_2100_PQ;
extern CFStringRef CGColorSpaceCopyName(CGColorSpaceRef);
@interface NSAffineTransform : NSObject
+ (instancetype)transform;
- (void)scaleXBy:(CGFloat)x yBy:(CGFloat)y;
- (void)translateXBy:(CGFloat)x yBy:(CGFloat)y;
@end
@interface NSImage (ImageTests)
- (void)addRepresentations:(NSArray *)reps;
- (NSImageRep *)bestRepresentationForRect:(NSRect)r context:(NSGraphicsContext *)c hints:(NSDictionary *)h;
@end
@interface NSBitmapImageRep (ImageTests)
@property(readonly) NSColorSpace *colorSpace;
@property(readonly) NSString *colorSpaceName;
@property(readonly) NSInteger numberOfPlanes, bytesPerPlane;
- (void)getBitmapDataPlanes:(unsigned char **)planes;
- (BOOL)drawInRect:(NSRect)r fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha
    respectFlipped:(BOOL)respect hints:(NSDictionary *)hints;
@end
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
static NSBitmapImageRep *bitmap(NSInteger w, NSInteger h) {
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8
        samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
}
int main(void) {
    @autoreleasepool {
        NSRect r = NSMakeRect(0,0,4,3);
        NSBitmapImageRep *lo = bitmap(4,3), *hi = bitmap(8,6), *dst = bitmap(8,6);
        CHECK(lo.colorSpace == NSColorSpace.deviceRGBColorSpace && [lo.colorSpaceName isEqual:NSDeviceRGBColorSpace]);
        CHECK(CGColorSpaceGetNumberOfComponents(lo.colorSpace.CGColorSpace) == 3);
        CHECK(lo.numberOfPlanes == 1 && lo.bytesPerPlane == 48);
        unsigned char *plane = NULL;
        [lo getBitmapDataPlanes:&plane];
        CHECK(plane && plane == lo.bitmapData);
        lo.size = hi.size = dst.size = r.size;
        for (int j = 0; j < 48; ++j) {
            hi.bitmapData[j*4 + 2] = hi.bitmapData[j*4 + 3] = 255;
            if (j < 12) {
                lo.bitmapData[j*4 + (j%4 < 2 ? 0 : 1)] = 255;
                lo.bitmapData[j*4 + 3] = 255;
            }
        }
        NSImage *image = [[NSImage alloc] initWithSize:r.size];
        [image addRepresentations:@[lo,hi]];
        NSAffineTransform *two = [NSAffineTransform transform];
        [two scaleXBy:2 yBy:-2];
        [two translateXBy:50 yBy:25];
        NSDictionary *pixels = @{NSImageHintCTM:[NSAffineTransform transform], NSImageHintInterpolation:@1};
        NSDictionary *scaled = @{NSImageHintCTM:two, NSImageHintUserInterfaceLayoutDirection:@0};
        NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithBitmapImageRep:dst];
        CHECK(g && [image bestRepresentationForRect:r context:g hints:nil] == hi);
        CHECK([image bestRepresentationForRect:r context:g hints:pixels] == lo);
        CHECK([image bestRepresentationForRect:r context:nil hints:scaled] == hi);
        CHECK([image bestRepresentationForRect:NSMakeRect(0,0,10,10) context:nil hints:pixels] == hi);
        CGImageRef a = [image CGImageForProposedRect:&r context:g hints:pixels];
        CGImageRef b = [image CGImageForProposedRect:&r context:g hints:scaled];
        CHECK(CGImageGetWidth(b) == 8 && CGImageGetHeight(b) == 6);
        CHECK([image CGImageForProposedRect:&r context:g hints:pixels]);
        CHECK(CGImageGetWidth(a) == 4 && CGImageGetHeight(a) == 3);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:g];
        g.imageInterpolation = NSImageInterpolationHigh;
        [image drawInRect:r];
        CHECK(dst.bitmapData[2] == 255);
        [image drawInRect:NSMakeRect(0,0,2,3) fromRect:NSMakeRect(2,0,2,3) operation:NSCompositingOperationCopy
                  fraction:1 respectFlipped:YES hints:pixels];
        CHECK(dst.bitmapData[1] == 255 && !dst.bitmapData[0] && !dst.bitmapData[2]);
        CHECK([lo drawInRect:NSMakeRect(2,0,2,3) fromRect:NSMakeRect(0,0,2,3) operation:NSCompositingOperationCopy
                   fraction:1 respectFlipped:YES hints:pixels]);
        CHECK(dst.bitmapData[1] == 255 && dst.bitmapData[28] == 255 && !dst.bitmapData[29]);
        CHECK(g.imageInterpolation == NSImageInterpolationHigh);
        [NSGraphicsContext restoreGraphicsState];
        __block BOOL called = NO;
        NSImage *vector = [NSImage imageWithSize:r.size flipped:NO drawingHandler:^BOOL(NSRect rect) {
            NSGraphicsContext *active = [NSGraphicsContext currentContext];
            called = active.imageInterpolation == NSImageInterpolationNone && rect.size.width == 4;
            return YES;
        }];
        NSRect proposed = NSMakeRect(5,6,12,9);
        CGImageRef rendered = [vector CGImageForProposedRect:&proposed context:g hints:pixels];
        CHECK(called && CGImageGetWidth(rendered) == 12 && CGImageGetHeight(rendered) == 9);
        CHECK([NSAppearance appearanceNamed:NSAppearanceNameAccessibilityHighContrastDarkAqua].name);
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceITUR_2100_PQ);
        CFStringRef name = CGColorSpaceCopyName(cs);
        CHECK(CGColorSpaceGetNumberOfComponents(cs) == 3 && CFEqual(name, kCGColorSpaceITUR_2100_PQ));
        CHECK(!CFEqual(name, kCGColorSpaceExtendedSRGB));
        CFRelease(name);
        CGColorSpaceRelease(cs);
        CGColorSpaceRef linear = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
        CGColorRef mid = CGColorCreateSRGB(.5,0,1,.75);
        CGColorRef mapped = CGColorCreateCopyByMatchingToColorSpace(linear,kCGRenderingIntentDefault,mid,NULL);
        CHECK(mapped && CGColorGetNumberOfComponents(mapped)==4);
        CHECK(fabs(CGColorGetComponents(mapped)[0]-.21404114)<1e-6 && CGColorGetAlpha(mapped)==.75);
        CGColorSpaceRef gray = CGColorSpaceCreateWithName(kCGColorSpaceLinearGray);
        CGColorRef luminance = CGColorCreateCopyByMatchingToColorSpace(gray,kCGRenderingIntentDefault,mapped,NULL);
        CHECK(luminance && CGColorGetNumberOfComponents(luminance)==2);
        CHECK(fabs(CGColorGetComponents(luminance)[0]-(.21404114*.2126+.0722))<1e-6);
        CHECK(CGColorGetAlpha(luminance)==.75);
        CGColorRelease(luminance); CGColorRelease(mapped); CGColorRelease(mid);
        CGColorSpaceRelease(gray); CGColorSpaceRelease(linear);
        CFIndex behavior = -1;
        CGColorRef fg = MACaptionAppearanceCopyForegroundColor(0,&behavior);
        CHECK(fg && behavior==1 && CGColorGetComponents(fg)[0]==1);
        CGColorRelease(fg);
        CHECK(MACaptionAppearanceGetWindowOpacity(0,NULL)==0);
        CGFloat scale = MACaptionAppearanceGetRelativeCharacterSize(1,&behavior);
        CHECK(scale>=.5 && scale<=2 && (behavior==0 || behavior==1));
        BOOL keyboard = [[NSApplication sharedApplication] isFullKeyboardAccessEnabled];
        CHECK(keyboard==YES || keyboard==NO);
        NSData *token;
        NSAccessibilityRemoteUIElement *proxy;
        @autoreleasepool {
            NSObject *owner = [[NSObject alloc] init];
            token = [NSAccessibilityRemoteUIElement remoteTokenForLocalUIElement:owner];
            CHECK(token.length == 36);
            CHECK([token isEqual:[NSAccessibilityRemoteUIElement remoteTokenForLocalUIElement:owner]]);
            proxy = [[NSAccessibilityRemoteUIElement alloc] initWithRemoteToken:token];
            CHECK(proxy && proxy.processIdentifier == getpid());
            [proxy setWindowUIElement:owner];
            CHECK([proxy accessibilityWindow]==owner);
        }
        CHECK(![proxy accessibilityWindow]);
        CHECK(![[NSAccessibilityRemoteUIElement alloc] initWithRemoteToken:token]);
        CHECK(![[NSAccessibilityRemoteUIElement alloc] initWithRemoteToken:[NSData data]]);
        [CATransaction begin];
        __block int committed = 0;
        int formats = -1;
        void *object = (void *)1;
        CHECK(CGLChoosePixelFormat(NULL,&object,&formats)==10002 && !object && formats==0);
        CHECK(CGLQueryRendererInfo(~0u,&object,&formats)==10006 && !object && formats==0);
        CHECK(!CGLGetCurrentContext());
        id observer = nil;
        NSArray *devices = MTLCopyAllDevicesWithObserver(&observer, ^(id device, NSString *name) { committed++; });
        CHECK(observer && devices && committed==0);
        MTLRemoveDeviceObserver(observer);
        [CATransaction addCommitHandler:^{ committed = committed * 10 + 3; } forPhase:2];
        [CATransaction addCommitHandler:^{ committed = committed * 10 + 1; } forPhase:0];
        [CATransaction addCommitHandler:^{
            committed = committed * 10 + 2;
            [CATransaction addCommitHandler:^{ committed = committed * 10 + 4; } forPhase:2];
        } forPhase:1];
        [CATransaction setDisableActions:YES];
        [CATransaction setAnimationDuration:.125];
        [CATransaction begin];
        CHECK([CATransaction disableActions]);
        [CATransaction setValue:@NO forKey:kCATransactionDisableActions];
        CHECK(![CATransaction disableActions] && [CATransaction animationDuration]==.125);
        [CATransaction commit];
        CHECK(committed == 0);
        CHECK([CATransaction disableActions]);
        [CATransaction commit];
        CHECK(committed == 123);
        [CATransaction flush];
        [CATransaction flush];
        CHECK(committed == 1234);
        CHECK(![CATransaction disableActions]);
        CALayer *root = [CALayer layer], *child = [CALayer layer];
        root.frame = CGRectMake(0,0,100,100);
        child.frame = CGRectMake(10,10,80,80);
        [root addSublayer:child];
        [child setAutoresizingMask:2|16];
        root.frame = CGRectMake(0,0,120,130);
        [root resizeSublayersWithOldSize:CGSizeMake(100,100)];
        CHECK(child.frame.size.width==100 && child.frame.size.height==110);
        puts("IMAGES OK");
    }
    return 0;
}
