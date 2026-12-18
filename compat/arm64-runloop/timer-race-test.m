/* Exercise a real guest pthread invalidating a timer while its owner is
 * in a callback. No sleep timing is used to decide who wins a race. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "runloop.h"

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL timer race %d: %s\n", __LINE__, #x); abort(); } } while (0)
#define LOAD(p) __atomic_load_n((p),__ATOMIC_ACQUIRE)
#define STORE(p,x) __atomic_store_n((p),(x),__ATOMIC_RELEASE)
#define ADD(p,x) __atomic_add_fetch((p),(x),__ATOMIC_ACQ_REL)
enum { rounds=256, contenders=4, count=4096 };
static int entered, finished, destroyed, invoked;
static NSTimer *active;
static NSTimer *batch[count];
static int calls[count], ready, start;

static void await(int *p,int n) {
    CFAbsoluteTime stop=CFAbsoluteTimeGetCurrent()+5.0;
    while (LOAD(p)<n) {
        CHECK(CFAbsoluteTimeGetCurrent()<stop);
        usleep(1);
    }
}
static void callback(CFRunLoopTimerRef t,void *unused) {
    (void)unused;
    int i=ADD(&invoked,1);
    CHECK(t==(CFRunLoopTimerRef)active && [active isValid]);
    STORE(&entered,i);
    await(&finished,i);
    CHECK(![active isValid] && LOAD(&destroyed)==i-1);
}
static void release_context(const void *p) {
    CHECK(p==&destroyed);
    ADD(&destroyed,1);
}
@interface RaceTarget : NSObject
@end
@implementation RaceTarget
- (void)tick:(NSTimer *)t { callback((CFRunLoopTimerRef)t,NULL); }
- (void)dealloc { ADD(&destroyed,1); [super dealloc]; }
@end
static void *invalidator(void *unused) {
    (void)unused;
    for (int i=1;i<=rounds;++i) @autoreleasepool {
        await(&entered,i);
        [active fire]; /* no re-entry while the other thread is inside */
        [active setFireDate:[NSDate distantFuture]];
        [active setTolerance:0.01];
        [active invalidate];
        [active invalidate];
        [active fire];
        CHECK(!CFRunLoopContainsTimer(CFRunLoopGetMain(),(CFRunLoopTimerRef)active,kCFRunLoopDefaultMode));
        CHECK(LOAD(&destroyed)==i-1 && LOAD(&invoked)==i);
        STORE(&finished,i);
    }
    return NULL;
}
static void *contend(void *arg) {
    @autoreleasepool {
        ADD(&ready,1);
        await(&start,1);
        for (int i=0;i<count;++i) {
            if ((uintptr_t)arg==0) [batch[i] invalidate];
            else [batch[i] fire];
        }
    }
    return NULL;
}
int main(void) {
    @autoreleasepool {
        CFRunLoopRef loop=CFRunLoopGetCurrent();
        pthread_t worker;
        CHECK(!pthread_create(&worker,NULL,invalidator,NULL));
        for (int i=1;i<=rounds;++i) @autoreleasepool {
            if (i&1) {
                CFRunLoopTimerContext c={.info=&destroyed,.release=release_context};
                active=(NSTimer *)CFRunLoopTimerCreate(NULL,0,1,0,0,callback,&c);
            } else {
                RaceTarget *target=[RaceTarget new];
                active=[[NSTimer alloc] initWithFireDate:[NSDate distantPast] interval:0
                    target:target selector:@selector(tick:) userInfo:nil repeats:NO];
                [target release];
            }
            CFRunLoopAddTimer(loop,(CFRunLoopTimerRef)active,kCFRunLoopDefaultMode);
            CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.1,1);
            CHECK(LOAD(&finished)==i && LOAD(&destroyed)==i);
            [active release];
        }
        CHECK(!pthread_join(worker,NULL));
        for (int i=0;i<count;++i) {
            batch[i]=[[NSTimer alloc] initWithFireDate:[NSDate distantPast] interval:0
                repeats:NO block:^(NSTimer *t) { CHECK(t==batch[i] && ADD(&calls[i],1)==1); }];
        }
        pthread_t threads[contenders];
        for (uintptr_t i=0;i<contenders;++i) CHECK(!pthread_create(&threads[i],NULL,contend,(void *)i));
        await(&ready,contenders);
        STORE(&start,1);
        for (int i=0;i<contenders;++i) CHECK(!pthread_join(threads[i],NULL));
        for (int i=0;i<count;++i) {
            CHECK(![batch[i] isValid] && LOAD(&calls[i])<=1);
            [batch[i] release];
        }
    }
    puts("TIMER RACE OK: callback lifetime, cross-thread invalidation and competing fires");
    return 0;
}
