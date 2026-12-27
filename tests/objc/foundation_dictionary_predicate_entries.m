/* A dictionary-backed document model filtering entries by their values
 * and key constraints, with a primitive-only virtual source. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)
@interface SyntheticDictionary : NSDictionary
@end
@implementation SyntheticDictionary
- (NSUInteger)count{return 4;}
- (NSEnumerator *)keyEnumerator{return [@[@"editor",@"terminal",@"search",@"unspecified"] objectEnumerator];}
- (id)objectForKey:(id)key{
    if([key isEqual:@"editor"])return @4;
    if([key isEqual:@"terminal"])return @2;
    if([key isEqual:@"search"])return @4;
    if([key isEqual:@"unspecified"])return [NSNull null];
    return nil;
}
@end
static int exercise(NSDictionary *d){
    NSMutableSet *visited=[NSMutableSet set];
    __block BOOL valuesMatch=YES;
    [d enumerateKeysAndObjectsUsingBlock:^(id key,id value,BOOL *stop){
        (void)stop;
        if([visited containsObject:key]||value!=[d objectForKey:key])valuesMatch=NO;
        [visited addObject:key];
    }];
    CHECK(valuesMatch&&[visited count]==4&&[visited containsObject:@"unspecified"]);
    [visited removeAllObjects];
    [d enumerateKeysAndObjectsWithOptions:0 usingBlock:^(id key,id value,BOOL *stop){
        (void)value;[visited addObject:key];*stop=YES;
    }];
    CHECK([visited count]==1);
    NSSet *selected=[d keysOfEntriesPassingTest:^BOOL(id key,id value,BOOL *stop){
        (void)key;(void)stop;return [value isKindOfClass:[NSNumber class]]&&[value integerValue]>=4;
    }];
    CHECK([selected count]==2&&[selected containsObject:@"editor"]&&[selected containsObject:@"search"]);
    CHECK(![selected isKindOfClass:[NSMutableSet class]]);
    NSSet *concurrentHint=[d keysOfEntriesWithOptions:NSEnumerationConcurrent passingTest:^BOOL(id key,id value,BOOL *stop){
        (void)key;(void)stop;return [value isKindOfClass:[NSNumber class]]&&[value integerValue]==4;
    }];
    CHECK([concurrentHint isEqualToSet:selected]);
    __block unsigned calls=0;__block id accepted=nil;
    NSSet *early=[d keysOfEntriesWithOptions:0 passingTest:^BOOL(id key,id value,BOOL *stop){
        (void)value;++calls;accepted=key;*stop=YES;return YES;
    }];
    CHECK(calls==1&&[early count]==1&&[early containsObject:accepted]);
    calls=0;
    NSSet *rejected=[d keysOfEntriesPassingTest:^BOOL(id key,id value,BOOL *stop){
        (void)key;(void)value;++calls;*stop=YES;return NO;
    }];
    CHECK(calls==1&&[rejected count]==0);
    CHECK([[d keysOfEntriesPassingTest:^BOOL(id key,id value,BOOL *stop){(void)key;(void)stop;return value==[NSNull null];}] containsObject:@"unspecified"]);
    CHECK([[d keysOfEntriesPassingTest:^BOOL(id key,id value,BOOL *stop){(void)key;(void)value;(void)stop;return NO;}] count]==0);
    CHECK([d count]==4);
    return 0;
}
int main(void){
    @autoreleasepool {
        NSDictionary *d=@{@"editor":@4,@"terminal":@2,@"search":@4,@"unspecified":[NSNull null]};
        CHECK(exercise(d)==0);
        NSDictionary *sub=[[[SyntheticDictionary alloc] init] autorelease];
        /* A virtual dictionary may return equal, freshly constructed
         * values instead of pointer-identical boxed values. */
        CHECK([sub count]==4);
        NSSet *keys=[sub keysOfEntriesPassingTest:^BOOL(id key,id value,BOOL *stop){
            (void)key;(void)stop;return [value isKindOfClass:[NSNumber class]]&&[value integerValue]==4;
        }];
        CHECK([keys count]==2&&[keys containsObject:@"editor"]&&[keys containsObject:@"search"]);
        __block unsigned visited=0;
        [sub enumerateKeysAndObjectsWithOptions:0 usingBlock:^(id key,id value,BOOL *stop){
            (void)stop;if([value isEqual:[sub objectForKey:key]])++visited;
        }];
        CHECK(visited==4);
        NSMutableDictionary *mutable=[NSMutableDictionary dictionaryWithDictionary:d];
        NSSet *snapshot=[mutable keysOfEntriesPassingTest:^BOOL(id key,id value,BOOL *stop){(void)key;(void)value;(void)stop;return YES;}];
        [mutable removeAllObjects];CHECK([snapshot count]==4&&[mutable count]==0);
        __block unsigned emptyCalls=0;
        CHECK([[mutable keysOfEntriesPassingTest:^BOOL(id key,id value,BOOL*stop){(void)key;(void)value;(void)stop;++emptyCalls;return YES;}] count]==0&&emptyCalls==0);
        unsigned caught=0;
        @try{[d enumerateKeysAndObjectsUsingBlock:nil];}@catch(NSException *e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{[d enumerateKeysAndObjectsWithOptions:0 usingBlock:nil];}@catch(NSException *e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        @try{(void)[d keysOfEntriesPassingTest:nil];}@catch(NSException *e){if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught;}
        CHECK(caught==3);
        puts("PASS foundation-dictionary-predicate-entries: value filtering, early stop, snapshot and primitive subclass");
    }
    return 0;
}
