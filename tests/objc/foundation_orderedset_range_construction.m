/* Ordered-set document model selection: first occurrences, optional
 * shallow copying, virtual source and mutable destination. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(c) do{if(!(c)){printf("FAIL %d: %s\n",__LINE__,#c);return 1;}}while(0)
@interface PrimitiveArray : NSArray
@end
@implementation PrimitiveArray
- (NSUInteger)count{return 6;}
- (id)objectAtIndex:(NSUInteger)i { return [NSNumber numberWithUnsignedInteger:(i+1)%3]; }
@end
int main(void) {
    @autoreleasepool {
        unsigned cases=0;
        for(unsigned n=0,power=1;n<=5;n++,power*=3)for(unsigned code=0;code<power;code++) {
            @autoreleasepool {
                NSMutableArray *values=[NSMutableArray array];unsigned tmp=code,number[5];
                for(unsigned i=0;i<n;i++){number[i]=tmp%3;tmp/=3;[values addObject:@(number[i])];}
                for(unsigned begin=0;begin<=n;begin++)for(unsigned end=begin;end<=n;end++) {
                    @autoreleasepool {
                        /* Independent stable reference using bitset membership. */
                        unsigned mask=0,want[3],count=0;
                        for(unsigned i=begin;i<end;i++)if(!(mask&(1u<<number[i]))) {
                            mask|=1u<<number[i];want[count++]=i;
                        }
                        NSRange r=NSMakeRange(begin,end-begin);
                        NSOrderedSet *set=[NSOrderedSet orderedSetWithArray:values range:r copyItems:NO];
                        CHECK([set count]==count);
                        for(unsigned i=0;i<count;i++)CHECK([set objectAtIndex:i]==[values objectAtIndex:want[i]]);
                        NSMutableOrderedSet *mutable=[[NSMutableOrderedSet alloc] initWithArray:values range:r copyItems:NO];
                        CHECK([mutable isEqualToOrderedSet:set]);
                        [mutable addObject:@3];
                        CHECK([mutable count]==count+1&&[set count]==count&&[values count]==n);
                        [mutable release];++cases;
                    }
                }
            }
        }
        PrimitiveArray *virtual=[[[PrimitiveArray alloc] init] autorelease];
        NSOrderedSet *set=[NSOrderedSet orderedSetWithArray:virtual range:NSMakeRange(1,4) copyItems:NO];
        CHECK(([[set array] isEqualToArray:@[@2,@0,@1]]));
        NSMutableString *outside=[NSMutableString stringWithString:@"outside"];
        NSMutableString *first=[NSMutableString stringWithString:@"selected"];
        NSMutableString *equal=[NSMutableString stringWithString:@"selected"];
        NSMutableString *child=[NSMutableString stringWithString:@"shared"];
        NSMutableArray *nested=[NSMutableArray arrayWithObject:child];
        NSArray *source=@[outside,first,equal,nested,first];
        NSOrderedSet *retained=[[NSOrderedSet alloc] initWithArray:source range:NSMakeRange(1,4) copyItems:NO];
        CHECK([retained count]==2&&[retained objectAtIndex:0]==first&&[retained objectAtIndex:1]==nested);
        NSOrderedSet *copied;
        @autoreleasepool {copied=[[NSOrderedSet alloc] initWithArray:source range:NSMakeRange(1,4) copyItems:YES];}
        CHECK([copied count]==2&&[[copied objectAtIndex:0] isEqualToString:@"selected"]&&[copied objectAtIndex:0]!=first);
        NSArray *snapshot=[copied objectAtIndex:1];
        CHECK(snapshot!=nested&&[snapshot count]==1&&[snapshot objectAtIndex:0]==child);
        [first appendString:@"!"];[nested addObject:@"extra"];[child appendString:@"!"];
        CHECK([[retained objectAtIndex:0] isEqualToString:@"selected!"]&&[[retained objectAtIndex:1] count]==2);
        CHECK([[copied objectAtIndex:0] isEqualToString:@"selected"]&&[snapshot count]==1);
        CHECK([[snapshot objectAtIndex:0] isEqualToString:@"shared!"]);
        NSOrderedSet *all=[[NSOrderedSet alloc] initWithArray:source copyItems:NO];
        CHECK([all count]==4&&[all objectAtIndex:0]==outside);
        NSOrderedSet *allCopied=[[NSOrderedSet alloc] initWithOrderedSet:all copyItems:YES];
        CHECK([allCopied count]==4&&[allCopied objectAtIndex:0]!=outside);
        NSOrderedSet *whole=[NSOrderedSet orderedSetWithOrderedSet:all];
        CHECK([whole isEqualToOrderedSet:all]&&[whole objectAtIndex:0]==outside);
        NSOrderedSet *direct=[[NSOrderedSet alloc] initWithOrderedSet:all];
        CHECK([direct isEqualToOrderedSet:all]);[direct release];
        NSOrderedSet *selected=[NSOrderedSet orderedSetWithOrderedSet:all range:NSMakeRange(1,2) copyItems:NO];
        CHECK([selected count]==2&&[selected objectAtIndex:0]==first&&[selected objectAtIndex:1]==equal);
        NSMutableOrderedSet *partial=[[NSMutableOrderedSet alloc] initWithOrderedSet:all range:NSMakeRange(1,2) copyItems:YES];
        CHECK([partial count]==2&&[partial objectAtIndex:0]!=first&&[[partial objectAtIndex:0] isEqualToString:@"selected!"]);
        [partial removeObjectAtIndex:0];CHECK([partial count]==1&&[all count]==4);
        unsigned invalid=0;
        @try{(void)[NSOrderedSet orderedSetWithArray:source range:NSMakeRange(source.count,1) copyItems:NO];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++invalid;}
        @try{(void)[NSOrderedSet orderedSetWithOrderedSet:all range:NSMakeRange(1,NSUIntegerMax) copyItems:YES];}
        @catch(NSException *e){if([[e name] isEqualToString:@"NSRangeException"])++invalid;}
        CHECK(invalid==2);
        CHECK([[NSOrderedSet orderedSetWithOrderedSet:all range:NSMakeRange(all.count,0) copyItems:YES] count]==0);
        [partial release];[allCopied release];[all release];[copied release];[retained release];
        printf("PASS foundation-orderedset-range-construction: %u ordered range cases, copying, subclass and invalid ranges\n",cases);
    }
    return 0;
}
