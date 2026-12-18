/* kits.m — small pieces of frameworks with no hardware behind them here: CoreBluetooth (the central manager reports
 * Bluetooth as unsupported), IOBluetooth (no paired devices) and SpriteKit's SKKeyframeSequence (interpolation of
 * numbers, used on its own for charts) and Intents' base classes. */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/CAMetalLayer.h>
#import <objc/runtime.h>
#include <math.h>
#include "surface.inc"

/* StoreKit clients register their observers during startup. The host has
 * no App Store account, payment backend, or transactions to deliver. */
@interface SKPaymentQueue : NSObject
@end
@implementation SKPaymentQueue { NSHashTable *_observers; }
+ (instancetype)defaultQueue {
    static SKPaymentQueue *queue;
    @synchronized(self) { if (!queue) queue = [SKPaymentQueue new]; }
    return queue;
}
+ (BOOL)canMakePayments { return NO; }
- (id)init {
    if ((self = [super init])) _observers = [[NSHashTable weakObjectsHashTable] retain];
    return self;
}
- (void)addTransactionObserver:(id)observer {
    if (observer) @synchronized(self) { [_observers addObject:observer]; }
}
- (void)removeTransactionObserver:(id)observer {
    if (observer) @synchronized(self) { [_observers removeObject:observer]; }
}
- (NSArray *)transactionObservers {
    @synchronized(self) { return [_observers allObjects]; }
}
- (NSArray *)transactions { return [NSArray array]; }
- (id)storefront { return nil; }
- (void)dealloc { [_observers release]; [super dealloc]; }
@end

static char layerMaskKey, autoresizeKey;
static void resize_axis(CGFloat *start, CGFloat *size, CGFloat before, CGFloat after, unsigned mask) {
    if (!mask || before == after) return;
    CGFloat a = (mask & 1) ? fmax(0,*start) : 0;
    CGFloat b = (mask & 2) ? fmax(0,*size) : 0;
    CGFloat c = (mask & 4) ? fmax(0,before - *start - *size) : 0;
    if (a+b+c == 0) { a = !!(mask & 1); b = !!(mask & 2); c = !!(mask & 4); }
    CGFloat delta = (after-before)/(a+b+c);
    *start += a * delta;
    *size = fmax(0,*size + b * delta);
}
@implementation CALayer (AppKitSizing)
- (unsigned)autoresizingMask { return [objc_getAssociatedObject(self,&layerMaskKey) unsignedIntValue]; }
- (void)setAutoresizingMask:(unsigned)mask {
    objc_setAssociatedObject(self,&layerMaskKey,@(mask),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)autoresizesSublayers {
    id value = objc_getAssociatedObject(self,&autoresizeKey);
    return value ? [value boolValue] : YES;
}
- (void)setAutoresizesSublayers:(BOOL)enabled {
    objc_setAssociatedObject(self,&autoresizeKey,@(enabled),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)resizeWithOldSuperlayerSize:(CGSize)size {
    if (!self.superlayer) return;
    CGSize now = self.superlayer.bounds.size;
    CGRect rect = self.frame;
    unsigned mask = [self autoresizingMask];
    resize_axis(&rect.origin.x,&rect.size.width,size.width,now.width,mask & 7);
    resize_axis(&rect.origin.y,&rect.size.height,size.height,now.height,(mask >> 3) & 7);
    self.frame = rect;
}
- (void)resizeSublayersWithOldSize:(CGSize)size {
    if ([self autoresizesSublayers]) for (CALayer *child in self.sublayers) [child resizeWithOldSuperlayerSize:size];
}
@end

NSString *const kCATransactionDisableActions = @"disableActions";
NSString *const kCATransactionAnimationDuration = @"animationDuration";
NSString *const kCAGravityTopLeft = @"topLeft";

void *_Block_copy(const void *);
void _Block_release(const void *);

/* Scion currently discovers its Metal devices once per process. Expose
 * that real snapshot and retain an observer until its explicit removal.
 * With no backend the snapshot is empty and there are no device events. */
extern NSArray *MTLCopyAllDevices(void);
NSString *const MTLCommonCounterSetTimestamp = @"timestamp";
NSString *const MTLCommonCounterTimestamp = @"timestamp";
@interface MWDeviceObserver : NSObject {
@public void *handler;
}
@end
@implementation MWDeviceObserver
- (void)dealloc { if (handler) _Block_release(handler); [super dealloc]; }
@end
static NSMutableArray *deviceObservers;
NSArray *MTLCopyAllDevicesWithObserver(id *observer, void (^change)(id,NSString *)) {
    if (observer) {
        *observer = nil;
        if (change) {
            MWDeviceObserver *entry = [[MWDeviceObserver new] autorelease];
            entry->handler = _Block_copy(change);
            @synchronized([MWDeviceObserver class]) {
                if (!deviceObservers) deviceObservers = [NSMutableArray new];
                [deviceObservers addObject:entry];
                *observer = entry;
            }
        }
    }
    return MTLCopyAllDevices();
}
void MTLRemoveDeviceObserver(id observer) {
    if (!observer) return;
    @synchronized([MWDeviceObserver class]) {
        [deviceObservers removeObjectIdenticalTo:observer];
    }
}
@interface MWCommitHandler : NSObject {
@public
    unsigned phase;
    void (^invoke)(void);
}
@end
@implementation MWCommitHandler
- (void)dealloc { if (invoke) _Block_release(invoke); [super dealloc]; }
@end
static char commitKey;
static NSMutableArray *handlers(id frame) {
    return objc_getAssociatedObject(frame, &commitKey);
}
/* Snapshot before calling user code. A handler may schedule work for a
 * later transaction or reenter the run loop. Keep callbacks off the
 * dictionary so a nested begin inherits settings only. */
static void finish_frame(NSMutableArray *stack, void (*draw)(void)) {
    id frame = stack.lastObject;
    NSArray *pending = [handlers(frame) retain];
    objc_setAssociatedObject(frame, &commitKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (stack.count > 1) [stack removeLastObject];
    else [frame removeAllObjects];
    @try {
        for (unsigned phase = 0; phase < 3; ++phase) {
            if (phase == 2 && draw) draw();
            for (MWCommitHandler *h in pending)
                if (h->phase == phase) h->invoke();
        }
    } @finally { [pending release]; }
}

/* The bundled Metal shim draws synchronously. Preserve the per-thread
 * transaction state around nested drawing calls in AppKit. */
static NSMutableArray *transactions(void) {
    NSMutableDictionary *local = [NSThread currentThread].threadDictionary;
    NSMutableArray *stack = local[@"Scion.CATransaction.stack"];
    if (!stack) {
        stack = [NSMutableArray array];
        [stack addObject:[NSMutableDictionary dictionary]];
        local[@"Scion.CATransaction.stack"] = stack;
    }
    return stack;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"
@implementation CATransaction (AppKitTransactions)
+ (void)begin {
    NSMutableArray *stack = transactions();
    [stack addObject:[[stack.lastObject mutableCopy] autorelease]];
}
+ (void)commit {
    finish_frame(transactions(), NULL);
}
+ (void)addCommitHandler:(void (^)(void))block forPhase:(unsigned)phase {
    if (!block || phase > 2) return;
    id frame = transactions().lastObject;
    NSMutableArray *pending = handlers(frame);
    if (!pending) {
        pending = [NSMutableArray array];
        objc_setAssociatedObject(frame, &commitKey, pending, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    MWCommitHandler *h = [MWCommitHandler new];
    h->invoke = _Block_copy(block);
    h->phase = phase;
    if (h->invoke) [pending addObject:h];
    [h release];
}
+ (void)flush { if (transactions().count == 1) [self commit]; }
+ (void)setValue:(id)value forKey:(NSString *)key {
    if (!key) return;
    NSMutableDictionary *frame = transactions().lastObject;
    if (value) [frame setObject:value forKey:key]; else [frame removeObjectForKey:key];
}
+ (id)valueForKey:(NSString *)key { return [transactions().lastObject objectForKey:key]; }
+ (void)setDisableActions:(BOOL)disabled { [self setValue:@(disabled) forKey:kCATransactionDisableActions]; }
+ (BOOL)disableActions { return [[self valueForKey:kCATransactionDisableActions] boolValue]; }
+ (void)setAnimationDuration:(CFTimeInterval)seconds { [self setValue:@(seconds) forKey:kCATransactionAnimationDuration]; }
+ (CFTimeInterval)animationDuration {
    NSNumber *value = [self valueForKey:kCATransactionAnimationDuration];
    return value ? value.doubleValue : .25;
}
@end
#pragma clang diagnostic pop

void mw_transaction_update(void (*draw)(void)) {
    NSMutableArray *stack = [NSThread currentThread].threadDictionary[@"Scion.CATransaction.stack"];
    if (stack.count == 1 && ([stack.lastObject count] || [handlers(stack.lastObject) count]))
        finish_frame(stack, draw);
    else draw();
}

/* Keep the layer tree intact. A foreign Core Animation context ID does
 * not grant access to a remote Windows surface. */
@interface CALayerHost : CALayer
@property unsigned int contextId;
@end
@implementation CALayerHost
@end

/* CGL discovery on a host with no CGL renderer. A Windows HGLRC cannot
 * serve as a macOS OpenGL context. Return an unavailable format instead
 * of leaving the application without a framework discovery entry point. */
enum { CGLBadFormat=10002, CGLBadRenderer=10003, CGLBadContext=10004,
       CGLBadDisplay=10006, CGLBadAddress=10014 };
int CGLQueryRendererInfo(unsigned mask, void **info, int *count) {
    if (!count || !info) return CGLBadAddress;
    *count = 0; *info = NULL;
    return CGLBadDisplay;
}
int CGLChoosePixelFormat(const int *attributes, void **format, int *count) {
    if (!format || !count) return CGLBadAddress;
    *format = NULL; *count = 0;
    return CGLBadFormat;
}
int CGLCreateContext(void *format, void *share, void **context) {
    if (!context) return CGLBadAddress;
    *context = NULL;
    return CGLBadFormat;
}
void *CGLGetCurrentContext(void) { return NULL; }
int CGLSetCurrentContext(void *context) { return context ? CGLBadContext : 0; }
const char *CGLErrorString(int error) {
    switch (error) {
    case 0: return "no error";
    case CGLBadFormat: return "no supported CGL pixel format";
    case CGLBadRenderer: return "invalid CGL renderer";
    case CGLBadContext: return "invalid CGL context";
    case CGLBadDisplay: return "no CGL display";
    case CGLBadAddress: return "invalid CGL address";
    default: return "unknown CGL error";
    }
}

/* AVFoundation device discovery. Scion has no camera/microphone capture
 * bridge or TCC grant. A discovery session has no available devices and
 * an access request completes with false. No host sensors are opened. */
NSString *const AVMediaTypeVideo = @"vide", *const AVMediaTypeAudio = @"soun";
NSString *const AVMediaTypeMuxed = @"muxx";
NSString *const AVCaptureDeviceTypeBuiltInWideAngleCamera = @"AVCaptureDeviceTypeBuiltInWideAngleCamera";
NSString *const AVCaptureDeviceTypeExternalUnknown = @"AVCaptureDeviceTypeExternalUnknown";
NSString *const AVCaptureDeviceWasConnectedNotification = @"AVCaptureDeviceWasConnectedNotification";
NSString *const AVCaptureDeviceWasDisconnectedNotification = @"AVCaptureDeviceWasDisconnectedNotification";
NSString *const AVCaptureSessionRuntimeErrorNotification = @"AVCaptureSessionRuntimeErrorNotification";
NSString *const AVCaptureSessionErrorKey = @"AVCaptureSessionErrorKey";

@interface AVCaptureDevice : NSObject @end
@implementation AVCaptureDevice
+ (NSArray *)devices { return @[]; }
+ (NSArray *)devicesWithMediaType:(NSString *)type { return @[]; }
+ (id)defaultDeviceWithMediaType:(NSString *)type { return nil; }
+ (id)defaultDeviceWithDeviceType:(NSString *)device mediaType:(NSString *)type position:(NSInteger)position { return nil; }
+ (id)deviceWithUniqueID:(NSString *)name { return nil; }
+ (NSInteger)authorizationStatusForMediaType:(NSString *)type { return 1; /* restricted */ }
+ (void)requestAccessForMediaType:(NSString *)type completionHandler:(void (^)(BOOL))handler {
    if (handler) [[NSOperationQueue mainQueue] addOperationWithBlock:^{ handler(NO); }];
}
@end

@interface AVCaptureDeviceDiscoverySession : NSObject @end
@implementation AVCaptureDeviceDiscoverySession
+ (id)discoverySessionWithDeviceTypes:(NSArray *)types mediaType:(NSString *)media position:(NSInteger)position {
    return [[[self alloc] init] autorelease];
}
- (NSArray *)devices { return @[]; }
- (NSArray *)supportedMultiCamDeviceSets { return @[]; }
@end

/* ======================================================================= CoreBluetooth */
@interface CBManager : NSObject
@property (readonly) NSInteger state, authorization;
@end
@implementation CBManager
- (NSInteger)state { return 2; }            /* CBManagerStateUnsupported */
- (NSInteger)authorization { return 3; }    /* CBManagerAuthorizationAllowedAlways */
+ (NSInteger)authorization { return 3; }
@end
@interface CBCentralManager : CBManager
@property (assign) id delegate;
@end
@implementation CBCentralManager
- (instancetype)initWithDelegate:(id)d queue:(dispatch_queue_t)q options:(NSDictionary *)o {
    if (!(self = [super init])) return nil;
    self.delegate = d;
    [self retain];
    dispatch_async(q ?: dispatch_get_main_queue(), ^{   /* the first (and only) state change */
        id dl = self.delegate;
        if ([dl respondsToSelector:@selector(centralManagerDidUpdateState:)]) [dl performSelector:@selector(centralManagerDidUpdateState:) withObject:self];
        [self release];
    });
    return self;
}
- (instancetype)initWithDelegate:(id)d queue:(dispatch_queue_t)q { return [self initWithDelegate:d queue:q options:nil]; }
- (instancetype)init { return [self initWithDelegate:nil queue:nil options:nil]; }
- (BOOL)isScanning { return NO; }
- (void)scanForPeripheralsWithServices:(NSArray *)s options:(NSDictionary *)o { }
- (void)stopScan { }
- (void)connectPeripheral:(id)p options:(NSDictionary *)o { }
- (void)cancelPeripheralConnection:(id)p { }
- (NSArray *)retrieveConnectedPeripheralsWithServices:(NSArray *)s { return @[]; }
- (NSArray *)retrievePeripheralsWithIdentifiers:(NSArray *)i { return @[]; }
@end
@interface CBUUID : NSObject <NSCopying>
@end
@implementation CBUUID { NSData *_data; }
+ (CBUUID *)UUIDWithData:(NSData *)d { CBUUID *u = [[self new] autorelease]; u->_data = [d copy]; return u; }
/* "180F" or "0x180F" (16-bit), "XXXXXXXX" (32-bit) or a full UUID */
+ (CBUUID *)UUIDWithString:(NSString *)s {
    NSString *h = [[[s stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString] stringByReplacingOccurrencesOfString:@"0x" withString:@""];
    NSMutableData *d = [NSMutableData data];
    for (NSUInteger i = 0; i + 1 < h.length; i += 2) { unsigned char b = (unsigned char)strtoul([[h substringWithRange:NSMakeRange(i, 2)] UTF8String], 0, 16); [d appendBytes:&b length:1]; }
    return [self UUIDWithData:d];
}
+ (CBUUID *)UUIDWithNSUUID:(NSUUID *)u { uuid_t b; [u getUUIDBytes:b]; return [self UUIDWithData:[NSData dataWithBytes:b length:16]]; }
- (void)dealloc { [_data release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSData *)data { return _data; }
- (NSString *)UUIDString {
    NSMutableString *s = [NSMutableString string];
    const unsigned char *b = _data.bytes;
    for (NSUInteger i = 0; i < _data.length; i++) [s appendFormat:@"%s%02X", _data.length == 16 && (i == 4 || i == 6 || i == 8 || i == 10) ? "-" : "", b[i]];
    return s;
}
- (NSString *)description { return [self UUIDString]; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[CBUUID class]] && [_data isEqual:((CBUUID *)o)->_data]; }
- (NSUInteger)hash { return _data.hash; }
@end
/* what a central would hand back; none ever arrive */
@interface CBPeer : NSObject @end
@implementation CBPeer
- (NSUUID *)identifier { return nil; }
@end
@interface CBPeripheral : CBPeer @end
@implementation CBPeripheral
- (NSString *)name { return nil; }
- (NSArray *)services { return nil; }
- (NSInteger)state { return 0; }
- (void)discoverServices:(NSArray *)s { }
- (void)discoverCharacteristics:(NSArray *)c forService:(id)s { }
- (void)readValueForCharacteristic:(id)c { }
- (void)setNotifyValue:(BOOL)v forCharacteristic:(id)c { }
@end
@interface CBAttribute : NSObject @end
@implementation CBAttribute
- (CBUUID *)UUID { return nil; }
@end
@interface CBService : CBAttribute @end
@implementation CBService
- (NSArray *)characteristics { return nil; }
- (id)peripheral { return nil; }
@end
@interface CBCharacteristic : CBAttribute @end
@implementation CBCharacteristic
- (NSData *)value { return nil; }
- (id)service { return nil; }
@end

/* ======================================================================= IOBluetooth */
@interface IOBluetoothDevice : NSObject @end
@implementation IOBluetoothDevice
+ (NSArray *)pairedDevices { return @[]; }
+ (NSArray *)recentDevices:(NSUInteger)n { return @[]; }
- (BOOL)isConnected { return NO; }
- (BOOL)isPaired { return NO; }
- (NSString *)name { return nil; }
- (NSString *)nameOrAddress { return nil; }
- (NSString *)addressString { return nil; }
@end

/* ======================================================================= SpriteKit: SKKeyframeSequence */
/* interpolation: linear 1, spline 2 (cubic Hermite, finite-difference slopes), step 3; repeat: clamp 1, loop 2.
 * Values that are not numbers are stepped. */
@interface SKKeyframeSequence : NSObject <NSCopying>
@property NSInteger interpolationMode, repeatMode;
@end
@implementation SKKeyframeSequence { NSMutableArray *_v, *_t; }
@synthesize interpolationMode, repeatMode;
- (instancetype)initWithKeyframeValues:(NSArray *)v times:(NSArray *)t {
    if (!(self = [super init])) return nil;
    _v = [v mutableCopy] ?: [NSMutableArray new]; _t = [t mutableCopy] ?: [NSMutableArray new];
    interpolationMode = 1; repeatMode = 1;
    return self;
}
- (instancetype)initWithCapacity:(NSUInteger)n { return [self initWithKeyframeValues:@[] times:@[]]; }
- (instancetype)init { return [self initWithCapacity:0]; }
- (void)dealloc { [_v release]; [_t release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z {
    SKKeyframeSequence *c = [[SKKeyframeSequence alloc] initWithKeyframeValues:_v times:_t];
    c.interpolationMode = interpolationMode; c.repeatMode = repeatMode;
    return c;
}
- (NSUInteger)count { return MIN(_v.count, _t.count); }
- (void)addKeyframeValue:(id)v time:(CGFloat)t { [_v addObject:v]; [_t addObject:@(t)]; }
- (void)removeLastKeyframe { if (self.count) { [_v removeLastObject]; [_t removeLastObject]; } }
- (void)removeKeyframeAtIndex:(NSUInteger)i { [_v removeObjectAtIndex:i]; [_t removeObjectAtIndex:i]; }
- (void)setKeyframeValue:(id)v forIndex:(NSUInteger)i { _v[i] = v; }
- (void)setKeyframeTime:(CGFloat)t forIndex:(NSUInteger)i { _t[i] = @(t); }
- (void)setKeyframeValue:(id)v time:(CGFloat)t forIndex:(NSUInteger)i { _v[i] = v; _t[i] = @(t); }
- (id)getKeyframeValueForIndex:(NSUInteger)i { return _v[i]; }
- (CGFloat)getKeyframeTimeForIndex:(NSUInteger)i { return [_t[i] doubleValue]; }
- (id)sampleAtTime:(CGFloat)x {
    NSUInteger n = self.count;
    if (!n) return nil;
    double t0 = [_t[0] doubleValue], tn = [_t[n - 1] doubleValue];
    if (repeatMode == 2 && tn > t0) { x = fmod(x - t0, tn - t0); if (x < 0) x += tn - t0; x += t0; }
    if (x <= t0) return _v[0];
    if (x >= tn) return _v[n - 1];
    NSUInteger k = 0;
    while (k + 2 < n && [_t[k + 1] doubleValue] <= x) k++;
    double ta = [_t[k] doubleValue], tb = [_t[k + 1] doubleValue];
    if (interpolationMode == 3 || ![_v[k] isKindOfClass:[NSNumber class]] || ![_v[k + 1] isKindOfClass:[NSNumber class]]) return _v[k];
    double a = [_v[k] doubleValue], b = [_v[k + 1] doubleValue], u = tb > ta ? (x - ta) / (tb - ta) : 0;
    if (interpolationMode != 2) return @(a + (b - a) * u);
    /* slopes at a and b from their neighbours, scaled to this interval */
    double (^val)(NSUInteger) = ^double(NSUInteger i) { return [_v[i] doubleValue]; };
    double (^tim)(NSUInteger) = ^double(NSUInteger i) { return [_t[i] doubleValue]; };
    NSUInteger p = k ? k - 1 : k, q = k + 2 < n ? k + 2 : k + 1;
    double ma = tim(k + 1) > tim(p) ? (val(k + 1) - val(p)) / (tim(k + 1) - tim(p)) * (tb - ta) : 0;
    double mb = tim(q) > tim(k) ? (val(q) - val(k)) / (tim(q) - tim(k)) * (tb - ta) : 0;
    double u2 = u * u, u3 = u2 * u;
    return @((2 * u3 - 3 * u2 + 1) * a + (u3 - 2 * u2 + u) * ma + (-2 * u3 + 3 * u2) * b + (u3 - u2) * mb);
}
@end

/* ======================================================================= Intents */
/* the base classes of the intents Xcode generates for widget configurations; nothing here runs them */
@interface INIntent : NSObject <NSCopying, NSSecureCoding> @end
@implementation INIntent
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)c { return [self init]; }
- (void)encodeWithCoder:(NSCoder *)c { }
- (id)copyWithZone:(NSZone *)z { return [[[self class] alloc] init]; }
- (NSString *)identifier { return nil; }
- (NSString *)intentDescription { return nil; }
@end
@interface INIntentResponse : NSObject <NSCopying, NSSecureCoding> @end
@implementation INIntentResponse
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)c { return [self init]; }
- (void)encodeWithCoder:(NSCoder *)c { }
- (id)copyWithZone:(NSZone *)z { return [[[self class] alloc] init]; }
- (id)userActivity { return nil; }
@end
