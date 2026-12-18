// Process-local Apple events only. This test never asks the OS to send an event.
#import <Foundation/Foundation.h>
#include <stdio.h>

typedef uint32_t Code;
#pragma pack(push, 2)
typedef struct { Code type; uintptr_t handle; } Desc;
#pragma pack(pop)
typedef int16_t (*Handler)(const Desc *, Desc *, intptr_t);
extern int16_t AECreateDesc(Code, const void *, long, Desc *);
extern int16_t AECreateAppleEvent(Code, Code, const Desc *, int16_t, int32_t, Desc *);
extern int16_t AEDisposeDesc(Desc *);
extern int16_t AEPutParamDesc(const Desc *, Code, const Desc *);
extern int16_t AEGetParamDesc(const Desc *, Code, Code, Desc *);
extern int16_t AEInstallEventHandler(Code, Code, Handler, intptr_t, Boolean);
extern int16_t AERemoveEventHandler(Code, Code, Handler, Boolean);

@interface NSAppleEventDescriptor : NSObject
@property(readonly) const Desc *aeDesc;
@property(readonly) Code descriptorType, eventID, eventClass, typeCodeValue;
@property(readonly) int16_t returnID;
@property(readonly) int32_t transactionID, int32Value;
@property(readonly) NSString *stringValue;
+ (instancetype)appleEventWithEventClass:(Code)cls eventID:(Code)evt targetDescriptor:(id)target
                               returnID:(int16_t)ret transactionID:(int32_t)txn;
+ (instancetype)descriptorWithString:(NSString *)s;
+ (instancetype)descriptorWithInt32:(int32_t)n;
+ (instancetype)listDescriptor;
- (void)insertDescriptor:(NSAppleEventDescriptor *)value atIndex:(NSInteger)i;
- (NSAppleEventDescriptor *)descriptorAtIndex:(NSInteger)i;
- (void)setParamDescriptor:(NSAppleEventDescriptor *)value forKeyword:(Code)key;
- (NSAppleEventDescriptor *)paramDescriptorForKeyword:(Code)key;
- (NSAppleEventDescriptor *)attributeDescriptorForKeyword:(Code)key;
@end
typedef NSAppleEventDescriptor *Event;
@interface NSAppleEventManager : NSObject
+ (instancetype)sharedAppleEventManager;
@property(readonly) Event currentAppleEvent, currentReplyAppleEvent;
- (void)setEventHandler:(id)target andSelector:(SEL)sel forEventClass:(Code)cls andEventID:(Code)evt;
- (void)removeEventHandlerForEventClass:(Code)cls andEventID:(Code)evt;
- (int16_t)dispatchRawAppleEvent:(const Desc *)event withRawReply:(Desc *)reply handlerRefCon:(intptr_t)ctx;
@end

static int calls;
@interface Receiver : NSObject
@end
@implementation Receiver
- (void)receive:(Event)event reply:(Event)reply {
    NSAppleEventManager *m = [NSAppleEventManager sharedAppleEventManager];
    if (event == m.currentAppleEvent && reply == m.currentReplyAppleEvent &&
        [[event paramDescriptorForKeyword:'----'].stringValue isEqualToString:@"héllo"]) ++calls;
    [reply setParamDescriptor:[NSAppleEventDescriptor descriptorWithInt32:42] forKeyword:'----'];
}
@end
static int16_t receive_raw(const Desc *event, Desc *reply, intptr_t ctx) {
    if (event->type == 'aevt' && ctx == 1234) ++calls;
    return 0;
}

#define CHECK(expr) do { if (!(expr)) { printf("FAIL line %d: %s\n", __LINE__, #expr); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        NSAppleEventManager *m = [NSAppleEventManager sharedAppleEventManager];
        Event req = [NSAppleEventDescriptor appleEventWithEventClass:'TEST' eventID:'ping'
            targetDescriptor:nil returnID:-1 transactionID:9];
        Event reply = [NSAppleEventDescriptor appleEventWithEventClass:'TEST' eventID:'ansr'
            targetDescriptor:nil returnID:-1 transactionID:9];
        CHECK(req.eventClass == 'TEST' && req.eventID == 'ping' && req.returnID == -1 && req.transactionID == 9);
        CHECK([req attributeDescriptorForKeyword:'evcl'].typeCodeValue == 'TEST');
        Event list = [NSAppleEventDescriptor listDescriptor];
        [list insertDescriptor:[NSAppleEventDescriptor descriptorWithString:@"héllo"] atIndex:0];
        CHECK(![list descriptorAtIndex:0] && [list descriptorAtIndex:1].descriptorType == 'utxt');
        [req setParamDescriptor:[list descriptorAtIndex:1] forKeyword:'----'];
        [m setEventHandler:[Receiver new] andSelector:@selector(receive:reply:) forEventClass:'TEST' andEventID:'ping'];
        Desc out = *reply.aeDesc;
        CHECK([m dispatchRawAppleEvent:req.aeDesc withRawReply:&out handlerRefCon:0] == 0);
        CHECK(calls == 1 && [reply paramDescriptorForKeyword:'----'].int32Value == 42);
        CHECK(!m.currentAppleEvent && !m.currentReplyAppleEvent);
        [m removeEventHandlerForEventClass:'TEST' andEventID:'ping'];
        CHECK([m dispatchRawAppleEvent:req.aeDesc withRawReply:&out handlerRefCon:0] == -1708 && calls == 1);

        Desc event, param, got;
        int32_t value = 7;
        CHECK(!AECreateAppleEvent('TEST', 'ping', NULL, -1, 1, &event));
        CHECK(!AECreateDesc('long', &value, sizeof value, &param));
        CHECK(!AEPutParamDesc(&event, '----', &param));
        Desc stale = param;
        CHECK(!AEDisposeDesc(&param) && !param.handle);
        CHECK(AEPutParamDesc(&event, '----', &stale) == -1704);
        CHECK(AEGetParamDesc(&event, 'bad!', 'long', &got) == -1701);
        CHECK(AEGetParamDesc(&event, '----', 'utf8', &got) == -1700);
        CHECK(!AEGetParamDesc(&event, '----', 'long', &got) && got.type == 'long' && got.handle);
        CHECK(!AEDisposeDesc(&got));
        CHECK(!AEInstallEventHandler('TEST', 'ping', receive_raw, 1234, 0));
        CHECK([m dispatchRawAppleEvent:&event withRawReply:NULL handlerRefCon:0] == 0 && calls == 2);
        CHECK(!AERemoveEventHandler('TEST', 'ping', receive_raw, 0));
        CHECK([m dispatchRawAppleEvent:&event withRawReply:NULL handlerRefCon:0] == -1708 && calls == 2);
        CHECK(!AEDisposeDesc(&event));
    }
    puts("APPLE EVENTS OK");
    return 0;
}
