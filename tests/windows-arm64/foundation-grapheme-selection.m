#include <stdio.h>
#include <stdint.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/grapheme16.h"
static uint16_t at(const void *s,size_t i){return ((const uint16_t *)s)[i];}
#include "../data/unicode16/grapheme-vectors.h"
#endif
#define CHECK(x) do{if(!(x)){printf("FAIL grapheme selection %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
int main(void){@autoreleasepool{
 const uint16_t units[]={0x41,0x0301,0xd83d,0xdc69,0x200d,0xd83d,0xdcbb,
                         0xd83c,0xdde6,0xd83c,0xddfa,0x1100,0x1161,0x11a8,0x0d,0x0a,
                         0x915,0x94d,0x937,'Z'};
 static const NSUInteger bounds[]={0,2,7,11,14,16,19,20};
 NSString *s=[NSString stringWithCharacters:units length:20];
 for(NSUInteger k=0;k<7;k++)for(NSUInteger j=bounds[k];j<bounds[k+1];j++){
     NSRange r=[s rangeOfComposedCharacterSequenceAtIndex:j];
     CHECK(r.location==bounds[k]&&NSMaxRange(r)==bounds[k+1]);
     NSRange cursor=[s rangeOfComposedCharacterSequencesForRange:NSMakeRange(j,0)];
     CHECK(NSEqualRanges(r,cursor));
 }
 NSRange r=[s rangeOfComposedCharacterSequencesForRange:NSMakeRange(4,5)];CHECK(r.location==2&&NSMaxRange(r)==11);
 CHECK(NSEqualRanges([s rangeOfComposedCharacterSequencesForRange:NSMakeRange(20,0)],NSMakeRange(20,0)));
 __block NSUInteger count=0; __block BOOL good=YES;
 [s enumerateSubstringsInRange:NSMakeRange(0,[s length]) options:NSStringEnumerationByComposedCharacterSequences|NSStringEnumerationReverse|NSStringEnumerationSubstringNotRequired usingBlock:^(NSString *sub,NSRange a,NSRange b,BOOL *stop){
   if(sub||count>=7||a.location!=bounds[6-count]||NSMaxRange(a)!=bounds[7-count]||!NSEqualRanges(a,b)){good=NO;*stop=YES;} count++;
 }];
 CHECK(count==7&&good);
 puts("PASS foundation-grapheme-selection");return 0;
}}
#else
int main(void){
 unsigned rows=0,positions=0;
 for(size_t i=0;i<sizeof(vectors)/sizeof(vectors[0]);i++){
    size_t a=0;unsigned k=0;
    while(a<vectors[i].n){
       size_t b=mw_g_next(vectors[i].u,at,vectors[i].n,a);
       if(!(k+1<vectors[i].nb&&vectors[i].b[k]==a&&vectors[i].b[k+1]==b)){printf("vector %zu boundary %u want %u got %zu\n",i,k+1,vectors[i].b[k+1],b);return 1;}
       for(size_t j=a;j<b;j++){
           MWGSpan q=mw_g_containing(vectors[i].u,at,vectors[i].n,j);
           CHECK(q.location==a&&q.length==b-a);positions++;
       }
       a=b;k++;
    }
    CHECK(k+1==vectors[i].nb);rows++;
 }
 printf("PASS Unicode 16.0 grapheme break %u official rows, %u UTF-16 interior positions\n",rows,positions);
 return 0;
}
#endif
