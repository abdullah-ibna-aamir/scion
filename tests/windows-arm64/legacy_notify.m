/* Future requests only. No authorization request, app run loop or host alert. */
#import <Cocoa/Cocoa.h>
#import <UserNotifications/UserNotifications.h>
#include <dispatch/dispatch.h>
#include <stdio.h>

@interface NSUserNotification : NSObject <NSCopying>
@property(copy) NSString *title, *subtitle, *informativeText, *identifier, *soundName;
@property(copy) NSDictionary *userInfo;
@property(copy) NSDate *deliveryDate;
@property(readonly) NSDate *actualDeliveryDate;
@property(readonly, getter=isPresented) BOOL presented;
@end
@interface NSUserNotificationCenter : NSObject
+ (instancetype)defaultUserNotificationCenter;
@property(copy) NSArray<NSUserNotification *> *scheduledNotifications;
@property(readonly) NSArray *deliveredNotifications;
- (void)scheduleNotification:(NSUserNotification *)n;
- (void)removeScheduledNotification:(NSUserNotification *)n;
@end
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        NSUserNotificationCenter *center = [NSUserNotificationCenter defaultUserNotificationCenter];
        CHECK(center && center == [NSUserNotificationCenter defaultUserNotificationCenter]);
        NSUserNotification *note = [NSUserNotification new];
        CHECK(!note.identifier && !note.actualDeliveryDate && !note.presented);
        note.deliveryDate = [NSDate dateWithTimeIntervalSinceNow:3600];
        CHECK(note.deliveryDate.timeIntervalSinceNow > 3500);
        note.title = @"Scheduled";
        note.informativeText = @"Content";
        note.userInfo = @{@"version": @1};
        NSUserNotification *copy = [note copy];
        CHECK(copy != note && [copy.title isEqual:note.title] && !copy.subtitle);
        [center scheduleNotification:note];
        note.title = @"Modified";
        CHECK(center.scheduledNotifications.count == 1);
        CHECK([center.scheduledNotifications.firstObject.title isEqual:@"Scheduled"]);
        CHECK(!center.scheduledNotifications.firstObject.identifier);
        [center removeScheduledNotification:note];
        CHECK(!center.scheduledNotifications.count);

        copy.identifier = @"org.scion.test";
        [center scheduleNotification:copy];
        copy.title = @"Replacement";
        [center scheduleNotification:copy];
        CHECK(center.scheduledNotifications.count == 1);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block BOOL matches = NO;
        [[UNUserNotificationCenter currentNotificationCenter] getPendingNotificationRequestsWithCompletionHandler:^(NSArray *list) {
            UNNotificationRequest *r = list.firstObject;
            matches = list.count == 1 && [r.identifier isEqual:@"org.scion.test"] &&
                [r.content.title isEqual:@"Replacement"] && [r.content.body isEqual:@"Content"] &&
                [r.content.userInfo[@"version"] intValue] == 1 && !r.content.sound &&
                [(UNTimeIntervalNotificationTrigger *)r.trigger timeInterval] > 3500;
            dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
        CHECK(matches);
        center.scheduledNotifications = @[];
        CHECK(!center.scheduledNotifications.count && !center.deliveredNotifications.count);
        puts("LEGACY NOTIFY OK");
    }
    return 0;
}
