// Ordinary valid NSCell case-insensitive text comparison.
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"CELL COMPARISON FAIL %d: %s\n",__LINE__,#c);return 1;}printf("PASS %d: %s\n",__LINE__,#c);}while(0)
int main(void){@autoreleasepool{
 NSCell *a=[[[NSCell alloc] initTextCell:@"Alpha"]autorelease],*b=[[[NSCell alloc] initTextCell:@"beta"]autorelease],*empty=[[[NSCell alloc] initTextCell:@""]autorelease];
 NSTextFieldCell *upper=[[[NSTextFieldCell alloc] initTextCell:@"ALPHA"]autorelease];
 CHECK([a compare:upper]==NSOrderedSame);CHECK([upper compare:a]==NSOrderedSame);
 CHECK([a compare:b]==NSOrderedAscending);CHECK([b compare:a]==NSOrderedDescending);
 CHECK([empty compare:a]==NSOrderedAscending);CHECK([a compare:empty]==NSOrderedDescending);
 b.stringValue=@"aLpHa";CHECK([a compare:b]==NSOrderedSame);
 CHECK([a.stringValue isEqualToString:@"Alpha"]&&[upper.stringValue isEqualToString:@"ALPHA"]);
 puts("CELL COMPARISON OK");return 0;
}}
