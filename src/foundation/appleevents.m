/* In-process Apple event descriptors and handler registration. Raw descriptor
 * handles are guest-local IDs, never pointers supplied by a remote process.
 * There is no Apple Event Manager transport or automation permission service. */
#import <Foundation/Foundation.h>
#import <objc/message.h>

typedef uint32_t Code;
typedef int16_t AEError;
#pragma pack(push, 2)
typedef struct { Code type; uintptr_t handle; } LocalDesc;
#pragma pack(pop)
_Static_assert(sizeof(LocalDesc) == 12, "Darwin LP64 AEDesc layout");
typedef AEError (*HandlerProc)(const LocalDesc *, LocalDesc *, intptr_t);
enum { BadParam = -50, NotHandled = -1708, NoSuchObject = -1701, WrongType = -1700,
       HandlerNotFound = -1717, InvalidDesc = -1704 };

@interface NSAppleEventDescriptor : NSObject <NSCopying>
@property(readonly) Code descriptorType, eventClass, eventID;
@property(readonly) int16_t returnID;
@property(readonly) int32_t transactionID;
@property(readonly) const LocalDesc *aeDesc;
@property(readonly) NSData *data;
@end
typedef NSAppleEventDescriptor *Descriptor;

/* Objective-C clients borrow aeDesc for the lifetime of the wrapper. C
 * clients own descriptors created by AECreate* until AEDisposeDesc. */
static NSMapTable *borrowed;
static NSMutableDictionary *owned;
static uintptr_t serial;
static Descriptor from_raw(const LocalDesc *raw) {
    if (!raw || !raw->handle) return nil;
    @synchronized([NSAppleEventDescriptor class]) {
        Descriptor d = [borrowed objectForKey:@(raw->handle)];
        return d && d.descriptorType == raw->type ? d : nil;
    }
}
static AEError export_raw(Descriptor d, LocalDesc *out) {
    if (!out || !d) return BadParam;
    @synchronized([NSAppleEventDescriptor class]) {
        if (!owned) owned = [NSMutableDictionary new];
        *out = *d.aeDesc;
        owned[@(out->handle)] = d;
    }
    return 0;
}
AEError AEDisposeDesc(LocalDesc *raw) {
    if (!raw) return BadParam;
    @synchronized([NSAppleEventDescriptor class]) {
        if (raw->handle) {
            NSNumber *key = @(raw->handle);
            Descriptor desc = owned[key];
            if (!desc || desc.descriptorType != raw->type) return InvalidDesc;
            // An autorelease pool can keep the wrapper alive after C disposal.
            // Invalidate its token now, so copied handles can't access it.
            [borrowed removeObjectForKey:key];
            [owned removeObjectForKey:key];
        }
        *raw = (LocalDesc){'null', 0};
    }
    return 0;
}

@implementation NSAppleEventDescriptor {
    LocalDesc _raw;
    NSData *_data;
    NSMutableDictionary *_params, *_attrs;
    NSMutableArray *_items, *_keys;
}
@synthesize eventClass = _eventClass, eventID = _eventID, returnID = _returnID, transactionID = _transactionID;
@synthesize data = _data;
- (instancetype)initWithDescriptorType:(Code)type data:(NSData *)data {
    if ((self = [super init])) {
        _raw.type = type;
        _data = data ? [data copy] : [NSData new];
    }
    return self;
}
- (instancetype)init { return [self initWithDescriptorType:'null' data:nil]; }
- (instancetype)initWithDescriptorType:(Code)type bytes:(const void *)bytes length:(NSUInteger)n {
    if (n && !bytes) { [self release]; return nil; }
    return [self initWithDescriptorType:type data:n ? [NSData dataWithBytes:bytes length:n] : nil];
}
- (instancetype)initWithAEDescNoCopy:(const LocalDesc *)raw {
    Descriptor d = [from_raw(raw) retain];
    [self release];
    if (d) @synchronized([NSAppleEventDescriptor class]) { [owned removeObjectForKey:@(raw->handle)]; }
    return d;
}
- (void)dealloc {
    [_data release]; [_params release]; [_attrs release]; [_items release]; [_keys release];
    [super dealloc];
}
- (Code)descriptorType { return _raw.type; }
- (const LocalDesc *)aeDesc {
    @synchronized([NSAppleEventDescriptor class]) {
        if (!_raw.handle) {
            if (!borrowed) borrowed = [[NSMapTable strongToWeakObjectsMapTable] retain];
            _raw.handle = ++serial;
            [borrowed setObject:self forKey:@(_raw.handle)];
        }
    }
    return &_raw;
}
- (id)copyWithZone:(NSZone *)zone {
    Descriptor d = [[[self class] alloc] initWithDescriptorType:_raw.type data:_data];
    d->_eventClass = _eventClass; d->_eventID = _eventID;
    d->_returnID = _returnID; d->_transactionID = _transactionID;
    d->_params = [_params mutableCopy]; d->_attrs = [_attrs mutableCopy];
    d->_keys = [_keys mutableCopy]; d->_items = [_items mutableCopy];
    return d;
}
+ (instancetype)nullDescriptor { return [[[self alloc] init] autorelease]; }
+ (instancetype)descriptorWithDescriptorType:(Code)type data:(NSData *)data {
    return [[[self alloc] initWithDescriptorType:type data:data] autorelease];
}
+ (instancetype)descriptorWithDescriptorType:(Code)type bytes:(const void *)bytes length:(NSUInteger)n {
    return [[[self alloc] initWithDescriptorType:type bytes:bytes length:n] autorelease];
}
+ (instancetype)descriptorWithString:(NSString *)s {
    return s ? [self descriptorWithDescriptorType:'utxt' data:[s dataUsingEncoding:NSUTF16LittleEndianStringEncoding]] : nil;
}
- (NSString *)stringValue {
    NSStringEncoding enc;
    switch (_raw.type) {
        case 'utxt': enc = NSUTF16LittleEndianStringEncoding; break;
        case 'utf8': case 'furl': case 'bund': enc = NSUTF8StringEncoding; break;
        case 'TEXT': enc = NSMacOSRomanStringEncoding; break;
        default: return nil;
    }
    return [[[NSString alloc] initWithData:_data encoding:enc] autorelease];
}
+ (instancetype)descriptorWithFileURL:(NSURL *)url {
    return url.isFileURL ? [self descriptorWithDescriptorType:'furl' data:[[url absoluteString] dataUsingEncoding:NSUTF8StringEncoding]] : nil;
}
- (NSURL *)fileURLValue { return _raw.type == 'furl' ? [NSURL URLWithString:self.stringValue] : nil; }
#define SCALAR(create, read, scalar, tag) \
+ (instancetype)create:(scalar)value { return [self descriptorWithDescriptorType:tag bytes:&value length:sizeof value]; } \
- (scalar)read { scalar value = 0; if (_raw.type == tag && _data.length == sizeof value) [_data getBytes:&value length:sizeof value]; return value; }
SCALAR(descriptorWithInt32, int32Value, int32_t, 'long')
SCALAR(descriptorWithBoolean, booleanValue, Boolean, 'bool')
SCALAR(descriptorWithDouble, doubleValue, double, 'doub')
SCALAR(descriptorWithTypeCode, typeCodeValue, Code, 'type')
SCALAR(descriptorWithEnumCode, enumCodeValue, Code, 'enum')
#undef SCALAR
- (instancetype)initWithEventClass:(Code)cls eventID:(Code)evt targetDescriptor:(Descriptor)target
                         returnID:(int16_t)ret transactionID:(int32_t)txn {
    if ((self = [self initWithDescriptorType:'aevt' data:nil])) {
        _eventClass = cls; _eventID = evt; _returnID = ret; _transactionID = txn;
        _attrs = [NSMutableDictionary new];
        _attrs[@((Code)'evcl')] = [NSAppleEventDescriptor descriptorWithTypeCode:cls];
        _attrs[@((Code)'evid')] = [NSAppleEventDescriptor descriptorWithTypeCode:evt];
        if (target) _attrs[@((Code)'addr')] = [[target copy] autorelease];
    }
    return self;
}
+ (instancetype)appleEventWithEventClass:(Code)cls eventID:(Code)evt targetDescriptor:(Descriptor)target
                               returnID:(int16_t)ret transactionID:(int32_t)txn {
    return [[[self alloc] initWithEventClass:cls eventID:evt targetDescriptor:target returnID:ret transactionID:txn] autorelease];
}
- (void)setAttributeDescriptor:(Descriptor)d forKeyword:(Code)key {
    if (!_attrs) _attrs = [NSMutableDictionary new];
    if (d) _attrs[@(key)] = [[d copy] autorelease]; else [_attrs removeObjectForKey:@(key)];
}
- (Descriptor)attributeDescriptorForKeyword:(Code)key { return _attrs[@(key)]; }
- (instancetype)initListDescriptor { return [self initWithDescriptorType:'list' data:nil]; }
- (instancetype)initRecordDescriptor { return [self initWithDescriptorType:'reco' data:nil]; }
+ (instancetype)listDescriptor { return [[[self alloc] initListDescriptor] autorelease]; }
+ (instancetype)recordDescriptor { return [[[self alloc] initRecordDescriptor] autorelease]; }
- (BOOL)isRecordDescriptor { return _raw.type == 'reco' || _raw.type == 'aevt'; }
- (NSInteger)numberOfItems { return (NSInteger)(_items ? _items.count : _keys.count); }
- (void)setDescriptor:(Descriptor)d forKeyword:(Code)key {
    if (!d) return;
    if (!_params) { _params = [NSMutableDictionary new]; _keys = [NSMutableArray new]; }
    if (!_params[@(key)]) [_keys addObject:@(key)];
    _params[@(key)] = [[d copy] autorelease];
}
- (Descriptor)descriptorForKeyword:(Code)key { return _params[@(key)]; }
- (void)removeDescriptorWithKeyword:(Code)key {
    [_params removeObjectForKey:@(key)];
    [_keys removeObject:@(key)];
}
- (void)setParamDescriptor:(Descriptor)d forKeyword:(Code)key { [self setDescriptor:d forKeyword:key]; }
- (Descriptor)paramDescriptorForKeyword:(Code)key { return [self descriptorForKeyword:key]; }
- (void)removeParamDescriptorWithKeyword:(Code)key { [self removeDescriptorWithKeyword:key]; }
- (Code)keywordForDescriptorAtIndex:(NSInteger)i {
    return i > 0 && (NSUInteger)i <= _keys.count ? [_keys[i-1] unsignedIntValue] : 0;
}
- (void)insertDescriptor:(Descriptor)d atIndex:(NSInteger)i {
    if (!d || _raw.type != 'list' || i < 0 || (NSUInteger)i > _items.count + 1) return;
    if (!_items) _items = [NSMutableArray new];
    [_items insertObject:[[d copy] autorelease] atIndex:i ? (NSUInteger)i-1 : _items.count];
}
- (Descriptor)descriptorAtIndex:(NSInteger)i {
    if (i <= 0 || i > self.numberOfItems) return nil;
    return _items ? _items[i-1] : _params[_keys[i-1]];
}
- (void)removeDescriptorAtIndex:(NSInteger)i {
    if (i <= 0 || i > self.numberOfItems) return;
    if (_items) [_items removeObjectAtIndex:i-1];
    else [self removeDescriptorWithKeyword:[self keywordForDescriptorAtIndex:i]];
}
- (Descriptor)sendEventWithOptions:(NSUInteger)options timeout:(NSTimeInterval)timeout error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:NotHandled userInfo:nil];
    return nil;
}
@end

/* No receiving thread: dispatch is explicit, synchronous, and confined to
 * raw descriptors previously registered by this guest. */
@interface _MWAppleEventHandler : NSObject {
@public id target; SEL action; HandlerProc proc; intptr_t context;
}
@end
@implementation _MWAppleEventHandler
- (void)dealloc { [target release]; [super dealloc]; }
@end

@interface NSAppleEventManager : NSObject
@end
static NSMutableDictionary *handlers;
static NSNumber *event_key(Code cls, Code evt) { return @(((uint64_t)cls << 32) | evt); }
static void set_handler(Code cls, Code evt, _MWAppleEventHandler *h) {
    @synchronized([NSAppleEventManager class]) {
        if (!handlers) handlers = [NSMutableDictionary new];
        if (h) handlers[event_key(cls, evt)] = h;
        else [handlers removeObjectForKey:event_key(cls, evt)];
    }
}
static NSString *const currentKey = @"scion.appleevent.current";
static NSString *const replyKey = @"scion.appleevent.reply";
@implementation NSAppleEventManager
+ (instancetype)sharedAppleEventManager {
    static NSAppleEventManager *manager;
    @synchronized(self) { if (!manager) manager = [self new]; }
    return manager;
}
- (void)setEventHandler:(id)target andSelector:(SEL)sel forEventClass:(Code)cls andEventID:(Code)evt {
    if (!target || !sel || ![target respondsToSelector:sel]) return;
    _MWAppleEventHandler *h = [_MWAppleEventHandler new];
    h->target = [target retain]; h->action = sel;
    set_handler(cls, evt, h);
    [h release];
}
- (void)removeEventHandlerForEventClass:(Code)cls andEventID:(Code)evt { set_handler(cls, evt, nil); }
- (Descriptor)currentAppleEvent { return [NSThread currentThread].threadDictionary[currentKey]; }
- (Descriptor)currentReplyAppleEvent { return [NSThread currentThread].threadDictionary[replyKey]; }
- (AEError)dispatchRawAppleEvent:(const LocalDesc *)raw withRawReply:(LocalDesc *)reply handlerRefCon:(intptr_t)context {
    Descriptor event = from_raw(raw), answer = from_raw(reply);
    if (!event || event.descriptorType != 'aevt' || (reply && !answer)) return InvalidDesc;
    _MWAppleEventHandler *h;
    @synchronized([NSAppleEventManager class]) {
        h = [handlers[event_key(event.eventClass, event.eventID)] retain];
    }
    if (!h) return NotHandled;
    NSMutableDictionary *thread = [NSThread currentThread].threadDictionary;
    Descriptor prior = [thread[currentKey] retain], oldReply = [thread[replyKey] retain];
    AEError result = 0;
    @try {
        thread[currentKey] = event;
        thread[replyKey] = answer;
        if (h->proc) result = h->proc(raw, reply, h->context);
        else ((void (*)(id,SEL,id,id))objc_msgSend)(h->target, h->action, event, answer);
    } @finally {
        thread[currentKey] = prior;
        thread[replyKey] = oldReply;
        [prior release]; [oldReply release]; [h release];
    }
    return result;
}
@end

AEError AEInstallEventHandler(Code cls, Code evt, HandlerProc proc, intptr_t context, Boolean system) {
    if (system) return NotHandled;
    if (!proc) return BadParam;
    _MWAppleEventHandler *h = [_MWAppleEventHandler new];
    h->proc = proc; h->context = context;
    set_handler(cls, evt, h);
    [h release];
    return 0;
}
AEError AERemoveEventHandler(Code cls, Code evt, HandlerProc proc, Boolean system) {
    if (system || !proc) return HandlerNotFound;
    @synchronized([NSAppleEventManager class]) {
        _MWAppleEventHandler *h = handlers[event_key(cls, evt)];
        if (!h || h->proc != proc) return HandlerNotFound;
        [handlers removeObjectForKey:event_key(cls, evt)];
    }
    return 0;
}
AEError AECreateDesc(Code type, const void *data, long size, LocalDesc *out) {
    if (size < 0 || (size && !data)) return BadParam;
    return export_raw([NSAppleEventDescriptor descriptorWithDescriptorType:type bytes:data length:(NSUInteger)size], out);
}
AEError AECreateAppleEvent(Code cls, Code evt, const LocalDesc *target, int16_t ret, int32_t txn, LocalDesc *out) {
    Descriptor address = from_raw(target);
    if (target && target->handle && !address) return InvalidDesc;
    return export_raw([NSAppleEventDescriptor appleEventWithEventClass:cls eventID:evt targetDescriptor:address
                                                             returnID:ret transactionID:txn], out);
}
AEError AEPutParamDesc(const LocalDesc *event, Code key, const LocalDesc *param) {
    Descriptor d = from_raw(event), value = from_raw(param);
    if (!d || d.descriptorType != 'aevt' || !value) return InvalidDesc;
    [d setParamDescriptor:value forKeyword:key];
    return 0;
}
AEError AEGetParamDesc(const LocalDesc *event, Code key, Code type, LocalDesc *out) {
    Descriptor d = from_raw(event);
    if (!d || d.descriptorType != 'aevt') return InvalidDesc;
    Descriptor value = [d paramDescriptorForKeyword:key];
    if (!value) return NoSuchObject;
    if (type != '****' && value.descriptorType != type) return WrongType;
    return export_raw([[value copy] autorelease], out);
}
