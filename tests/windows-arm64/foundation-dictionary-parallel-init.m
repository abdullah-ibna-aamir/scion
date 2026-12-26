// Ordinary dictionary parallel-array initialization, copied keys and retained values.
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"DICT PARALLEL INIT FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;} } while(0)
int main(void){@autoreleasepool{
    NSDictionary *d=nil;
    NSMutableString *value=nil;
    @autoreleasepool {
        NSMutableString *key=[[[NSMutableString alloc] initWithString:@"first"] autorelease];
        value=[[[NSMutableString alloc] initWithString:@"value"] autorelease];
        NSMutableArray *keys=[NSMutableArray arrayWithArray:@[key,@"second"]];
        NSMutableArray *values=[NSMutableArray arrayWithArray:@[value,@"two"]];
        d=[[NSDictionary alloc] initWithObjects:values forKeys:keys];
        CHECK(d.count==2 && [d objectForKey:@"first"]==value);
        [key appendString:@"-changed"];
        [keys replaceObjectAtIndex:1 withObject:@"container-changed"];
        [values replaceObjectAtIndex:1 withObject:@"container-value-changed"];
        CHECK([d objectForKey:@"first"]==value && [[d objectForKey:@"second"] isEqual:@"two"]);
        CHECK([d objectForKey:@"first-changed"]==nil);
        CHECK([d objectForKey:@"container-changed"]==nil);
        [value appendString:@"-updated"];
        CHECK([d objectForKey:@"first"]==value && [[d objectForKey:@"first"] isEqual:@"value-updated"]);
    }
    // The dictionary owns an immutable key snapshot and the original retained value.
    CHECK(d.count==2 && [d objectForKey:@"first"]==value && [[d objectForKey:@"first"] isEqual:@"value-updated"]);
    CHECK([[d objectForKey:@"second"] isEqual:@"two"] && [d objectForKey:@"first-changed"]==nil);
    [d release];
    NSDictionary *empty=[[[NSDictionary alloc] initWithObjects:@[] forKeys:@[]] autorelease];
    CHECK(empty && empty.count==0);
    NSMutableDictionary *mut=[[[NSMutableDictionary alloc] initWithObjects:@[@1] forKeys:@[@"one"]] autorelease];
    CHECK([mut isKindOfClass:[NSMutableDictionary class]] && mut.count==1 && [[mut objectForKey:@"one"] isEqual:@1]);
    [mut setObject:@2 forKey:@"two"];
    CHECK(mut.count==2 && [[mut objectForKey:@"one"] isEqual:@1] && [[mut objectForKey:@"two"] isEqual:@2]);
    puts("FOUNDATION DICTIONARY PARALLEL INIT OK");
    return 0;
}}
