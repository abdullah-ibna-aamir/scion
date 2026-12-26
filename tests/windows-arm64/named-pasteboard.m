/* Public AppKit compatibility fixture, entirely application-local.
 * Never opens the general pasteboard or reads/writes the host clipboard,
 * files, external URLs, user input or other applications. */
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #__VA_ARGS__); return 1; } \
                       printf("PASS %d: %s\n", __LINE__, #__VA_ARGS__); } while (0)

int main(void) {
    @autoreleasepool {
        NSPasteboard *a = [NSPasteboard pasteboardWithName:@"org.scion.fixture.named-pasteboard.a"];
        NSPasteboard *b = [NSPasteboard pasteboardWithName:@"org.scion.fixture.named-pasteboard.b"];
        NSString *text = NSPasteboardTypeString;
        NSString *binary = @"org.scion.fixture.binary";
        NSString *plist = @"org.scion.fixture.property-list";
        CHECK(a && b && a != b);
        CHECK(a == [NSPasteboard pasteboardWithName:@"org.scion.fixture.named-pasteboard.a"]);
        NSInteger oldCount = a.changeCount;
        NSInteger cleared = [a clearContents];
        [b clearContents];
        CHECK(cleared > oldCount && a.changeCount == cleared);
        CHECK(a.types.count == 0 && a.pasteboardItems.count == 0);
        CHECK(![a dataForType:text] && ![a stringForType:text]);
        CHECK([a writeObjects:@[@"alpha", @"βeta", @""]]);
        CHECK(a.pasteboardItems.count == 3);
        CHECK([a.types isEqualToArray:@[text]]);
        CHECK([[a stringForType:text] isEqualToString:@"alpha\nβeta\n"]);
        CHECK([[a dataForType:text] isEqualToData:[@"alpha\nβeta\n" dataUsingEncoding:NSUTF8StringEncoding]]);
        CHECK([[a.pasteboardItems[0] stringForType:text] isEqualToString:@"alpha"]);
        CHECK([[a.pasteboardItems[1] stringForType:text] isEqualToString:@"βeta"]);
        CHECK([[a.pasteboardItems[2] stringForType:text] isEqualToString:@""]);
        CHECK([[a readObjectsForClasses:@[[NSString class]] options:@{}] isEqualToArray:@[@"alpha", @"βeta", @""]]);
        CHECK([a canReadObjectForClasses:@[[NSString class]] options:@{}]);
        CHECK(![a canReadObjectForClasses:@[[NSNumber class]] options:@{}]);
        CHECK([a readObjectsForClasses:@[[NSNumber class]] options:@{}].count == 0);
        CHECK([a readObjectsForClasses:@[] options:@{}].count == 0);
        CHECK([[a readObjectsForClasses:@[[NSPasteboardItem class], [NSString class]] options:@{}][0] isKindOfClass:[NSPasteboardItem class]]);
        CHECK([[a readObjectsForClasses:@[[NSString class], [NSPasteboardItem class]] options:@{}][0] isKindOfClass:[NSString class]]);
        CHECK(b.types.count == 0 && b.pasteboardItems.count == 0);
        CHECK([b setString:@"other board" forType:text]);
        CHECK([[b stringForType:text] isEqualToString:@"other board"]);
        CHECK([[a stringForType:text] isEqualToString:@"alpha\nβeta\n"]);
        CHECK([a writeObjects:@[@"delta"]]);
        CHECK(a.pasteboardItems.count == 4);
        CHECK([[a stringForType:text] isEqualToString:@"alpha\nβeta\n\ndelta"]);
        CHECK([a setString:@"new first" forType:text]);
        CHECK(a.pasteboardItems.count == 4);
        CHECK([[a stringForType:text] isEqualToString:@"new first\nβeta\n\ndelta"]);
        CHECK([[a availableTypeFromArray:@[@"org.scion.fixture.missing", text]] isEqualToString:text]);

        [a clearContents];
        NSPasteboardItem *one = [NSPasteboardItem new];
        NSPasteboardItem *two = [NSPasteboardItem new];
        const unsigned char bytes[] = { 1, 2, 3 }, extra[] = { 7, 8 };
        NSData *expected = [NSData dataWithBytes:bytes length:sizeof bytes];
        NSData *second = [NSData dataWithBytes:extra length:sizeof extra];
        NSMutableData *mutable = [expected mutableCopy];
        CHECK([one setString:@"first" forType:text]);
        CHECK([one setData:mutable forType:binary]);
        CHECK([two setData:second forType:binary]);
        CHECK([two setPropertyList:@{@"selection": @42} forType:plist]);
        CHECK([a writeObjects:@[one, two]]);
        const unsigned char changed = 9;
        [mutable replaceBytesInRange:NSMakeRange(0,1) withBytes:&changed];
        [one setString:@"changed outside board" forType:text];
        CHECK([a.types isEqualToArray:@[text, binary, plist]]);
        CHECK([[a dataForType:binary] isEqualToData:expected]);
        CHECK([[a.pasteboardItems[1] dataForType:binary] isEqualToData:second]);
        CHECK([[a propertyListForType:plist] isEqual:@{@"selection": @42}]);
        CHECK([[a stringForType:text] isEqualToString:@"first"]);
        NSArray *objects = [a readObjectsForClasses:@[[NSString class], [NSPasteboardItem class]] options:@{}];
        CHECK(objects.count == 2 && [objects[0] isEqual:@"first"] && [objects[1] isKindOfClass:[NSPasteboardItem class]]);
        CHECK([[objects[1] dataForType:binary] isEqualToData:second]);
        NSPasteboardItem *snapshot = a.pasteboardItems[0];
        CHECK([snapshot setString:@"snapshot only" forType:text]);
        CHECK([[a stringForType:text] isEqualToString:@"first"]);
        CHECK(![a writeObjects:@[@"attempted append", [NSObject new]]]);
        CHECK(a.pasteboardItems.count == 2 && [[a stringForType:text] isEqual:@"first"]);

        NSInteger beforeDeclare = a.changeCount;
        NSInteger declared = [a declareTypes:@[text, binary] owner:nil];
        CHECK(declared > beforeDeclare && a.changeCount == declared);
        CHECK([a.types isEqualToArray:@[text, binary]]);
        CHECK(![a dataForType:binary]);
        CHECK([a setData:expected forType:binary]);
        CHECK([a setString:@"legacy first" forType:text]);
        CHECK([a writeObjects:@[@"appended"]]);
        CHECK(a.pasteboardItems.count == 2);
        CHECK([[a stringForType:text] isEqualToString:@"legacy first\nappended"]);
        CHECK([[a dataForType:binary] isEqualToData:expected]);

        [a clearContents];
        NSURL *url = [NSURL URLWithString:@"https://example.invalid/editor-fixture"];
        CHECK([a writeObjects:@[url]]);
        CHECK([a canReadObjectForClasses:@[[NSURL class]] options:@{}]);
        NSArray *urls = [a readObjectsForClasses:@[[NSURL class]] options:@{}];
        CHECK(urls.count == 1 && [urls[0] isKindOfClass:[NSURL class]]);
        CHECK([[urls[0] absoluteString] isEqualToString:url.absoluteString]);
        CHECK(![a canReadObjectForClasses:@[[NSURL class]] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}]);
        CHECK([[a stringForType:text] isEqualToString:url.absoluteString]);
        [a clearContents]; [b clearContents];
        CHECK(a.types.count == 0 && a.pasteboardItems.count == 0 && b.types.count == 0);
        puts("NAMED PASTEBOARD OK");
        return 0;
    }
}
