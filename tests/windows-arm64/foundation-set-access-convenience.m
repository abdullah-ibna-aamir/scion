// Ordinary set convenience and synchronous predicates, valid local model only.
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"SET CONVENIENCE FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;} } while(0)
static BOOL immutable_set(NSSet *s) {
    return [s isKindOfClass:[NSSet class]] && ![s isKindOfClass:[NSMutableSet class]];
}
int main(void){@autoreleasepool{
    NSObject *shared=[[NSObject new] autorelease],*otherMember=[[NSObject new] autorelease],*arrayMember=[[NSObject new] autorelease];
    NSMutableSet *source=[NSMutableSet setWithArray:@[shared,@"base"]];
    NSMutableSet *other=[NSMutableSet setWithArray:@[shared,otherMember]];
    NSMutableArray *extra=[NSMutableArray arrayWithArray:@[shared,arrayMember,arrayMember]];
    NSSet *fromSet=[source setByAddingObjectsFromSet:other];
    NSSet *fromArray=[source setByAddingObjectsFromArray:extra];
    CHECK(immutable_set(fromSet)&&immutable_set(fromArray));
    CHECK(fromSet.count==3 && [fromSet member:shared]==shared && [fromSet member:otherMember]==otherMember && [fromSet containsObject:@"base"]);
    CHECK(fromArray.count==3 && [fromArray member:shared]==shared && [fromArray member:arrayMember]==arrayMember && [fromArray containsObject:@"base"]);
    CHECK(source.count==2 && other.count==2 && extra.count==3);
    CHECK([[source setByAddingObjectsFromSet:[NSSet set]] isEqualToSet:source]);
    CHECK([[source setByAddingObjectsFromArray:@[]] isEqualToSet:source]);
    CHECK([[[NSSet set] setByAddingObjectsFromArray:@[]] count]==0);
    [source addObject:@"source-later"];[other addObject:@"other-later"];[extra addObject:@"array-later"];
    CHECK(fromSet.count==3 && ![fromSet containsObject:@"source-later"] && ![fromSet containsObject:@"other-later"]);
    CHECK(fromArray.count==3 && ![fromArray containsObject:@"source-later"] && ![fromArray containsObject:@"array-later"]);
    puts("SET CONVENIENCE IMMUTABLE ADDITION OK");

    NSSet *numbers=[NSSet setWithArray:@[@1,@2,@3,@4]],*empty=[NSSet set];
    NSMutableSet *visited=[NSMutableSet set];__block NSUInteger calls=0;
    [numbers enumerateObjectsWithOptions:0 usingBlock:^(id obj,BOOL *stop){++calls;[visited addObject:obj];}];
    CHECK(calls==4 && [visited isEqualToSet:numbers]);
    calls=0;[visited removeAllObjects];
    [numbers enumerateObjectsWithOptions:0 usingBlock:^(id obj,BOOL *stop){++calls;[visited addObject:obj];if(calls==2)*stop=YES;}];
    CHECK(calls==2 && visited.count==2 && [visited isSubsetOfSet:numbers]);
    calls=0;
    [empty enumerateObjectsWithOptions:0 usingBlock:^(id obj,BOOL *stop){++calls;}];
    CHECK(calls==0);
    NSSet *evens=[numbers objectsPassingTest:^BOOL(id obj,BOOL *stop){return ([obj intValue]&1)==0;}];
    NSSet *high=[numbers objectsWithOptions:0 passingTest:^BOOL(id obj,BOOL *stop){return [obj intValue]>2;}];
    CHECK(immutable_set(evens) && immutable_set(high));
    CHECK([evens isEqualToSet:[NSSet setWithArray:@[@2,@4]]] && [high isEqualToSet:[NSSet setWithArray:@[@3,@4]]]);
    CHECK([numbers objectsPassingTest:^BOOL(id obj,BOOL *stop){return NO;}].count==0);
    calls=0;
    CHECK([empty objectsWithOptions:0 passingTest:^BOOL(id obj,BOOL *stop){++calls;return YES;}].count==0 && calls==0);
    calls=0;__block id picked=nil;
    NSSet *first=[numbers objectsWithOptions:0 passingTest:^BOOL(id obj,BOOL *stop){++calls;picked=obj;*stop=YES;return YES;}];
    CHECK(calls==1 && first.count==1 && [first member:picked]==picked && [numbers containsObject:picked]);
    calls=0;
    NSSet *none=[numbers objectsPassingTest:^BOOL(id obj,BOOL *stop){++calls;*stop=YES;return NO;}];
    CHECK(calls==1 && none.count==0);
    CHECK([numbers isEqualToSet:[NSSet setWithArray:@[@1,@2,@3,@4]]]);
    puts("SET CONVENIENCE ENUMERATION AND PREDICATE STOP OK");

    NSMutableSet *replacement=[NSMutableSet setWithArray:@[shared,otherMember]],*destination=[NSMutableSet setWithObject:@"old"];
    [destination setSet:replacement];
    CHECK(destination.count==2 && [destination member:shared]==shared && [destination member:otherMember]==otherMember && ![destination containsObject:@"old"]);
    CHECK([destination isEqualToSet:replacement]);
    [destination setSet:destination];
    CHECK(destination.count==2 && [destination member:shared]==shared && [destination member:otherMember]==otherMember);
    [replacement removeObject:shared];[replacement addObject:arrayMember];
    CHECK(destination.count==2 && [destination member:shared]==shared && ![destination containsObject:arrayMember]);
    [destination addObject:@"destination-only"];
    CHECK(![replacement containsObject:@"destination-only"] && replacement.count==2);
    [destination setSet:[NSSet set]];
    CHECK(destination.count==0 && replacement.count==2);
    puts("SET CONVENIENCE MUTABLE REPLACEMENT OK");
    puts("FOUNDATION SET ACCESS AND CONVENIENCE OK");
    return 0;
}}
