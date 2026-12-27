#import <Foundation/Foundation.h>
#include <stdio.h>
#define CK(x) do{if(!(x)){printf("FAIL ordered set line %d\n",__LINE__);return 1;}}while(0)
int main(void){ @autoreleasepool {
 id a=[NSMutableString stringWithString:@"same"],b=[NSMutableString stringWithString:@"same"];
 CK(a!=b && [a isEqual:b]);
 NSMutableOrderedSet *s=[NSMutableOrderedSet orderedSetWithArray:@[a,@"B",@"C"]];
 NSOrderedSet *other=[NSOrderedSet orderedSetWithArray:@[b,@"D",@"C",@"E"]];
 [s unionOrderedSet:other];CK([s count]==5&&[s objectAtIndex:0]==a&&[[s objectAtIndex:3] isEqual:@"D"]&&[[s lastObject] isEqual:@"E"]);
 [s intersectOrderedSet:other];CK([s count]==4&&[s objectAtIndex:0]==a&&[[s objectAtIndex:1] isEqual:@"C"]);
 [s minusOrderedSet:[NSOrderedSet orderedSetWithObject:b]];CK([s count]==3&&[[s firstObject] isEqual:@"C"]);
 [s unionSet:[NSSet setWithArray:@[@"D",@"X",@"Y"]]];CK([s count]==5&&[s containsObject:@"X"]&&[s containsObject:@"Y"]&&[[s objectAtIndex:1] isEqual:@"D"]);
 [s minusSet:[NSSet setWithArray:@[@"X",@"Y"]]];CK([s count]==3&&[[s lastObject] isEqual:@"E"]);
 [s intersectSet:[NSSet setWithArray:@[@"E",@"C"]]];CK([s count]==2&&[[s firstObject] isEqual:@"C"]&&[[s lastObject] isEqual:@"E"]);
 [s unionOrderedSet:s];[s intersectOrderedSet:s];CK([s count]==2);
 [s minusOrderedSet:s];CK([s count]==0&&[other count]==4);
 puts("PASS foundation-ordered-set-algebra");return 0;
}}
