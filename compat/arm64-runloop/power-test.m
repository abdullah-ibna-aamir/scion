/* The normal build uses the real Windows registration. The separate
 * event-test executable exports a test provider for deterministic events
 * without requesting any actual Windows system power transition. */
#import <Foundation/Foundation.h>
#include "power.h"
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
typedef struct {
    uint32_t root, notifier;
    IONotificationPortRef port;
    pthread_t main;
    int calls, errors;
} State;

#ifdef SCION_POWER_EVENTS
enum { Events = 40 };
static int closed, queued;
static int allowRegistration;
static pthread_mutex_t fakeLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t fakeChanged = PTHREAD_COND_INITIALIZER;
uint64_t scion_power_open(void) { return allowRegistration ? 42 : 0; }
int scion_power_wait(uint64_t handle) {
    if (handle != 42) return -1;
    pthread_mutex_lock(&fakeLock);
    while (!closed && queued == Events) pthread_cond_wait(&fakeChanged, &fakeLock);
    int result = closed ? -1 : 1 + queued++ % 2;
    pthread_mutex_unlock(&fakeLock);
    return result;
}
void scion_power_close(uint64_t handle) {
    if (handle != 42) return;
    pthread_mutex_lock(&fakeLock);
    closed++;
    pthread_cond_broadcast(&fakeChanged);
    pthread_mutex_unlock(&fakeLock);
}
#endif

static void receive(void *opaque, uint32_t root, uint32_t message, void *arg) {
    State *s = opaque;
    ++s->calls;
    if (s->main != pthread_self() || root != s->root) ++s->errors;
    if (message == kIOMessageSystemWillSleep) {
        if (!arg || !IOAllowPowerChange(root + 1, (intptr_t)arg) ||
            IOAllowPowerChange(root, (intptr_t)arg) || !IOAllowPowerChange(root, (intptr_t)arg))
            ++s->errors;
    } else if (message != kIOMessageSystemHasPoweredOn || arg) ++s->errors;
#ifdef SCION_POWER_EVENTS
    if ((s->calls % 2) != (message == kIOMessageSystemWillSleep)) ++s->errors;
    if (s->calls == Events) {
        if (IODeregisterForSystemPower(&s->notifier)) ++s->errors;
        IONotificationPortDestroy(s->port);
        s->port = NULL;
    }
#endif
}

static void batteryChanged(void *counter) { ++*(int *)counter; }
int main(int argc, char **argv) {
    @autoreleasepool {
        int changes = 0;
        CHECK(!IOPSNotificationCreateRunLoopSource(NULL, NULL));
        CFRunLoopSourceRef battery = IOPSNotificationCreateRunLoopSource(batteryChanged, &changes);
        CHECK(battery);
        CFRunLoopAddSource(CFRunLoopGetCurrent(),battery,kCFRunLoopDefaultMode);
        CFRunLoopSourceSignal(battery);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.1,1);
        CHECK(changes == 1);
        CFRunLoopSourceInvalidate(battery);
        CHECK(!CFRunLoopSourceIsValid(battery));
        CFRelease(battery);
        IONotificationPortRef general = IONotificationPortCreate(0);
        CHECK(general && IONotificationPortGetRunLoopSource(general));
        IONotificationPortSetDispatchQueue(general,dispatch_get_main_queue());
        IONotificationPortSetDispatchQueue(general,NULL);
        IONotificationPortDestroy(general);
        CHECK(!IONotificationPortGetRunLoopSource(general));
        State s = {.main=pthread_self(), .notifier=999, .port=(IONotificationPortRef)1};
        CHECK(!IORegisterForSystemPower(&s, &s.port, NULL, &s.notifier));
        CHECK(!s.port && !s.notifier && IODeregisterForSystemPower(&s.notifier));
        CHECK(!IONotificationPortGetRunLoopSource(NULL));
        IONotificationPortDestroy(NULL);
        CHECK(!IORegisterForSystemPower(&s, NULL, receive, &s.notifier));
        CHECK(!IORegisterForSystemPower(&s, &s.port, receive, NULL));
#ifdef SCION_POWER_EVENTS
        (void)argc; (void)argv;
        CHECK(!IORegisterForSystemPower(&s,&s.port,receive,&s.notifier));
        CHECK(!s.port && !s.notifier);
        allowRegistration = 1;
#else
        if (argc > 1 && !strcmp(argv[1], "--unsupported")) {
            CHECK(!IORegisterForSystemPower(&s,&s.port,receive,&s.notifier));
            CHECK(!s.port && !s.notifier);
            puts("POWER UNSUPPORTED OK: no registration without the host bridge");
            return 0;
        }
#endif
        s.root = IORegisterForSystemPower(&s,&s.port,receive,&s.notifier);
        CHECK(s.root && s.notifier && s.root != s.notifier && s.port);
        CHECK(IOAllowPowerChange(s.root, 0) && IOAllowPowerChange(s.root, 7));
        CFRunLoopSourceRef source = IONotificationPortGetRunLoopSource(s.port);
        CHECK(source && source == IONotificationPortGetRunLoopSource(s.port));
        CFRetain(source);
        CFRunLoopRef loop = CFRunLoopGetCurrent();
        CFRunLoopAddSource(loop, source, kCFRunLoopCommonModes);
        CHECK(CFRunLoopContainsSource(loop, source, kCFRunLoopCommonModes));
#ifdef SCION_POWER_EVENTS
        for (int i=0; i<60 && s.calls<Events; ++i)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, 1);
        CHECK(s.calls == Events && !s.errors && !s.notifier && !s.port && closed == 1);
        puts("POWER EVENTS OK: ordered sleep/wake, main-loop delivery, one-shot ack, self-destruction");
#else
        State other = {.main=pthread_self()};
        other.root = IORegisterForSystemPower(&other,&other.port,receive,&other.notifier);
        CHECK(other.root && other.root != s.root && other.notifier && other.notifier != s.notifier);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, 1);
        IONotificationPortDestroy(other.port);
        CHECK(IODeregisterForSystemPower(&other.notifier) && !s.errors);
        CHECK(!IODeregisterForSystemPower(&s.notifier) && !s.notifier);
        CHECK(IODeregisterForSystemPower(&s.notifier));
        CHECK(!IONotificationPortGetRunLoopSource(s.port));
        IONotificationPortDestroy(s.port);
        puts("POWER REGISTER OK: Windows subscriptions, source scheduling and shutdown");
#endif
        CHECK(!CFRunLoopSourceIsValid(source));
        CHECK(!CFRunLoopContainsSource(loop,source,kCFRunLoopCommonModes));
        CFRelease(source);
    }
    return 0;
}
