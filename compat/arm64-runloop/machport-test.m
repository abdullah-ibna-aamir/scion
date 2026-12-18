/* End-to-end local Mach port and Foundation guest integration. */
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <mach/mach.h>
#include <unistd.h>
#include <stdio.h>
#include "runloop.h"

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
typedef struct { mach_msg_header_t header; unsigned data; } Packet;
typedef struct {
    int refs, calls, invalidated, errors;
    pthread_t main;
    mach_port_t name;
} State;
static const void *keep(const void *p) { ++((State *)p)->refs; return p; }
static void drop(const void *p) { --((State *)p)->refs; }
static void onInvalidate(CFMachPortRef port, void *info) {
    State *s = info;
    if (!port || CFMachPortIsValid(port)) s->errors++;
    s->invalidated++;
}
static void onMessage(CFMachPortRef port, void *msg, CFIndex size, void *info) {
    Packet *pkt = msg;
    State *s = info;
    ++s->calls;
    if (size != sizeof(*pkt) || pkt->header.msgh_id != s->calls || s->name != pkt->header.msgh_local_port ||
        pkt->data != 101U*s->calls || s->main != pthread_self()) s->errors++;
    if (s->calls == 3) {
        CFMachPortInvalidate(port);
        if (s->refs != 1) s->errors++;
    }
}
static int sendPacket(mach_port_t name, int id) {
    Packet pkt = {.header={.msgh_size=sizeof(pkt), .msgh_id=id, .msgh_remote_port=name,
                           .msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0)}, .data=101U*id};
    return mach_msg_send(&pkt.header);
}
static void *sender(void *info) {
    @autoreleasepool {
        State *s = info;
        usleep(10000);
        if (sendPacket(s->name,2) || sendPacket(s->name,3)) return NULL;
    }
    return info;
}
int main(void) {
    @autoreleasepool {
        State s = {.main=pthread_self()};
        Boolean unused = 1;
        CFMachPortContext context = {.info=&s, .retain=keep, .release=drop};
        CFMachPortRef port = CFMachPortCreate(NULL,onMessage,&context,&unused);
        CHECK(port && !unused && CFMachPortIsValid(port) && s.refs == 1);
        s.name = CFMachPortGetPort(port);
        CFMachPortRef again = CFMachPortCreateWithPort(NULL,s.name,onMessage,&context,&unused);
        CHECK(again == port && unused && s.refs == 1);
        CFRelease(again);
        CFMachPortSetInvalidationCallBack(port,onInvalidate);
        CHECK(CFMachPortGetInvalidationCallBack(port) == onInvalidate);
        CHECK(!sendPacket(s.name,1));
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL,port,5);
        CHECK(source && CFRunLoopSourceGetOrder(source) == 5);
        CFRunLoopRef loop = CFRunLoopGetCurrent();
        CFRunLoopAddSource(loop,source,kCFRunLoopDefaultMode);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.1,1);
        CHECK(s.calls == 1);
        pthread_t t;
        CHECK(!pthread_create(&t,NULL,sender,&s));
        for (int i=0; i<4 && s.calls < 3; ++i) CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.25,1);
        void *result;
        CHECK(!pthread_join(t,&result) && result == &s);
        CHECK(s.calls == 3 && s.invalidated == 1 && !s.errors && !s.refs);
        CHECK(!CFRunLoopSourceIsValid(source) && !CFMachPortIsValid(port));
        CHECK(sendPacket(s.name,4) == MACH_SEND_INVALID_DEST);
        CFRelease(source);
        CFRelease(port);
        puts("CFMACHPORT OK: queued payloads, worker wake, callback thread, self-invalidation");
        mach_port_options_t opts = {.flags=MPO_INSERT_SEND_RIGHT};
        CHECK(!mach_port_construct(mach_task_self(),&opts,0,&s.name));
        port = CFMachPortCreateWithPort(NULL,s.name,onMessage,&context,&unused);
        CHECK(port && !unused && s.refs == 1);
        CFRelease(port);
        CHECK(!s.refs && !sendPacket(s.name,1));
        port = CFMachPortCreateWithPort(NULL,s.name,onMessage,&context,&unused);
        CHECK(port && !unused && s.refs == 1);
        CFMachPortSetInvalidationCallBack(port,onInvalidate);
        CHECK(!mach_port_destruct(mach_task_self(),s.name,-1,0));
        CHECK(!CFMachPortIsValid(port) && !s.refs && s.invalidated == 2 && !s.errors);
        CFRelease(port);
        puts("CFMACHPORT LIFETIME OK: borrowed name survives release, external destruction invalidates");
    }
    return 0;
}
