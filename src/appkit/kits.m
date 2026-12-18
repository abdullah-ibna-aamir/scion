/* kits.m — small pieces of frameworks with no hardware behind them here: CoreBluetooth (the central manager reports
 * Bluetooth as unsupported), IOBluetooth (no paired devices) and SpriteKit's SKKeyframeSequence (interpolation of
 * numbers, used on its own for charts) and Intents' base classes. */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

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
