// Ordinary ordered collection selection, caller buffer, reverse enumerator and sort.
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"ORDERED ACCESS FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;} } while(0)
int main(void){@autoreleasepool{
    NSObject *a=[[NSObject new]autorelease],*b=[[NSObject new]autorelease],*c=[[NSObject new]autorelease],*d=[[NSObject new]autorelease];
    NSMutableOrderedSet *os=[[[NSMutableOrderedSet alloc] initWithArray:@[a,b,c,a]]autorelease];
    CHECK(os.count==3);
    NSMutableIndexSet *indexes=[NSMutableIndexSet indexSet];[indexes addIndex:2];[indexes addIndex:0];
    NSArray *picked=[os objectsAtIndexes:indexes];
    CHECK([picked isKindOfClass:[NSArray class]] && ![picked isKindOfClass:[NSMutableArray class]]);
    CHECK(picked.count==2 && picked[0]==a && picked[1]==c);
    CHECK([[os objectsAtIndexes:[NSIndexSet indexSet]] count]==0);
    [os removeObject:c];[os addObject:d];
    CHECK(picked.count==2 && picked[0]==a && picked[1]==c && [os objectAtIndex:2]==d);
    puts("ORDERED ACCESS INDEXED SNAPSHOT OK");

    NSOrderedSet *fresh=[NSOrderedSet orderedSetWithArray:@[a,b,c]];
    id out[3]={nil,nil,@"sentinel"};
    [fresh getObjects:out range:NSMakeRange(1,2)];
    CHECK(out[0]==b && out[1]==c && [out[2] isEqual:@"sentinel"]);
    [fresh getObjects:out range:NSMakeRange(3,0)];
    CHECK(out[0]==b && out[1]==c && [out[2] isEqual:@"sentinel"]);
    puts("ORDERED ACCESS CALLER BUFFER OK");

    NSEnumerator *reverse=[fresh reverseObjectEnumerator];
    CHECK([reverse nextObject]==c && [reverse nextObject]==b && [reverse nextObject]==a && [reverse nextObject]==nil);
    CHECK([[[NSOrderedSet orderedSet] reverseObjectEnumerator] nextObject]==nil);
    NSEnumerator *retained=nil;
    @autoreleasepool {
        NSOrderedSet *temporary=[[NSOrderedSet alloc] initWithArray:@[a,b,c]];
        retained=[[temporary reverseObjectEnumerator] retain];
        [temporary release];
    }
    CHECK([retained nextObject]==c && [retained nextObject]==b && [retained nextObject]==a && [retained nextObject]==nil);
    [retained release];
    puts("ORDERED ACCESS REVERSE ENUMERATOR OK");

    NSDictionary *r1=@{@"group":@2,@"name":@"A"},*r2=@{@"group":@1,@"name":@"Z"},*r3=@{@"group":@1,@"name":@"A"};
    NSMutableOrderedSet *rows=[[[NSMutableOrderedSet alloc] initWithArray:@[r1,r3,r2]]autorelease];
    NSArray *descriptors=@[[NSSortDescriptor sortDescriptorWithKey:@"group" ascending:YES],[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:NO]];
    NSArray *sorted=[rows sortedArrayUsingDescriptors:descriptors];
    CHECK([sorted isKindOfClass:[NSArray class]] && ![sorted isKindOfClass:[NSMutableArray class]]);
    CHECK(sorted.count==3 && sorted[0]==r2 && sorted[1]==r3 && sorted[2]==r1);
    CHECK([rows objectAtIndex:0]==r1 && [rows objectAtIndex:1]==r3 && [rows objectAtIndex:2]==r2);
    [rows removeObject:r2];
    CHECK(sorted.count==3 && sorted[0]==r2 && sorted[1]==r3 && sorted[2]==r1);
    CHECK([[[NSOrderedSet orderedSet] sortedArrayUsingDescriptors:descriptors] count]==0);
    puts("ORDERED ACCESS SORT DESCRIPTORS OK");
    puts("FOUNDATION ORDERED SET ACCESS OK");
    return 0;
}}
