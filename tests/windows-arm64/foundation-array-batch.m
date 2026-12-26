// Deterministic ordinary array API checks; all inputs and ranges valid.
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"ARRAY BATCH FAIL %d: %s\n",__LINE__,#__VA_ARGS__); return 1; } } while (0)
static NSMutableArray *mutableArray(NSArray *values) { return [[values mutableCopy] autorelease]; }
static NSMutableIndexSet *indexes(NSUInteger x, NSUInteger y) {
    NSMutableIndexSet *s=[NSMutableIndexSet indexSet]; [s addIndex:x]; [s addIndex:y]; return s;
}
int main(void) { @autoreleasepool {
    NSMutableArray *a=mutableArray(@[@"A",@"B",@"C"]);
    NSMutableIndexSet *i=indexes(5,0); [i addIndex:2];
    NSArray *values=@[@"X",@"Y",@"Z"];
    [a insertObjects:values atIndexes:i];
    CHECK([a isEqualToArray:@[@"X",@"A",@"Y",@"B",@"C",@"Z"]]);
    CHECK([values isEqualToArray:@[@"X",@"Y",@"Z"]]);
    CHECK([i count]==3 && [i firstIndex]==0 && [i lastIndex]==5);
    [a replaceObjectsAtIndexes:indexes(4,1) withObjects:@[@"P",@"Q"]];
    CHECK([a isEqualToArray:@[@"X",@"P",@"Y",@"B",@"Q",@"Z"]]);
    [a insertObjects:@[] atIndexes:[NSIndexSet indexSet]];
    [a replaceObjectsAtIndexes:[NSIndexSet indexSet] withObjects:@[]];
    CHECK([a isEqualToArray:@[@"X",@"P",@"Y",@"B",@"Q",@"Z"]]);
    a=mutableArray(@[@"A",@"B"]);
    [a insertObjects:a atIndexes:indexes(0,3)];
    CHECK([a isEqualToArray:@[@"A",@"A",@"B",@"B"]]);
    puts("ARRAY BATCH INDEXED OK");

    a=mutableArray(@[@"A",@"B",@"C",@"D"]);
    NSArray *source=@[@"X",@"Y",@"Z",@"W"];
    [a replaceObjectsInRange:NSMakeRange(1,2) withObjectsFromArray:source range:NSMakeRange(1,3)];
    CHECK([a isEqualToArray:@[@"A",@"Y",@"Z",@"W",@"D"]]);
    CHECK([source isEqualToArray:@[@"X",@"Y",@"Z",@"W"]]);
    [a replaceObjectsInRange:NSMakeRange(1,3) withObjectsFromArray:@[@"P",@"Q",@"R"] range:NSMakeRange(1,1)];
    CHECK([a isEqualToArray:@[@"A",@"Q",@"D"]]);
    [a replaceObjectsInRange:NSMakeRange(1,0) withObjectsFromArray:@[@"Z"] range:NSMakeRange(0,1)];
    CHECK([a isEqualToArray:@[@"A",@"Z",@"Q",@"D"]]);
    [a replaceObjectsInRange:NSMakeRange(1,1) withObjectsFromArray:@[] range:NSMakeRange(0,0)];
    CHECK([a isEqualToArray:@[@"A",@"Q",@"D"]]);
    a=mutableArray(@[@"A",@"B",@"C",@"D"]);
    [a replaceObjectsInRange:NSMakeRange(0,2) withObjectsFromArray:a range:NSMakeRange(1,3)];
    CHECK([a isEqualToArray:@[@"B",@"C",@"D",@"C",@"D"]]);
    puts("ARRAY BATCH RANGE REPLACEMENT OK");

    NSMutableString *u=[[[NSMutableString alloc]initWithString:@"same"]autorelease];
    NSMutableString *v=[[[NSMutableString alloc]initWithString:@"same"]autorelease];
    CHECK(u!=v && [u isEqual:v]);
    source=@[u,v,u,@"keep",u,v];
    CHECK([source indexOfObjectIdenticalTo:u inRange:NSMakeRange(1,4)]==2);
    CHECK([source indexOfObjectIdenticalTo:u inRange:NSMakeRange(1,1)]==NSNotFound);
    CHECK([source indexOfObjectIdenticalTo:v inRange:NSMakeRange(2,4)]==5);
    CHECK([source indexOfObjectIdenticalTo:@"absent" inRange:NSMakeRange(0,6)]==NSNotFound);
    CHECK([source indexOfObjectIdenticalTo:u inRange:NSMakeRange(6,0)]==NSNotFound);
    a=mutableArray(source);
    [a removeObject:u inRange:NSMakeRange(1,4)];
    CHECK(a.count==3 && a[0]==u && [a[1] isEqual:@"keep"] && a[2]==v);
    a=mutableArray(source);
    [a removeObjectIdenticalTo:u inRange:NSMakeRange(1,4)];
    CHECK(a.count==4 && a[0]==u && a[1]==v && [a[2] isEqual:@"keep"] && a[3]==v);
    [a removeObject:u inRange:NSMakeRange(4,0)];
    [a removeObjectIdenticalTo:u inRange:NSMakeRange(4,0)];
    [a removeObject:@"absent" inRange:NSMakeRange(0,4)];
    [a removeObjectIdenticalTo:@"absent" inRange:NSMakeRange(0,4)];
    CHECK(a.count==4 && a[0]==u && a[1]==v && [a[2] isEqual:@"keep"] && a[3]==v);
    CHECK(source.count==6 && source[0]==u && source[1]==v && source[2]==u && [source[3] isEqual:@"keep"] && source[4]==u && source[5]==v);
    puts("ARRAY BATCH RANGED IDENTITY AND EQUALITY OK");
    puts("FOUNDATION ARRAY BATCH OK: indexed mutations, ranged replacement and identity/equality");
    return 0;
} }
