/* All I/O is confined to fresh fixture directories under the test CWD. */
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "fsevents.h"

#define CHECK(x) do { if (!(x)) { puts("FAIL " #x); return __LINE__; } } while (0)
#define LOAD(x) __atomic_load_n(&(x), __ATOMIC_ACQUIRE)
#define ADD(x) __atomic_add_fetch(&(x), 1, __ATOMIC_ACQ_REL)

static struct {
    int retain, release, errors, calls;
    int subdir, created, modified, oldname, newname, removed, second, queued, moved;
    uint64_t last;
    pthread_t owner;
} state;

static const void *hold(const void *info) {
    if (info != &state) ADD(state.errors);
    ADD(state.retain);
    return info;
}
static void drop(const void *info) {
    if (info != &state) ADD(state.errors);
    ADD(state.release);
}
static void observe(ConstFSEventStreamRef ref, void *info, size_t count, void *names,
                    const uint32_t *flags, const uint64_t *ids) {
    if (info != &state || !ref || !count || !names || !ids || !flags ||
        !pthread_equal(pthread_self(), state.owner)) { ADD(state.errors); return; }
    for (size_t i = 0; i < count; ++i) {
        NSString *name = [NSString stringWithUTF8String:((char **)names)[i]];
        uint32_t f = flags[i];
        if (ids[i] <= state.last || ![name hasPrefix:@"/"]) ADD(state.errors);
        state.last = ids[i];
        if ((f & Created) && (f & IsDirectory) && [name hasSuffix:@"/subdir"]) ADD(state.subdir);
        if ((f & Created) && (f & IsFile) && [name hasSuffix:@"/subdir/a.txt"]) ADD(state.created);
        if ((f & Modified) && [name hasSuffix:@"/subdir/a.txt"]) ADD(state.modified);
        if ((f & Renamed) && [name hasSuffix:@"/subdir/a.txt"]) ADD(state.oldname);
        if ((f & Renamed) && [name hasSuffix:@"/subdir/b.txt"]) ADD(state.newname);
        if ((f & Removed) && [name hasSuffix:@"/subdir/b.txt"]) ADD(state.removed);
        if ((f & Created) && [name hasSuffix:@"/other.txt"]) ADD(state.second);
    }
    if (FSEventStreamGetLatestEventId(ref) != state.last ||
        FSEventsGetCurrentEventId() < state.last) ADD(state.errors);
    ADD(state.calls);
}
static void queued(ConstFSEventStreamRef ref, void *info, size_t count, void *names,
                   const uint32_t *flags, const uint64_t *ids) {
    NSArray *paths = (NSArray *)names;
    if (info != &state || !count || [paths count] != count || !flags || !ids ||
        ![[paths objectAtIndex:0] hasSuffix:@"/watched.txt"] || !(flags[0] & Modified) ||
        pthread_equal(pthread_self(), state.owner)) ADD(state.errors);
    FSEventStreamStop((FSEventStreamRef)ref); // stopping inside the callback must be safe
    ADD(state.queued);
}
static void changedRoot(ConstFSEventStreamRef ref, void *info, size_t count, void *names,
                        const uint32_t *flags, const uint64_t *ids) {
    if (!ref || info != &state || count != 1 || !names || !flags || !ids || ids[0] != 0 ||
        !(flags[0] & RootChanged) || !(flags[0] & MustScan)) ADD(state.errors);
    ADD(state.moved);
}
static int waitFor(int *field, int goal) {
    for (int i = 0; i < 200 && LOAD(*field) < goal; ++i)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .01, 1);
    return LOAD(*field) >= goal;
}
static int touch(NSString *file) {
    int fd = open([file UTF8String], O_CREAT | O_APPEND | O_WRONLY, 0600);
    if (fd < 0) return 0;
    int n = (int)write(fd, "x", 1);
    return !close(fd) && n == 1;
}

int main(void) {
    @autoreleasepool {
        // libuv locates these functions dynamically instead of linking them.
        CHECK(dlsym(RTLD_DEFAULT, "FSEventStreamCreate") == (void *)FSEventStreamCreate);
        CHECK(dlsym(RTLD_DEFAULT, "FSEventStreamStart") == (void *)FSEventStreamStart);
        state.owner = pthread_self();
        NSString *cwd = [[NSFileManager defaultManager] currentDirectoryPath];
        NSString *one = [cwd stringByAppendingPathComponent:[NSString stringWithFormat:@"fs1-%d",getpid()]];
        NSString *two = [cwd stringByAppendingPathComponent:[NSString stringWithFormat:@"fs2-%d",getpid()]];
        NSString *sub = [one stringByAppendingPathComponent:@"subdir"];
        NSString *a = [sub stringByAppendingPathComponent:@"a.txt"];
        NSString *b = [sub stringByAppendingPathComponent:@"b.txt"];
        NSString *other = [two stringByAppendingPathComponent:@"other.txt"];
        NSString *file = [two stringByAppendingPathComponent:@"watched.txt"];
        CHECK(!mkdir(one.UTF8String, 0700) && !mkdir(two.UTF8String, 0700));
        NSArray *roots = @[one, two];
        FSEventStreamContext ctx = { 0, &state, hold, drop, NULL };
        CFRunLoopRef loop = CFRunLoopGetCurrent();
        FSEventStreamRef stream = FSEventStreamCreate(NULL, observe, &ctx, (CFArrayRef)roots,
            UINT64_MAX, .01, FileEvents | NoDefer);
        CHECK(stream && LOAD(state.retain) == 1 && !FSEventStreamStart(stream));
        FSEventStreamRetain(stream);
        FSEventStreamRelease(stream);
        CHECK(FSEventStreamGetLatestEventId(stream) == UINT64_MAX);
        CHECK(FSEventStreamGetDeviceBeingWatched(stream) == 0);
        CFArrayRef paths = FSEventStreamCopyPathsBeingWatched(stream);
        CHECK([(NSArray *)paths isEqual:roots]);
        CFRelease(paths);
        FSEventStreamScheduleWithRunLoop(stream, loop, kCFRunLoopDefaultMode);
        CHECK(FSEventStreamStart(stream));
        CHECK(!mkdir(sub.UTF8String, 0700) && waitFor(&state.subdir, 1));
        CHECK(touch(a) && waitFor(&state.created, 1));
        CHECK(touch(a) && waitFor(&state.modified, 1));
        CHECK(!rename(a.UTF8String, b.UTF8String) && waitFor(&state.oldname, 1) && waitFor(&state.newname, 1));
        CHECK(!unlink(b.UTF8String) && waitFor(&state.removed, 1));
        CHECK(touch(other) && waitFor(&state.second, 1));
        int calls = LOAD(state.calls);
        CHECK(touch(other));
        usleep(30000);
        FSEventStreamStop(stream);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .04, 0);
        CHECK(calls == LOAD(state.calls));
        for (int i = 0; i < 4; ++i) {
            CHECK(FSEventStreamStart(stream));
            FSEventStreamStop(stream);
        }
        FSEventStreamUnscheduleFromRunLoop(stream, loop, kCFRunLoopDefaultMode);
        CHECK(!FSEventStreamStart(stream));
        FSEventStreamInvalidate(stream);
        FSEventStreamRelease(stream);
        CHECK(waitFor(&state.release, 1) && !LOAD(state.errors));

        CHECK(touch(file));
        stream = FSEventStreamCreate(NULL, queued, &ctx, (CFArrayRef)@[file], UINT64_MAX,
                                     .01, FileEvents | UseCFTypes);
        dispatch_queue_t queue = dispatch_queue_create("fixture.fsevents", NULL);
        CHECK(stream && queue);
        FSEventStreamSetDispatchQueue(stream, queue);
        dispatch_release(queue);
        CHECK(FSEventStreamStart(stream));
        CHECK(touch(other) && touch(file) && waitFor(&state.queued, 1));
        FSEventStreamInvalidate(stream);
        CHECK(!FSEventStreamStart(stream));
        FSEventStreamRelease(stream);
        CHECK(waitFor(&state.release, 2));
        CHECK(LOAD(state.retain) == 2 && LOAD(state.release) == 2 && !LOAD(state.errors));

        NSString *moved = [one stringByAppendingPathComponent:@"moved"];
        stream = FSEventStreamCreate(NULL, changedRoot, &ctx, (CFArrayRef)@[sub], UINT64_MAX,
                                     .01, WatchRoot | FileEvents);
        CHECK(stream);
        FSEventStreamScheduleWithRunLoop(stream, loop, kCFRunLoopDefaultMode);
        CHECK(FSEventStreamStart(stream));
        CHECK(!rename(sub.UTF8String, moved.UTF8String) && waitFor(&state.moved, 1));
        FSEventStreamInvalidate(stream);
        FSEventStreamRelease(stream);
        CHECK(waitFor(&state.release, 3) && !LOAD(state.errors));

        // No broad path or fallback to a parent when opening fails.
        for (NSString *bad in @[@"/c", [two stringByAppendingPathComponent:@"missing"]]) {
            stream = FSEventStreamCreate(NULL, observe, NULL, (CFArrayRef)@[one, bad],
                                         UINT64_MAX, .01, FileEvents);
            if (stream) {
                FSEventStreamScheduleWithRunLoop(stream, loop, kCFRunLoopDefaultMode);
                CHECK(!FSEventStreamStart(stream));
                FSEventStreamRelease(stream);
            }
        }
        CHECK(!FSEventStreamCreate(NULL, observe, NULL, (CFArrayRef)roots, UINT64_MAX, .01, 8));
        CHECK(!FSEventsPurgeEventsForDeviceUpToEventId(0, 0));
        CHECK(!unlink(other.UTF8String) && !unlink(file.UTF8String));
        CHECK(!rmdir(moved.UTF8String) && !rmdir(one.UTF8String) && !rmdir(two.UTF8String));
        puts("FSEVENTS OK: run loop, queued file, root rename, cancellation and scope");
    }
    return 0;
}
