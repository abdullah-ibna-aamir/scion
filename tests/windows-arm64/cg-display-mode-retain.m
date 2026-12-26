/* Public read-only display-mode ownership test. No mode change, display
 * capture, display fade, cursor operation, or screen contents are involved. */
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

int main(void) { @autoreleasepool {
    CHECK(CGDisplayModeRetain(NULL)==NULL);
    CGDisplayModeRelease(NULL);
    CGDirectDisplayID display = CGMainDisplayID();
    CHECK(display!=0);
    CGDisplayModeRef outer = NULL;
    size_t width=0,height=0; double refresh=0;
    @autoreleasepool {
        CGDisplayModeRef original=CGDisplayCopyDisplayMode(display);
        CHECK(original!=NULL);
        width=CGDisplayModeGetWidth(original); height=CGDisplayModeGetHeight(original); refresh=CGDisplayModeGetRefreshRate(original);
        CGRect bounds=CGDisplayBounds(display);
        CHECK(width>0 && height>0 && width==(size_t)bounds.size.width && height==(size_t)bounds.size.height);
        CHECK(isfinite(refresh) && refresh>=0);
        CGDisplayModeRef second=CGDisplayModeRetain(original);
        CHECK(second==original);
        outer=CGDisplayModeRetain(second);
        CHECK(outer==original);
        CGDisplayModeRelease(original);
        CHECK(CGDisplayModeGetWidth(second)==width && CGDisplayModeGetHeight(second)==height);
        CGDisplayModeRelease(second);
    }
    /* A retained owner must remain valid after releasing both earlier owners
       and draining their autorelease pool. */
    CHECK(CGDisplayModeGetWidth(outer)==width && CGDisplayModeGetHeight(outer)==height && CGDisplayModeGetRefreshRate(outer)==refresh);
    CGDisplayModeRelease(outer);
    printf("DISPLAY_MODE_RETAIN_OK %zu x %zu\n",width,height);
} return 0; }
