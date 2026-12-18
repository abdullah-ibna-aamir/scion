/* Darwin FSEvents ABI used by the Windows ARM64 supplement. */
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <stdint.h>

typedef struct SCFSOpaque *FSEventStreamRef;
typedef const struct SCFSOpaque *ConstFSEventStreamRef;
typedef uint64_t FSEventStreamEventId;
typedef uint32_t FSEventStreamEventFlags, FSEventStreamCreateFlags;
typedef void (*FSEventStreamCallback)(ConstFSEventStreamRef, void *, size_t, void *,
                                      const uint32_t *, const uint64_t *);
typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    CFStringRef (*copyDescription)(const void *);
} FSEventStreamContext;

enum {
    UseCFTypes = 1, NoDefer = 2, WatchRoot = 4, FileEvents = 16,
    MustScan = 1, RootChanged = 32,
    Created = 0x100, Removed = 0x200, Renamed = 0x800, Modified = 0x1000,
    IsFile = 0x10000, IsDirectory = 0x20000
};

FSEventStreamRef FSEventStreamCreate(CFAllocatorRef, FSEventStreamCallback,
    FSEventStreamContext *, CFArrayRef, uint64_t, CFTimeInterval, uint32_t);
void FSEventStreamRetain(FSEventStreamRef);
void FSEventStreamRelease(FSEventStreamRef);
void FSEventStreamScheduleWithRunLoop(FSEventStreamRef, CFRunLoopRef, CFStringRef);
void FSEventStreamUnscheduleFromRunLoop(FSEventStreamRef, CFRunLoopRef, CFStringRef);
void FSEventStreamSetDispatchQueue(FSEventStreamRef, dispatch_queue_t);
Boolean FSEventStreamStart(FSEventStreamRef);
void FSEventStreamStop(FSEventStreamRef);
void FSEventStreamInvalidate(FSEventStreamRef);
uint64_t FSEventsGetCurrentEventId(void);
uint64_t FSEventStreamGetLatestEventId(ConstFSEventStreamRef);
int32_t FSEventStreamGetDeviceBeingWatched(ConstFSEventStreamRef);
CFArrayRef FSEventStreamCopyPathsBeingWatched(ConstFSEventStreamRef);
Boolean FSEventsPurgeEventsForDeviceUpToEventId(int32_t, uint64_t);
