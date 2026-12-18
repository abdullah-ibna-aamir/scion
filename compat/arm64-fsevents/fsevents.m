/* Live FSEvents on Scion. Windows delivers data through a blocking host
 * call. All ownership and callouts stay on guest threads. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include "fsevents.h"

extern int64_t scion_fsevents(int, uint64_t, const char *, void *, unsigned);
enum { AddPath = 1, NextEvent = 2, CloseStream = 3 };
typedef struct { uint32_t index, flags; char relative[4096]; } HostEvent;
_Static_assert(sizeof(HostEvent) == 4104, "host event layout");
_Static_assert(sizeof(FSEventStreamContext) == 40, "FSEventStreamContext layout");

@interface NSRunLoop (SCFSScheduling)
- (void)performSelector:(SEL)selector target:(id)target argument:(id)argument
                  order:(NSUInteger)order modes:(NSArray *)modes;
- (void)cancelPerformSelectorsWithTarget:(id)target;
@end

@interface SCFSDelivery : NSObject {
@public
    NSString *path;
    uint64_t token;
    uint32_t flags;
}
@end
@implementation SCFSDelivery
- (void)dealloc { [path release]; [super dealloc]; }
@end

@interface SCFSStream : NSObject {
@public
    pthread_mutex_t lock;
    pthread_cond_t available;
    NSArray *paths;
    FSEventStreamCallback callback;
    FSEventStreamContext context;
    uint32_t options, owners;
    NSRunLoop *loop;
    NSString *mode;
    dispatch_queue_t queue;
    uint64_t token, latest;
    BOOL invalid, pending;
}
- (void)deliver:(SCFSDelivery *)event;
@end

static uint64_t eventID;
uint64_t FSEventsGetCurrentEventId(void) {
    return __atomic_load_n(&eventID, __ATOMIC_ACQUIRE);
}

@implementation SCFSStream
- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&lock, NULL);
        pthread_cond_init(&available, NULL);
        owners = 1;
    }
    return self;
}
- (void)dealloc {
    if (context.release) context.release(context.info);
    if (queue) dispatch_release(queue);
    [loop release];
    [mode release];
    [paths release];
    pthread_cond_destroy(&available);
    pthread_mutex_destroy(&lock);
    [super dealloc];
}
- (void)deliver:(SCFSDelivery *)event {
    pthread_mutex_lock(&lock);
    if (token != event->token || invalid) {
        pthread_mutex_unlock(&lock);
        return;
    }
    // A root-change record is special in Darwin. It carries ID zero and
    // does not advance the latest event ID for this stream.
    uint64_t number = 0;
    if (!(event->flags & RootChanged)) {
        number = __atomic_add_fetch(&eventID, 1, __ATOMIC_ACQ_REL);
        latest = number;
    }
    pthread_mutex_unlock(&lock);
    @autoreleasepool {
        const char *raw[] = { [event->path UTF8String] };
        void *names = (options & UseCFTypes) ? (void *)[NSArray arrayWithObject:event->path] : (void *)raw;
        callback((ConstFSEventStreamRef)self, context.info, 1, names, &event->flags, &number);
    }
    pthread_mutex_lock(&lock);
    if (token == event->token) {
        pending = NO;
        pthread_cond_signal(&available);
    }
    pthread_mutex_unlock(&lock);
}
@end

typedef struct { SCFSStream *stream; uint64_t token; } Reader;

static void enqueue(SCFSStream *s, uint64_t token, const HostEvent *data) {
    if (data->index >= [s->paths count]) return;
    NSString *path = [s->paths objectAtIndex:data->index];
    if (*data->relative)
        path = [path stringByAppendingPathComponent:[NSString stringWithUTF8String:data->relative]];
    SCFSDelivery *event = [SCFSDelivery new];
    event->token = token;
    event->flags = data->flags;
    if (!(s->options & FileEvents) && !(event->flags & MustScan)) {
        path = [path stringByDeletingLastPathComponent];
        event->flags = 0;
    }
    event->path = [path copy];
    pthread_mutex_lock(&s->lock);
    if (token == s->token) {
        s->pending = YES;
        if (s->queue) {
            dispatch_async(s->queue, ^{ [s deliver:event]; });
        } else {
            [s->loop performSelector:@selector(deliver:) target:s argument:event order:0
                               modes:[NSArray arrayWithObject:s->mode]];
        }
    }
    pthread_mutex_unlock(&s->lock);
    [event release];
}

// At most one delivery is outstanding per stream. A blocked client leaves
// further notifications in the bounded kernel queue, which signals overflow.
static void *readEvents(void *opaque) {
    Reader reader = *(Reader *)opaque;
    free(opaque);
    SCFSStream *s = reader.stream;
    for (;;) {
        pthread_mutex_lock(&s->lock);
        while (reader.token == s->token && s->pending)
            pthread_cond_wait(&s->available, &s->lock);
        BOOL live = reader.token == s->token;
        pthread_mutex_unlock(&s->lock);
        if (!live) break;
        HostEvent data;
        int64_t result = scion_fsevents(NextEvent, reader.token, NULL, &data, 250);
        if (result < 0) {
            pthread_mutex_lock(&s->lock);
            if (s->token == reader.token) {
                s->token = 0;
                scion_fsevents(CloseStream, reader.token, NULL, NULL, 0);
            }
            pthread_mutex_unlock(&s->lock);
            break;
        }
        if (result) @autoreleasepool { enqueue(s, reader.token, &data); }
    }
    @autoreleasepool { [s release]; }
    return NULL;
}

FSEventStreamRef FSEventStreamCreate(CFAllocatorRef alloc, FSEventStreamCallback callback,
    FSEventStreamContext *context, CFArrayRef roots, uint64_t since, CFTimeInterval latency,
    uint32_t flags) {
    (void)alloc;
    NSArray *paths = (NSArray *)roots;
    if (!callback || ![paths isKindOfClass:[NSArray class]] || !paths.count || paths.count > 32 ||
        (context && context->version != 0) || !__builtin_isfinite(latency) || latency < 0 ||
        (flags & ~(UseCFTypes | NoDefer | WatchRoot | FileEvents))) return NULL;
    // No persistent per-device event log. Never claim a historical replay.
    if (since != UINT64_MAX && since != FSEventsGetCurrentEventId()) return NULL;
    NSMutableArray *copy = [NSMutableArray array];
    for (NSString *name in paths) {
        if (![name isKindOfClass:[NSString class]] || ![name hasPrefix:@"/"] ||
            [name hasPrefix:@"//"] || [name length] < 2 || [name length] >= 4096) return NULL;
        const char *raw = [name UTF8String];
        if (!raw || strlen(raw) != [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) return NULL;
        [copy addObject:[[name copy] autorelease]];
    }
    SCFSStream *s = [SCFSStream new];
    s->paths = [copy copy];
    s->options = flags;
    s->latest = since;
    s->callback = callback;
    if (context) {
        s->context = *context;
        if (context->retain) s->context.info = (void *)context->retain(context->info);
    }
    return (FSEventStreamRef)s;
}

void FSEventStreamRetain(FSEventStreamRef ref) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s) return;
    [s retain];
    __atomic_add_fetch(&s->owners, 1, __ATOMIC_RELAXED);
}
void FSEventStreamRelease(FSEventStreamRef ref) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s) return;
    if (!__atomic_sub_fetch(&s->owners, 1, __ATOMIC_ACQ_REL)) FSEventStreamInvalidate(ref);
    [s release];
}
uint64_t FSEventStreamGetLatestEventId(ConstFSEventStreamRef ref) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s) return 0;
    pthread_mutex_lock(&s->lock);
    uint64_t value = s->latest;
    pthread_mutex_unlock(&s->lock);
    return value;
}
CFArrayRef FSEventStreamCopyPathsBeingWatched(ConstFSEventStreamRef ref) {
    SCFSStream *s = (SCFSStream *)ref;
    return s ? (CFArrayRef)[s->paths copy] : NULL;
}
int32_t FSEventStreamGetDeviceBeingWatched(ConstFSEventStreamRef ref) {
    (void)ref;
    return 0; // streams created with absolute paths, not device-relative
}
Boolean FSEventsPurgeEventsForDeviceUpToEventId(int32_t device, uint64_t since) {
    (void)device; (void)since;
    return 0;
}

// Called with the stream lock held. The host wakes a waiting reader before
// closing handles, without waiting for a run loop or a dispatch callback.
static void stop(SCFSStream *s) {
    if (!s->token) return;
    uint64_t old = s->token;
    s->token = 0;
    s->pending = NO;
    pthread_cond_broadcast(&s->available);
    scion_fsevents(CloseStream, old, NULL, NULL, 0);
    [s->loop cancelPerformSelectorsWithTarget:s];
}
static void unschedule(SCFSStream *s) {
    stop(s);
    if (s->queue) { dispatch_release(s->queue); s->queue = NULL; }
    [s->loop release]; s->loop = nil;
    [s->mode release]; s->mode = nil;
}
void FSEventStreamScheduleWithRunLoop(FSEventStreamRef ref, CFRunLoopRef loop, CFStringRef mode) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s || !loop || !mode) return;
    pthread_mutex_lock(&s->lock);
    if (!s->invalid && !s->queue && !s->token) {
        unschedule(s);
        s->loop = [(NSRunLoop *)loop retain];
        s->mode = [(NSString *)mode copy];
    }
    pthread_mutex_unlock(&s->lock);
}
void FSEventStreamUnscheduleFromRunLoop(FSEventStreamRef ref, CFRunLoopRef loop, CFStringRef mode) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s || !loop || !mode) return;
    pthread_mutex_lock(&s->lock);
    if (s->loop == (NSRunLoop *)loop && [s->mode isEqualToString:(NSString *)mode]) unschedule(s);
    pthread_mutex_unlock(&s->lock);
}
void FSEventStreamSetDispatchQueue(FSEventStreamRef ref, dispatch_queue_t queue) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    if (!s->invalid && !s->loop && s->queue != queue) {
        if (queue) dispatch_retain(queue);
        unschedule(s);
        s->queue = queue;
    }
    pthread_mutex_unlock(&s->lock);
}
Boolean FSEventStreamStart(FSEventStreamRef ref) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s) return 0;
    pthread_mutex_lock(&s->lock);
    if (!s->token && !s->invalid && (s->loop || s->queue)) {
        for (NSString *name in s->paths) {
            int64_t token = scion_fsevents(AddPath, s->token, [name UTF8String], NULL, s->options);
            if (token <= 0) { stop(s); break; }
            s->token = (uint64_t)token;
        }
        if (s->token) {
            pthread_t thread;
            Reader *reader = malloc(sizeof(*reader));
            if (reader) *reader = (Reader){ [s retain], s->token };
            if (!reader || pthread_create(&thread, NULL, readEvents, reader)) {
                if (reader) { [s release]; free(reader); }
                stop(s);
            } else pthread_detach(thread);
        }
    }
    Boolean running = s->token != 0;
    pthread_mutex_unlock(&s->lock);
    return running;
}
void FSEventStreamStop(FSEventStreamRef ref) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    stop(s);
    pthread_mutex_unlock(&s->lock);
}
void FSEventStreamInvalidate(FSEventStreamRef ref) {
    SCFSStream *s = (SCFSStream *)ref;
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    s->invalid = YES;
    unschedule(s);
    pthread_mutex_unlock(&s->lock);
}
