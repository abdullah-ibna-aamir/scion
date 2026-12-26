/* Actual public NSByteCountFormatter guest API; deterministic Scion English style.
 * This checks units, visibility, precision for forced fractions, and signed limits,
 * not macOS's full localized CLDR/adaptive algorithm. No host or file access. */
#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stdio.h>
#define EQ(got, want) do { NSString *a_ = (got), *b_ = (want); \
    if (![a_ isEqualToString:b_]) { fprintf(stderr, "line %d: expected '%s', got '%s'\n", \
    __LINE__, [b_ UTF8String], a_ ? [a_ UTF8String] : "(nil)"); return 1; } } while (0)
#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "line %d: %s\n", __LINE__, #expr); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        NSByteCountFormatter *f = [[[NSByteCountFormatter alloc] init] autorelease];
        f.countStyle = NSByteCountFormatterCountStyleDecimal;
        EQ([f stringFromByteCount:0], @"Zero KB");
        EQ([f stringFromByteCount:1], @"1 byte");
        EQ([f stringFromByteCount:-1], @"-1 byte");
        EQ([f stringFromByteCount:999], @"999 bytes");
        EQ([f stringFromByteCount:1000], @"1.0 KB");
        EQ([f stringFromByteCount:1500000], @"1.5 MB");
        f.allowedUnits = NSByteCountFormatterUseBytes;
        EQ([f stringFromByteCount:0], @"Zero bytes");
        EQ([f stringFromByteCount:1500000], @"1500000 bytes");
        EQ([f stringFromByteCount:INT64_MAX], @"9223372036854775807 bytes");
        EQ([f stringFromByteCount:INT64_MIN], @"-9223372036854775808 bytes");
        f.allowedUnits = NSByteCountFormatterUseMB;
        EQ([f stringFromByteCount:0], @"Zero MB");
        EQ([f stringFromByteCount:500000], @"0.5 MB");
        EQ([f stringFromByteCount:1500000], @"1.5 MB");
        EQ([f stringFromByteCount:1500000000], @"1500 MB");
        EQ([f stringFromByteCount:-1500000000], @"-1500 MB");
        f.allowedUnits = NSByteCountFormatterUseKB | NSByteCountFormatterUseGB;
        EQ([f stringFromByteCount:500], @"0.5 KB");
        EQ([f stringFromByteCount:1500000], @"1500 KB");
        EQ([f stringFromByteCount:1500000000], @"1.5 GB");
        EQ([f stringFromByteCount:-1500000], @"-1500 KB");
        f.allowedUnits = NSByteCountFormatterUseBytes | NSByteCountFormatterUseMB;
        EQ([f stringFromByteCount:999999], @"999999 bytes");
        EQ([f stringFromByteCount:1000000], @"1.0 MB");
        f.allowedUnits = NSByteCountFormatterUseAll & ~NSByteCountFormatterUseMB;
        EQ([f stringFromByteCount:1500000], @"1500 KB");
        f.allowedUnits = NSByteCountFormatterUseDefault;
        f.allowsNonnumericFormatting = NO;
        EQ([f stringFromByteCount:0], @"0 bytes");
        f.allowedUnits = NSByteCountFormatterUseMB;
        EQ([f stringFromByteCount:0], @"0.0 MB");
        f.includesUnit = NO;
        EQ([f stringFromByteCount:1500000], @"1.5");
        EQ([f stringFromByteCount:0], @"0.0");
        f.includesActualByteCount = YES;
        EQ([f stringFromByteCount:1500000], @"1.5");
        f.includesCount = NO;
        EQ([f stringFromByteCount:1500000], @"");
        EQ([f stringFromByteCount:0], @"");
        f.includesUnit = YES;
        EQ([f stringFromByteCount:1500000], @"MB");
        EQ([f stringFromByteCount:0], @"MB");
        f.includesCount = YES;
        EQ([f stringFromByteCount:1500000], @"1.5 MB (1500000 bytes)");
        f.allowedUnits = NSByteCountFormatterUseBytes;
        EQ([f stringFromByteCount:42], @"42 bytes");
        f.allowedUnits = NSByteCountFormatterUseEB;
        EQ([f stringFromByteCount:INT64_MIN], @"-9.2 EB (-9223372036854775808 bytes)");
        f.includesActualByteCount = NO;
        f.allowedUnits = NSByteCountFormatterUseDefault;
        f.countStyle = NSByteCountFormatterCountStyleBinary;
        EQ([f stringFromByteCount:1000], @"1000 bytes");
        EQ([f stringFromByteCount:1024], @"1.0 KB");
        EQ([f stringFromByteCount:1536], @"1.5 KB");
        f.allowedUnits = NSByteCountFormatterUseMB;
        EQ([f stringFromByteCount:524288], @"0.5 MB");
        f.countStyle = NSByteCountFormatterCountStyleDecimal;
        f.allowedUnits = NSByteCountFormatterUseZB;
        EQ([f stringFromByteCount:1500000000000000000LL], @"0.0015 ZB");
        f.allowedUnits = NSByteCountFormatterUseYBOrHigher;
        NSString *tiny = [f stringFromByteCount:1];
        CHECK([tiny hasSuffix:@" YB"]);
        NSString *numeric = [tiny substringToIndex:[tiny length]-3];
        CHECK([numeric hasPrefix:@"0."] && [numeric doubleValue] > 0.0);
        f.allowedUnits = NSByteCountFormatterUseBytes;
        EQ([f stringForObjectValue:@(123LL)], @"123 bytes");
        EQ([NSByteCountFormatter stringFromByteCount:1536 countStyle:NSByteCountFormatterCountStyleMemory], @"1.5 KB");
        puts("BYTE_COUNT_FORMATTER_MASK_FLAGS_OK");
    }
    return 0;
}
