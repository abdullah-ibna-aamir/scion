/* Ordinary collection snapshots: item copying versus retaining, custom
 * NSCopying behavior, nested shared children, mutable destination types. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)

static unsigned copies;
@interface CopyItem : NSObject <NSCopying> { NSInteger _value; }
- (instancetype)initWithValue:(NSInteger)value;
- (NSInteger)value;
- (void)setValue:(NSInteger)value;
@end
@implementation CopyItem
- (instancetype)initWithValue:(NSInteger)value { if((self=[super init]))_value=value;return self; }
- (NSInteger)value{return _value;}
- (void)setValue:(NSInteger)value{_value=value;}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;++copies;return [[CopyItem alloc] initWithValue:_value];
}
@end

int main(void) {
    @autoreleasepool {
        CopyItem *item=[[CopyItem alloc] initWithValue:17];
        NSMutableString *child=[NSMutableString stringWithString:@"child"];
        NSMutableString *text=[NSMutableString stringWithString:@"old"];
        NSMutableArray *nested=[NSMutableArray arrayWithObject:child];
        NSArray *source=@[item,text,nested,item];
        NSArray *retained=[[NSArray alloc] initWithArray:source copyItems:NO];
        CHECK(copies==0 && [retained objectAtIndex:0]==item && [retained objectAtIndex:1]==text &&
              [retained objectAtIndex:2]==nested && [retained objectAtIndex:3]==item);
        NSArray *cloned;
        @autoreleasepool {
            cloned=[[NSArray alloc] initWithArray:source copyItems:YES];
        }
        CHECK(copies==2 && [cloned count]==4);
        CHECK([cloned objectAtIndex:0]!=item && [cloned objectAtIndex:3]!=item);
        CHECK([[cloned objectAtIndex:0] value]==17 && [[cloned objectAtIndex:3] value]==17);
        CHECK([cloned objectAtIndex:1]!=text && [[cloned objectAtIndex:1] isEqualToString:@"old"]);
        NSArray *snapshot=[cloned objectAtIndex:2];
        CHECK(snapshot!=nested && [snapshot count]==1 && [snapshot objectAtIndex:0]==child);
        [item setValue:42];[text appendString:@"!"];[nested addObject:@"new"];[child appendString:@"!"];
        CHECK([[retained objectAtIndex:0] value]==42 && [[retained objectAtIndex:1] isEqualToString:@"old!"]);
        CHECK([[cloned objectAtIndex:0] value]==17 && [[cloned objectAtIndex:1] isEqualToString:@"old"]);
        CHECK([snapshot count]==1 && [[snapshot objectAtIndex:0] isEqualToString:@"child!"]);
        NSMutableArray *mutableCopy=[[NSMutableArray alloc] initWithArray:source copyItems:YES];
        CHECK(copies==4 && [mutableCopy isKindOfClass:[NSMutableArray class]]);
        [mutableCopy removeObjectAtIndex:0];
        CHECK([mutableCopy count]==3 && [source count]==4);
        [mutableCopy release];[cloned release];[retained release];

        NSMutableString *key=[NSMutableString stringWithString:@"label"];
        NSDictionary *dictionary=[NSDictionary dictionaryWithObjects:@[item,text,nested]
                                                               forKeys:@[@"probe",key,@"nested"]];
        [key appendString:@"-changed"];
        CHECK([dictionary objectForKey:@"label"]==text && ![dictionary objectForKey:key]);
        copies=0;
        NSDictionary *plain=[[NSDictionary alloc] initWithDictionary:dictionary copyItems:NO];
        CHECK(copies==0 && [plain objectForKey:@"probe"]==item && [plain objectForKey:@"label"]==text);
        NSDictionary *copied;
        @autoreleasepool {
            copied=[[NSDictionary alloc] initWithDictionary:dictionary copyItems:YES];
        }
        CHECK(copies==1 && [copied count]==3 && [copied objectForKey:@"probe"]!=item);
        CHECK([[copied objectForKey:@"probe"] value]==42 && [[copied objectForKey:@"label"] isEqualToString:@"old!"]);
        snapshot=[copied objectForKey:@"nested"];
        CHECK(snapshot!=nested && [snapshot count]==2 && [snapshot objectAtIndex:0]==child);
        [item setValue:99];[text appendString:@"?"];[nested addObject:@"another"];[child appendString:@"?"];
        CHECK([[plain objectForKey:@"probe"] value]==99 && [[plain objectForKey:@"label"] isEqualToString:@"old!?"]);
        CHECK([[copied objectForKey:@"probe"] value]==42 && [[copied objectForKey:@"label"] isEqualToString:@"old!"]);
        CHECK([snapshot count]==2 && [[snapshot objectAtIndex:0] isEqualToString:@"child!?"]);
        NSMutableDictionary *md=[[NSMutableDictionary alloc] initWithDictionary:dictionary copyItems:YES];
        CHECK(copies==2 && [md isKindOfClass:[NSMutableDictionary class]]);
        [md removeObjectForKey:@"probe"];
        CHECK([md count]==2 && [dictionary count]==3);
        [md release];[plain release];[copied release];
        NSArray *empty=[[NSArray alloc] initWithArray:@[] copyItems:YES];
        NSDictionary *emptyDict=[[NSDictionary alloc] initWithDictionary:@{} copyItems:YES];
        CHECK([empty count]==0 && [emptyDict count]==0);
        [empty release];[emptyDict release];[item release];
        puts("PASS foundation-collection-copy-items: shallow item copies, retained references, and mutable receivers");
    }
    return 0;
}
