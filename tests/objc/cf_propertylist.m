/* Ordinary public CoreFoundation plist regression: no files or host resources. */
#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>

static int checks;
#define CHECK(condition) do { \
    ++checks; \
    if (!(condition)) { printf("FAIL line %d: %s\n", __LINE__, #condition); return 1; } \
} while (0)

int main(void) {
    @autoreleasepool {
        const UInt8 bytes[] = { 0x01, 0x02, 0xfe, 0xff };
        NSMutableData *blob = [NSMutableData dataWithData:[NSData dataWithBytes:bytes length:sizeof bytes]];
        NSMutableString *name = [NSMutableString stringWithString:@"café & tea"];
        NSMutableArray *items = [NSMutableArray arrayWithObjects:name, blob, nil];
        NSMutableDictionary *original = [NSMutableDictionary dictionaryWithDictionary:@{
            @"items":items, @"n":@42, @"truth":@YES,
            @"date":[NSDate dateWithTimeIntervalSinceReferenceDate:86400],
            @"ratio":@1.25, @"empty": @{}
        }];

        CHECK(CFPropertyListIsValid((CFPropertyListRef)original, kCFPropertyListXMLFormat_v1_0));
        CHECK(CFPropertyListIsValid((CFPropertyListRef)original, kCFPropertyListBinaryFormat_v1_0));
        CHECK(!CFPropertyListIsValid((CFPropertyListRef)original, kCFPropertyListOpenStepFormat));
        CHECK(CFPropertyListIsValid((CFPropertyListRef)items, kCFPropertyListOpenStepFormat));
        CHECK(!CFPropertyListIsValid((CFPropertyListRef)original, (CFPropertyListFormat)0));
        CHECK(!CFPropertyListIsValid(NULL, kCFPropertyListXMLFormat_v1_0));
        CHECK(!CFPropertyListIsValid((CFPropertyListRef)[NSNull null], kCFPropertyListBinaryFormat_v1_0));
        CHECK(!CFPropertyListIsValid((CFPropertyListRef)@{@1:@"bad-key"}, kCFPropertyListBinaryFormat_v1_0));
        CHECK(!CFPropertyListIsValid((CFPropertyListRef)@[[NSSet setWithObject:@"bad-leaf"]], kCFPropertyListBinaryFormat_v1_0));
        CHECK(CFPropertyListIsValid((CFPropertyListRef)@[items, items], kCFPropertyListXMLFormat_v1_0));

        NSMutableArray *cycle = [NSMutableArray array];
        [cycle addObject:cycle];
        CHECK(!CFPropertyListIsValid((CFPropertyListRef)cycle, kCFPropertyListBinaryFormat_v1_0));
        CHECK(CFPropertyListCreateDeepCopy(NULL, (CFPropertyListRef)cycle, kCFPropertyListImmutable) == NULL);
        CFErrorRef problem = NULL;
        CHECK(CFPropertyListCreateData(NULL, (CFPropertyListRef)cycle, kCFPropertyListBinaryFormat_v1_0, 0, &problem) == NULL);
        CHECK(problem != NULL && CFErrorGetCode(problem) == 3852);
        CFRelease(problem);
        [cycle removeAllObjects];

        const CFPropertyListFormat formats[] = {kCFPropertyListXMLFormat_v1_0, kCFPropertyListBinaryFormat_v1_0};
        for (unsigned i = 0; i < sizeof formats / sizeof formats[0]; ++i) {
            problem = NULL;
            CFDataRef serialized = CFPropertyListCreateData(NULL, (CFPropertyListRef)original, formats[i], 0, &problem);
            CHECK(serialized != NULL && problem == NULL);
            CHECK([(NSData *)serialized length] > 8);
            const unsigned char *header = [(NSData *)serialized bytes];
            CHECK(i ? header[0]=='b' && header[1]=='p' : header[0]=='<');
            CFPropertyListFormat decodedFormat = 0;
            CFPropertyListRef decoded = CFPropertyListCreateWithData(NULL, serialized, kCFPropertyListImmutable, &decodedFormat, &problem);
            CHECK(decoded != NULL && problem == NULL);
            CHECK(decodedFormat == formats[i]);
            NSDictionary *read = (NSDictionary *)decoded;
            NSArray *readItems = [read objectForKey:@"items"];
            CHECK([readItems count] == 2 && [[readItems objectAtIndex:0] isEqualToString:name]);
            CHECK([[readItems objectAtIndex:1] isEqual:blob]);
            CHECK([[read objectForKey:@"n"] intValue] == 42);
            CHECK([[read objectForKey:@"truth"] boolValue]);
            CHECK([[read objectForKey:@"ratio"] doubleValue] == 1.25);
            CHECK([[read objectForKey:@"date"] timeIntervalSinceReferenceDate] == 86400);
            CHECK([[read objectForKey:@"empty"] count] == 0);
            CFRelease(decoded); CFRelease(serialized);
        }
        problem = NULL;
        CHECK(CFPropertyListCreateData(NULL, (CFPropertyListRef)items, kCFPropertyListOpenStepFormat, 0, &problem) == NULL);
        CHECK(problem != NULL && CFErrorGetCode(problem) == 3852);
        CFRelease(problem);
        problem = NULL;
        CHECK(CFPropertyListCreateData(NULL, (CFPropertyListRef)[NSNull null], kCFPropertyListXMLFormat_v1_0, 0, &problem) == NULL);
        CHECK(problem != NULL);
        CFRelease(problem);
        CFDataRef legacy = CFPropertyListCreateXMLData(NULL, (CFPropertyListRef)original);
        CHECK(legacy != NULL && [(NSData *)legacy length] > 8);
        CFRelease(legacy);

        NSDictionary *immutable = (NSDictionary *)CFPropertyListCreateDeepCopy(NULL, (CFPropertyListRef)original, kCFPropertyListImmutable);
        CHECK(immutable != nil && immutable != original && ![immutable isKindOfClass:[NSMutableDictionary class]]);
        NSArray *frozenItems = [immutable objectForKey:@"items"];
        CHECK(frozenItems != items && ![frozenItems isKindOfClass:[NSMutableArray class]]);
        CHECK(![[frozenItems objectAtIndex:0] isKindOfClass:[NSMutableString class]]);
        CHECK(![[frozenItems objectAtIndex:1] isKindOfClass:[NSMutableData class]]);
        NSMutableDictionary *containers = (NSMutableDictionary *)CFPropertyListCreateDeepCopy(NULL, (CFPropertyListRef)original, kCFPropertyListMutableContainers);
        CHECK(containers != nil && [containers isKindOfClass:[NSMutableDictionary class]]);
        NSMutableArray *copiedItems = [containers objectForKey:@"items"];
        CHECK(copiedItems != nil && [copiedItems isKindOfClass:[NSMutableArray class]]);
        CHECK(![[copiedItems objectAtIndex:0] isKindOfClass:[NSMutableString class]]);
        [copiedItems addObject:@"added"];
        CHECK([items count] == 2 && [copiedItems count] == 3);
        NSMutableDictionary *allMutable = (NSMutableDictionary *)CFPropertyListCreateDeepCopy(NULL, (CFPropertyListRef)original, kCFPropertyListMutableContainersAndLeaves);
        NSMutableArray *allItems = [allMutable objectForKey:@"items"];
        NSMutableString *nameCopy = [allItems objectAtIndex:0];
        NSMutableData *dataCopy = [allItems objectAtIndex:1];
        CHECK(allMutable && [nameCopy isKindOfClass:[NSMutableString class]] && [dataCopy isKindOfClass:[NSMutableData class]]);
        [nameCopy appendString:@" plus"];
        [dataCopy appendBytes:bytes length:1];
        CHECK([name isEqualToString:@"café & tea"] && [blob length] == 4);
        CHECK([nameCopy isEqualToString:@"café & tea plus"] && [dataCopy length] == 5);
        CHECK(CFPropertyListCreateDeepCopy(NULL, (CFPropertyListRef)original, 3) == NULL);
        [allMutable release]; [containers release]; [immutable release];
        printf("PASS %d CFPropertyList checks\n", checks);
    }
    return 0;
}
