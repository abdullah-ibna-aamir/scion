/* Apple Silicon C ABI for the CFRunLoop entry points missing from Scion's SDK.
 * Reference: swift-corelibs-foundation, Sources/CoreFoundation/include/CFRunLoop.h */
#pragma once
#include <CoreFoundation/CoreFoundation.h>

typedef struct __CFRunLoopSource *CFRunLoopSourceRef;
typedef struct __CFRunLoopTimer *CFRunLoopTimerRef;
typedef struct __CFRunLoopObserver *CFRunLoopObserverRef;
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    CFStringRef (*copyDescription)(const void *);
} CFRunLoopTimerContext;
typedef CFRunLoopTimerContext CFRunLoopObserverContext;
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    CFStringRef (*copyDescription)(const void *);
    Boolean (*equal)(const void *, const void *);
    CFHashCode (*hash)(const void *);
    void (*schedule)(void *, CFRunLoopRef, CFRunLoopMode);
    void (*cancel)(void *, CFRunLoopRef, CFRunLoopMode);
    void (*perform)(void *);
} CFRunLoopSourceContext;
typedef void (*CFRunLoopTimerCallBack)(CFRunLoopTimerRef, void *);
typedef void (*CFRunLoopObserverCallBack)(CFRunLoopObserverRef, CFOptionFlags, void *);

CFRunLoopMode CFRunLoopCopyCurrentMode(CFRunLoopRef);
void CFRunLoopAddCommonMode(CFRunLoopRef, CFRunLoopMode);
CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef, CFIndex, CFRunLoopSourceContext *);
void CFRunLoopAddSource(CFRunLoopRef, CFRunLoopSourceRef, CFRunLoopMode);
void CFRunLoopRemoveSource(CFRunLoopRef, CFRunLoopSourceRef, CFRunLoopMode);
Boolean CFRunLoopContainsSource(CFRunLoopRef, CFRunLoopSourceRef, CFRunLoopMode);
void CFRunLoopSourceSignal(CFRunLoopSourceRef);
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef);
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef);
CFIndex CFRunLoopSourceGetOrder(CFRunLoopSourceRef);
void CFRunLoopSourceGetContext(CFRunLoopSourceRef, CFRunLoopSourceContext *);

CFRunLoopTimerRef CFRunLoopTimerCreate(CFAllocatorRef, CFAbsoluteTime, CFTimeInterval, CFOptionFlags,
                                      CFIndex, CFRunLoopTimerCallBack, CFRunLoopTimerContext *);
CFRunLoopTimerRef CFRunLoopTimerCreateWithHandler(CFAllocatorRef, CFAbsoluteTime, CFTimeInterval,
                                                 CFOptionFlags, CFIndex, void (^)(CFRunLoopTimerRef));
void CFRunLoopAddTimer(CFRunLoopRef, CFRunLoopTimerRef, CFRunLoopMode);
void CFRunLoopRemoveTimer(CFRunLoopRef, CFRunLoopTimerRef, CFRunLoopMode);
Boolean CFRunLoopContainsTimer(CFRunLoopRef, CFRunLoopTimerRef, CFRunLoopMode);
CFAbsoluteTime CFRunLoopGetNextTimerFireDate(CFRunLoopRef, CFRunLoopMode);
CFIndex CFRunLoopTimerGetOrder(CFRunLoopTimerRef);
void CFRunLoopTimerGetContext(CFRunLoopTimerRef, CFRunLoopTimerContext *);
CFAbsoluteTime CFRunLoopTimerGetNextFireDate(CFRunLoopTimerRef);
void CFRunLoopTimerSetNextFireDate(CFRunLoopTimerRef, CFAbsoluteTime);
void CFRunLoopTimerSetTolerance(CFRunLoopTimerRef, CFTimeInterval);
CFTimeInterval CFRunLoopTimerGetTolerance(CFRunLoopTimerRef);
CFTimeInterval CFRunLoopTimerGetInterval(CFRunLoopTimerRef);
Boolean CFRunLoopTimerDoesRepeat(CFRunLoopTimerRef);
Boolean CFRunLoopTimerIsValid(CFRunLoopTimerRef);
void CFRunLoopTimerInvalidate(CFRunLoopTimerRef);

CFRunLoopObserverRef CFRunLoopObserverCreate(CFAllocatorRef, CFOptionFlags, Boolean, CFIndex,
                                            CFRunLoopObserverCallBack, CFRunLoopObserverContext *);
/* These four functions are supplied by Foundation. */
CFRunLoopObserverRef CFRunLoopObserverCreateWithHandler(CFAllocatorRef, CFOptionFlags, Boolean, CFIndex,
                                                       void (^)(CFRunLoopObserverRef, CFOptionFlags));
void CFRunLoopAddObserver(CFRunLoopRef, CFRunLoopObserverRef, CFRunLoopMode);
void CFRunLoopRemoveObserver(CFRunLoopRef, CFRunLoopObserverRef, CFRunLoopMode);
void CFRunLoopObserverInvalidate(CFRunLoopObserverRef);

/* Darwin CFMachPort.h callback ABI, for process-local Mach ports. */
typedef struct __CFMachPort *CFMachPortRef;
typedef CFRunLoopTimerContext CFMachPortContext;
typedef void (*CFMachPortCallBack)(CFMachPortRef, void *, CFIndex, void *);
typedef void (*CFMachPortInvalidationCallBack)(CFMachPortRef, void *);
CFMachPortRef CFMachPortCreate(CFAllocatorRef, CFMachPortCallBack, CFMachPortContext *, Boolean *);
CFMachPortRef CFMachPortCreateWithPort(CFAllocatorRef, unsigned, CFMachPortCallBack, CFMachPortContext *, Boolean *);
unsigned CFMachPortGetPort(CFMachPortRef);
void CFMachPortGetContext(CFMachPortRef, CFMachPortContext *);
void CFMachPortInvalidate(CFMachPortRef);
Boolean CFMachPortIsValid(CFMachPortRef);
CFMachPortInvalidationCallBack CFMachPortGetInvalidationCallBack(CFMachPortRef);
void CFMachPortSetInvalidationCallBack(CFMachPortRef, CFMachPortInvalidationCallBack);
CFRunLoopSourceRef CFMachPortCreateRunLoopSource(CFAllocatorRef, CFMachPortRef, CFIndex);
