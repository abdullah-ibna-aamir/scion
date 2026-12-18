/* notify.m — UserNotifications (local notifications: always authorized; a request is delivered when its trigger fires:
 * the host shows it — a balloon/toast on Windows, notify-send on Linux — and it is written to the log) and
 * NSHapticFeedbackManager (no trackpad to drive). */
#import "internal.h"
#import <UserNotifications/UserNotifications.h>
#include <stdio.h>

/* Legacy notifications share the local UN request store. Keep optional
 * fields on a copied descriptor so absent values and caller edits survive
 * the conversion to UNNotificationContent's empty-string defaults. */
extern NSString *const NSUserNotificationDefaultSoundName;
@interface NSUserNotification : NSObject <NSCopying>
@property(copy) NSString *identifier, *title, *subtitle, *informativeText, *soundName;
@property(copy) NSString *actionButtonTitle, *otherButtonTitle, *responsePlaceholder;
@property(copy) NSDictionary *userInfo;
@property(copy) NSDate *deliveryDate, *actualDeliveryDate;
@property(copy) NSTimeZone *deliveryTimeZone;
@property(copy) NSDateComponents *deliveryRepeatInterval;
@property(copy) NSArray *additionalActions;
@property(retain) NSImage *contentImage;
@property BOOL hasActionButton, hasReplyButton;
@property(getter=isPresented) BOOL presented;
@property(copy) NSString *mwKey;
@end
@implementation NSUserNotification
- (instancetype)init {
    if ((self = [super init])) {
        _hasActionButton = YES;
        _mwKey = [[[NSUUID UUID] UUIDString] copy];
    }
    return self;
}
- (void)dealloc {
    [_identifier release]; [_title release]; [_subtitle release]; [_informativeText release]; [_soundName release];
    [_actionButtonTitle release]; [_otherButtonTitle release]; [_responsePlaceholder release]; [_userInfo release];
    [_deliveryDate release]; [_actualDeliveryDate release]; [_deliveryTimeZone release]; [_deliveryRepeatInterval release];
    [_additionalActions release]; [_contentImage release]; [_mwKey release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSUserNotification *n = [[self class] new];
    n.identifier = _identifier; n.title = _title; n.subtitle = _subtitle; n.informativeText = _informativeText;
    n.soundName = _soundName; n.userInfo = _userInfo; n.contentImage = _contentImage;
    n.deliveryDate = _deliveryDate; n.actualDeliveryDate = _actualDeliveryDate;
    n.deliveryTimeZone = _deliveryTimeZone; n.deliveryRepeatInterval = _deliveryRepeatInterval;
    n.actionButtonTitle = _actionButtonTitle; n.otherButtonTitle = _otherButtonTitle;
    n.hasActionButton = _hasActionButton; n.hasReplyButton = _hasReplyButton;
    n.additionalActions = _additionalActions; n.responsePlaceholder = _responsePlaceholder;
    n.presented = _presented; n.mwKey = _mwKey;
    return n;
}
- (NSInteger)activationType { return 0; }
- (BOOL)isRemote { return NO; }
- (id)response { return nil; }
- (id)additionalActivationAction { return nil; }
@end

@interface NSUserNotificationCenter : NSObject
@property(assign) id delegate;
+ (instancetype)defaultUserNotificationCenter;
@end
@interface NSObject (MWLegacyNotificationDelegate)
- (BOOL)userNotificationCenter:(NSUserNotificationCenter *)center shouldPresentNotification:(NSUserNotification *)note;
- (void)userNotificationCenter:(NSUserNotificationCenter *)center didDeliverNotification:(NSUserNotification *)note;
@end

/* ======================================================================= UserNotifications */
@implementation UNNotificationSound { @public NSString *_name; }
+ (UNNotificationSound *)defaultSound { return [self soundNamed:@"default"]; }
+ (instancetype)soundNamed:(NSString *)n { UNNotificationSound *s = [[self new] autorelease]; s->_name = [n copy]; return s; }
- (void)dealloc { [_name release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
@end

@implementation UNNotificationContent {
@protected
    NSString *_title, *_subtitle, *_body, *_thread, *_category; NSNumber *_badge; UNNotificationSound *_sound; NSDictionary *_info;
}
- (void)dealloc {
    [_title release]; [_subtitle release]; [_body release]; [_thread release]; [_category release];
    [_badge release]; [_sound release]; [_info release]; [super dealloc];
}
- (NSString *)title { return _title ?: @""; }
- (NSString *)subtitle { return _subtitle ?: @""; }
- (NSString *)body { return _body ?: @""; }
- (NSString *)threadIdentifier { return _thread ?: @""; }
- (NSString *)categoryIdentifier { return _category ?: @""; }
- (NSNumber *)badge { return _badge; }
- (UNNotificationSound *)sound { return _sound; }
- (NSDictionary *)userInfo { return _info ?: @{}; }
- (id)_mwCopyAs:(Class)c {
    UNNotificationContent *n = [c new];
    n->_title = [_title copy]; n->_subtitle = [_subtitle copy]; n->_body = [_body copy]; n->_thread = [_thread copy];
    n->_category = [_category copy]; n->_badge = [_badge copy]; n->_sound = [_sound retain]; n->_info = [_info copy];
    return n;
}
- (id)copyWithZone:(NSZone *)z { return [self _mwCopyAs:[UNNotificationContent class]]; }
- (id)mutableCopyWithZone:(NSZone *)z { return [self _mwCopyAs:[UNMutableNotificationContent class]]; }
@end
@implementation UNMutableNotificationContent
#define SET(name, ivar) - (void)name:(id)v { id o = ivar; ivar = [v copy]; [o release]; }
SET(setTitle, _title) SET(setSubtitle, _subtitle) SET(setBody, _body) SET(setThreadIdentifier, _thread)
SET(setCategoryIdentifier, _category) SET(setBadge, _badge) SET(setUserInfo, _info)
#undef SET
- (void)setSound:(UNNotificationSound *)s { [_sound release]; _sound = [s retain]; }
@end

@implementation UNNotificationTrigger
- (BOOL)repeats { return NO; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
@end
@implementation UNTimeIntervalNotificationTrigger { NSTimeInterval _t; BOOL _repeats; }
+ (instancetype)triggerWithTimeInterval:(NSTimeInterval)t repeats:(BOOL)r {
    UNTimeIntervalNotificationTrigger *x = [[self new] autorelease]; x->_t = t; x->_repeats = r; return x;
}
- (NSTimeInterval)timeInterval { return _t; }
- (BOOL)repeats { return _repeats; }
@end

@implementation UNNotificationRequest {
    NSString *_id; UNNotificationContent *_content; UNNotificationTrigger *_trigger;
    @public NSUserNotification *_legacy;
}
+ (instancetype)requestWithIdentifier:(NSString *)i content:(UNNotificationContent *)c trigger:(UNNotificationTrigger *)t {
    UNNotificationRequest *r = [[self new] autorelease];
    r->_id = [i copy]; r->_content = [c copy]; r->_trigger = [t retain];
    return r;
}
- (void)dealloc { [_id release]; [_content release]; [_trigger release]; [_legacy release]; [super dealloc]; }
- (NSString *)identifier { return _id; }
- (UNNotificationContent *)content { return _content; }
- (UNNotificationTrigger *)trigger { return _trigger; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
@end
@implementation UNNotification { NSDate *_date; UNNotificationRequest *_request; }
- (instancetype)_mwInitWithRequest:(UNNotificationRequest *)r { if ((self = [super init])) { _request = [r retain]; _date = [NSDate new]; } return self; }
- (void)dealloc { [_date release]; [_request release]; [super dealloc]; }
- (NSDate *)date { return _date; }
- (UNNotificationRequest *)request { return _request; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
@end

@implementation UNNotificationSettings
- (UNAuthorizationStatus)authorizationStatus { return UNAuthorizationStatusAuthorized; }
- (UNNotificationSetting)soundSetting { return UNNotificationSettingEnabled; }
- (UNNotificationSetting)badgeSetting { return UNNotificationSettingEnabled; }
- (UNNotificationSetting)alertSetting { return UNNotificationSettingEnabled; }
- (UNNotificationSetting)notificationCenterSetting { return UNNotificationSettingEnabled; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
@end

/* completion handlers run on a background queue, as Apple's do */
static void mw_later(void (^b)(void)) { dispatch_async(dispatch_get_global_queue(0, 0), b); }
@implementation UNUserNotificationCenter { NSMutableArray *_pending, *_delivered; id _delegate; }
@synthesize delegate = _delegate;
+ (UNUserNotificationCenter *)currentNotificationCenter {
    static UNUserNotificationCenter *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [self new]; c->_pending = [NSMutableArray new]; c->_delivered = [NSMutableArray new]; });
    return c;
}
- (void)requestAuthorizationWithOptions:(UNAuthorizationOptions)o completionHandler:(void (^)(BOOL, NSError *))h {
    if (h) { h = [[h copy] autorelease]; mw_later(^{ h(YES, nil); }); }
}
- (void)getNotificationSettingsWithCompletionHandler:(void (^)(UNNotificationSettings *))h {
    if (h) { h = [[h copy] autorelease]; mw_later(^{ h([[UNNotificationSettings new] autorelease]); }); }
}
- (void)_mwDeliver:(UNNotificationRequest *)r {
    @synchronized (self) {
        if (![_pending containsObject:r]) return;   /* removed before it fired */
        [_pending removeObject:r];
        UNNotification *n = [[UNNotification alloc] _mwInitWithRequest:r];
        if (r->_legacy) r->_legacy.actualDeliveryDate = n.date;
        [_delivered addObject:n]; [n release];
    }
    NSUserNotificationCenter *legacy = r->_legacy ? [NSUserNotificationCenter defaultUserNotificationCenter] : nil;
    id delegate = legacy.delegate;
    BOOL present = !legacy || ![NSApp isActive] ||
        ([delegate respondsToSelector:@selector(userNotificationCenter:shouldPresentNotification:)] &&
         [delegate userNotificationCenter:legacy shouldPresentNotification:r->_legacy]);
    if (present) {
        BOOL shown = [self _mwPresent:r.content];
        if (legacy) r->_legacy.presented = shown;
    }
    if ([delegate respondsToSelector:@selector(userNotificationCenter:didDeliverNotification:)])
        [delegate userNotificationCenter:legacy didDeliverNotification:r->_legacy];
}
- (BOOL)_mwPresent:(UNNotificationContent *)c {
    fprintf(stderr, "[notification] %s%s%s%s%s\n", c.title.UTF8String, c.subtitle.length ? " — " : "", c.subtitle.UTF8String,
            c.body.length ? ": " : "", c.body.UTF8String);
    NSString *body = c.subtitle.length ? [NSString stringWithFormat:@"%@\n%@", c.subtitle, c.body] : c.body;
    NSString *app = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"] ?: [[NSProcessInfo processInfo] processName];
    return ui(UI_NOTIFY, U(c.title.UTF8String), U(body.UTF8String), U(app.UTF8String), 0, 0) > 0;
}
- (NSArray *)_mwLegacyNotifications:(BOOL)delivered {
    NSMutableArray *list = [NSMutableArray array];
    @synchronized (self) {
        for (id obj in (delivered ? _delivered : _pending)) {
            UNNotificationRequest *r = delivered ? [(UNNotification *)obj request] : obj;
            if (r->_legacy) [list addObject:[[r->_legacy copy] autorelease]];
        }
    }
    return [[list copy] autorelease];
}
- (void)_mwRemoveLegacyKey:(NSString *)key delivered:(BOOL)delivered {
    @synchronized (self) {
        NSMutableArray *list = delivered ? _delivered : _pending;
        for (NSUInteger i = list.count; i; --i) {
            id obj = list[i-1];
            UNNotificationRequest *r = delivered ? [(UNNotification *)obj request] : obj;
            if (r->_legacy && (!key || [key isEqual:r.identifier])) [list removeObjectAtIndex:i-1];
        }
    }
}
- (void)addNotificationRequest:(UNNotificationRequest *)r withCompletionHandler:(void (^)(NSError *))h {
    @synchronized (self) {   /* a request with the same identifier replaces the pending one */
        for (UNNotificationRequest *p in [[_pending copy] autorelease]) if ([p.identifier isEqual:r.identifier]) [_pending removeObject:p];
        [_pending addObject:r];
    }
    NSTimeInterval t = [r.trigger isKindOfClass:[UNTimeIntervalNotificationTrigger class]] ? ((UNTimeIntervalNotificationTrigger *)r.trigger).timeInterval : 0;
    [r retain];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self _mwDeliver:r]; [r release]; });
    if (h) { h = [[h copy] autorelease]; mw_later(^{ h(nil); }); }
}
- (void)getPendingNotificationRequestsWithCompletionHandler:(void (^)(NSArray *))h {
    NSArray *a; @synchronized (self) { a = [[_pending copy] autorelease]; }
    h = [[h copy] autorelease]; mw_later(^{ h(a); });
}
- (void)getDeliveredNotificationsWithCompletionHandler:(void (^)(NSArray *))h {
    NSArray *a; @synchronized (self) { a = [[_delivered copy] autorelease]; }
    h = [[h copy] autorelease]; mw_later(^{ h(a); });
}
- (void)removePendingNotificationRequestsWithIdentifiers:(NSArray *)ids {
    @synchronized (self) { [_pending filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(UNNotificationRequest *r, NSDictionary *b) { return ![ids containsObject:r.identifier]; }]]; }
}
- (void)removeAllPendingNotificationRequests { @synchronized (self) { [_pending removeAllObjects]; } }
- (void)removeDeliveredNotificationsWithIdentifiers:(NSArray *)ids {
    @synchronized (self) { [_delivered filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(UNNotification *n, NSDictionary *b) { return ![ids containsObject:n.request.identifier]; }]]; }
}
- (void)removeAllDeliveredNotifications { @synchronized (self) { [_delivered removeAllObjects]; } }
- (void)setNotificationCategories:(NSSet *)c { }
- (void)setBadgeCount:(NSInteger)n withCompletionHandler:(void (^)(NSError *))h {
    /* ponytail: no Dock badge to set */
    if (h) { h = [[h copy] autorelease]; mw_later(^{ h(nil); }); }
}
@end

@implementation NSUserNotificationCenter
+ (instancetype)defaultUserNotificationCenter {
    static NSUserNotificationCenter *center;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ center = [self new]; });
    return center;
}
- (void)_mwSubmit:(NSUserNotification *)n scheduled:(BOOL)scheduled {
    if (!n) return;
    UNMutableNotificationContent *c = [[UNMutableNotificationContent new] autorelease];
    c.title = n.title; c.subtitle = n.subtitle; c.body = n.informativeText; c.userInfo = n.userInfo;
    if (n.soundName) c.sound = [n.soundName isEqual:NSUserNotificationDefaultSoundName] ?
        [UNNotificationSound defaultSound] : [UNNotificationSound soundNamed:n.soundName];
    NSTimeInterval delay = scheduled ? [n.deliveryDate timeIntervalSinceNow] : 0;
    if (!isfinite(delay) || delay >= (double)INT64_MAX / NSEC_PER_SEC) return;
    UNNotificationTrigger *trigger = delay > 0 ? [UNTimeIntervalNotificationTrigger triggerWithTimeInterval:delay repeats:NO] : nil;
    UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:n.identifier ?: n.mwKey content:c trigger:trigger];
    request->_legacy = [n copy];
    request->_legacy.actualDeliveryDate = nil;
    request->_legacy.presented = NO;
    [[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:request withCompletionHandler:nil];
}
- (void)scheduleNotification:(NSUserNotification *)n { [self _mwSubmit:n scheduled:YES]; }
- (void)deliverNotification:(NSUserNotification *)n { [self _mwSubmit:n scheduled:NO]; }
- (NSArray *)scheduledNotifications { return [[UNUserNotificationCenter currentNotificationCenter] _mwLegacyNotifications:NO]; }
- (NSArray *)deliveredNotifications { return [[UNUserNotificationCenter currentNotificationCenter] _mwLegacyNotifications:YES]; }
- (void)removeScheduledNotification:(NSUserNotification *)n {
    if (n) [[UNUserNotificationCenter currentNotificationCenter] _mwRemoveLegacyKey:n.identifier ?: n.mwKey delivered:NO];
}
- (void)removeDeliveredNotification:(NSUserNotification *)n {
    if (n) [[UNUserNotificationCenter currentNotificationCenter] _mwRemoveLegacyKey:n.identifier ?: n.mwKey delivered:YES];
}
- (void)setScheduledNotifications:(NSArray *)notifications {
    [[UNUserNotificationCenter currentNotificationCenter] _mwRemoveLegacyKey:nil delivered:NO];
    for (NSUserNotification *note in notifications) [self scheduleNotification:note];
}
- (void)removeAllDeliveredNotifications {
    [[UNUserNotificationCenter currentNotificationCenter] _mwRemoveLegacyKey:nil delivered:YES];
}
@end

/* tests: the last notification the host was asked to show, "title\nbody" */
int mw_notify_test_last(char *buf, int cap) { return (int)ui(UI_TEST, 6, U(buf), (uint64_t)cap, 0, 0); }

/* ======================================================================= NSHapticFeedbackManager */
@interface _MWHapticPerformer : NSObject <NSHapticFeedbackPerformer> @end
@implementation _MWHapticPerformer
- (void)performFeedbackPattern:(NSHapticFeedbackPattern)p performanceTime:(NSHapticFeedbackPerformanceTime)t { }
@end
@implementation NSHapticFeedbackManager
+ (id<NSHapticFeedbackPerformer>)defaultPerformer { static _MWHapticPerformer *p; if (!p) p = [_MWHapticPerformer new]; return p; }
@end
