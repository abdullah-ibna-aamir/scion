/* Public Foundation/CF read mutability fixture. Standalone synthetic values,
 * XML and binary fixtures produced independently with Python plistlib.
 * The binary fixture contains the same small list referenced twice. */
#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>

static const char xml[] =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
    "<plist version=\"1.0\">\n"
    "<dict>\n"
    "\t<key>items</key>\n"
    "\t<array>\n"
    "\t\t<string>plain</string>\n"
    "\t\t<string>caf\u00e9 &amp; tea</string>\n"
    "\t\t<data>\n"
    "\t\tAQL+/w==\n"
    "\t\t</data>\n"
    "\t\t<dict>\n"
    "\t\t\t<key>emptyArray</key>\n"
    "\t\t\t<array/>\n"
    "\t\t\t<key>emptyData</key>\n"
    "\t\t\t<data>\n"
    "\t\t\t</data>\n"
    "\t\t\t<key>emptyDict</key>\n"
    "\t\t\t<dict/>\n"
    "\t\t\t<key>emptyText</key>\n"
    "\t\t\t<string></string>\n"
    "\t\t</dict>\n"
    "\t</array>\n"
    "\t<key>sharedA</key>\n"
    "\t<array>\n"
    "\t\t<string>repeated</string>\n"
    "\t</array>\n"
    "\t<key>sharedB</key>\n"
    "\t<array>\n"
    "\t\t<string>repeated</string>\n"
    "\t</array>\n"
    "</dict>\n"
    "</plist>\n";
static const unsigned char binary[] = {
    0x62, 0x70, 0x6c, 0x69, 0x73, 0x74, 0x30, 0x30, 0xd3, 0x01, 0x02, 0x03,
    0x04, 0x11, 0x11, 0x55, 0x69, 0x74, 0x65, 0x6d, 0x73, 0x57, 0x73, 0x68,
    0x61, 0x72, 0x65, 0x64, 0x41, 0x57, 0x73, 0x68, 0x61, 0x72, 0x65, 0x64,
    0x42, 0xa4, 0x05, 0x06, 0x07, 0x08, 0x55, 0x70, 0x6c, 0x61, 0x69, 0x6e,
    0x6a, 0x00, 0x63, 0x00, 0x61, 0x00, 0x66, 0x00, 0xe9, 0x00, 0x20, 0x00,
    0x26, 0x00, 0x20, 0x00, 0x74, 0x00, 0x65, 0x00, 0x61, 0x44, 0x01, 0x02,
    0xfe, 0xff, 0xd4, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f, 0x10, 0x5a,
    0x65, 0x6d, 0x70, 0x74, 0x79, 0x41, 0x72, 0x72, 0x61, 0x79, 0x59, 0x65,
    0x6d, 0x70, 0x74, 0x79, 0x44, 0x61, 0x74, 0x61, 0x59, 0x65, 0x6d, 0x70,
    0x74, 0x79, 0x44, 0x69, 0x63, 0x74, 0x59, 0x65, 0x6d, 0x70, 0x74, 0x79,
    0x54, 0x65, 0x78, 0x74, 0xa0, 0x40, 0xd0, 0x50, 0xa1, 0x12, 0x58, 0x72,
    0x65, 0x70, 0x65, 0x61, 0x74, 0x65, 0x64, 0x08, 0x0f, 0x15, 0x1d, 0x25,
    0x2a, 0x30, 0x45, 0x4a, 0x53, 0x5e, 0x68, 0x72, 0x7c, 0x7d, 0x7e, 0x7f,
    0x80, 0x82, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x01, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x13, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x8b,
};

static const char openstep[] =
    "{ items = (plain, \"café & tea\", <0102feff>, "
    "{ emptyDict = {}; emptyArray = (); emptyText = \"\"; emptyData = <>; }); "
    "sharedA = (repeated); sharedB = (repeated); }";
static const char shorthand[] = "\"A label\"; ordinary = \"Quoted text\";";
static unsigned checks;
#define CHECK(c) do { \
    ++checks; if (!(c)) { \
        printf("FAIL line %d: %s\n", __LINE__, #c); return 1; \
    } \
} while (0)

static int inspect(NSDictionary *root, NSUInteger mode, BOOL mutate) {
    BOOL containers = mode != kCFPropertyListImmutable;
    BOOL leaves = mode == kCFPropertyListMutableContainersAndLeaves;
    const unsigned char expectedBytes[] = {0x01, 0x02, 0xfe, 0xff};
    CHECK([root isKindOfClass:[NSDictionary class]]);
    CHECK([root isKindOfClass:[NSMutableDictionary class]] == containers);
    CHECK([root count]==3);
    for (id key in [root allKeys]) CHECK([key isKindOfClass:[NSString class]] && ![key isKindOfClass:[NSMutableString class]]);
    NSArray *items=[root objectForKey:@"items"];
    CHECK([items isKindOfClass:[NSArray class]] && [items count]==4);
    CHECK([items isKindOfClass:[NSMutableArray class]] == containers);
    NSString *plain=[items objectAtIndex:0], *name=[items objectAtIndex:1];
    NSData *data=[items objectAtIndex:2];
    NSDictionary *nested=[items objectAtIndex:3];
    CHECK([plain isEqualToString:@"plain"] && [name isEqualToString:@"café & tea"]);
    CHECK([plain isKindOfClass:[NSMutableString class]]==leaves);
    CHECK([name isKindOfClass:[NSMutableString class]]==leaves);
    CHECK([data isKindOfClass:[NSData class]]==YES);
    CHECK([data isKindOfClass:[NSMutableData class]]==leaves);
    CHECK([data isEqual:[NSData dataWithBytes:expectedBytes length:sizeof expectedBytes]]);
    CHECK([nested isKindOfClass:[NSDictionary class]] && [nested count]==4);
    CHECK([nested isKindOfClass:[NSMutableDictionary class]]==containers);
    NSDictionary *emptyDict=[nested objectForKey:@"emptyDict"];
    NSArray *emptyArray=[nested objectForKey:@"emptyArray"];
    NSString *emptyText=[nested objectForKey:@"emptyText"];
    NSData *emptyData=[nested objectForKey:@"emptyData"];
    CHECK([emptyDict isKindOfClass:[NSDictionary class]] && [emptyDict count]==0);
    CHECK([emptyDict isKindOfClass:[NSMutableDictionary class]]==containers);
    CHECK([emptyArray isKindOfClass:[NSArray class]] && [emptyArray count]==0);
    CHECK([emptyArray isKindOfClass:[NSMutableArray class]]==containers);
    CHECK([emptyText isKindOfClass:[NSString class]] && [emptyText length]==0);
    CHECK([emptyText isKindOfClass:[NSMutableString class]]==leaves);
    CHECK([emptyData isKindOfClass:[NSData class]] && [emptyData length]==0);
    CHECK([emptyData isKindOfClass:[NSMutableData class]]==leaves);
    NSArray *a=[root objectForKey:@"sharedA"], *b=[root objectForKey:@"sharedB"];
    CHECK([a isKindOfClass:[NSArray class]] && [b isKindOfClass:[NSArray class]]);
    CHECK([a count]==1 && [b count]==1 && [[a objectAtIndex:0] isEqualToString:@"repeated"] &&
          [[b objectAtIndex:0] isEqualToString:@"repeated"]);
    CHECK([a isKindOfClass:[NSMutableArray class]]==containers);
    CHECK([b isKindOfClass:[NSMutableArray class]]==containers);
    if (containers && mutate) {
        [(NSMutableDictionary *)root setObject:@"newValue" forKey:@"newKey"];
        [(NSMutableArray *)emptyArray addObject:@"added"];
        [(NSMutableDictionary *)emptyDict setObject:@"nested" forKey:@"entry"];
        [(NSMutableArray *)a addObject:@"one"];
        CHECK([root count]==4 && [[root objectForKey:@"newKey"] isEqualToString:@"newValue"]);
        CHECK([emptyArray count]==1 && [emptyDict count]==1 && [a count]==2);
        /* Mutable reads are independent even when the binary input repeats
         * the same object reference. */
        CHECK([b count]==1);
    }
    if (leaves && mutate) {
        [(NSMutableString *)name appendString:@" plus"];
        [(NSMutableData *)data appendBytes:expectedBytes length:1];
        [(NSMutableString *)emptyText appendString:@"x"];
        [(NSMutableData *)emptyData appendBytes:expectedBytes length:1];
        CHECK([name isEqualToString:@"café & tea plus"] && [data length]==5);
        CHECK([emptyText isEqualToString:@"x"] && [emptyData length]==1);
    }
    return 0;
}

static int inspect_shorthand(NSData *data) {
    for (NSUInteger mode=0; mode<=2; mode++) {
        NSPropertyListFormat format=0;
        NSError *error=nil;
        NSDictionary *root=[NSPropertyListSerialization propertyListWithData:data options:(NSPropertyListReadOptions)mode format:&format error:&error];
        CHECK(root && !error && format==NSPropertyListOpenStepFormat);
        NSString *sh=[root objectForKey:@"A label"], *quoted=[root objectForKey:@"ordinary"];
        CHECK([sh isEqualToString:@"A label"] && [quoted isEqualToString:@"Quoted text"]);
        CHECK([sh isKindOfClass:[NSMutableString class]]==(mode==2));
        CHECK([quoted isKindOfClass:[NSMutableString class]]==(mode==2));
        if (mode==2) {
            [(NSMutableString *)sh appendString:@" extended"];
            CHECK([sh isEqualToString:@"A label extended"] && [root objectForKey:@"A label"]==sh);
        }
    }
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSData *fixtures[] = {[NSData dataWithBytes:xml length:sizeof(xml)-1],
                             [NSData dataWithBytes:binary length:sizeof(binary)],
                             [NSData dataWithBytes:openstep length:sizeof(openstep)-1]};
        const CFPropertyListFormat formats[] = {kCFPropertyListXMLFormat_v1_0,
            kCFPropertyListBinaryFormat_v1_0, kCFPropertyListOpenStepFormat};
        for (NSUInteger i=0; i<3; ++i) for (NSUInteger mode=0; mode<=2; ++mode) {
            CFPropertyListRef cf=NULL;
            CFPropertyListFormat found=0;
            CFErrorRef problem=NULL;
            /* The Create result must remain owned beyond the inner pool. */
            @autoreleasepool {
                cf=CFPropertyListCreateWithData(NULL,(CFDataRef)fixtures[i],mode,&found,&problem);
                CHECK(cf && !problem && found==formats[i]);
            }
            CHECK(!inspect((NSDictionary *)cf,mode,YES));
            CFRelease(cf);
            NSPropertyListFormat nsFormat=0; NSError *error=nil;
            NSDictionary *ns=[NSPropertyListSerialization propertyListWithData:fixtures[i]
                options:(NSPropertyListReadOptions)mode format:&nsFormat error:&error];
            CHECK(ns && !error && nsFormat==(NSPropertyListFormat)formats[i]);
            /* A fresh independent read must contain the original values. */
            CHECK(!inspect(ns,mode,YES));
        }
        CHECK(!inspect_shorthand([NSData dataWithBytes:shorthand length:sizeof(shorthand)-1]));
        printf("PASS %u property-list read mutability checks\n",checks);
    }
    return 0;
}
