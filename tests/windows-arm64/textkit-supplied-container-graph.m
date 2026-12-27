#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
/* Simulate removal then insertion at the prior slot, comparing all other
 * ordered object identities against the original sequence. */
static int host(void){
    unsigned tests=0;
    for(size_t count=0;count<=50;count++)for(size_t prior=0;prior<=count+1;prior++){
        size_t slots[54],len=0;
        for(size_t i=0;i<count;i++)if(i!=prior)slots[len++]=i;
        size_t where=mw_tk_replacement_index(prior,len);
        for(size_t i=len;i>where;i--)slots[i]=slots[i-1];
        slots[where]=999;len++;
        CHECK(len==count+(prior>=count)&&where==(prior<count?prior:count));
        for(size_t i=0;i<len;i++)CHECK(slots[i]==(i==where?999:i));
        tests++;
    }
    printf("PASS %u ordered container replacement positions and identity checks\n",tests);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <stdlib.h>
static int guest(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"external document"];
    NSLayoutManager *m=[NSLayoutManager new];
    NSTextContainer *original=[[NSTextContainer alloc]initWithSize:NSMakeSize(200,200)];
    NSTextContainer *spare=[[NSTextContainer alloc]initWithSize:NSMakeSize(180,180)];
    [s addLayoutManager:m];[s addLayoutManager:m];[m addTextContainer:original];[m addTextContainer:original];[m addTextContainer:spare];
    CHECK(s.layoutManagers.count==1&&m.textStorage==s&&m.textContainers.count==2&&original.layoutManager==m&&spare.layoutManager==m);
    NSTextView *v=[[NSTextView alloc]initWithFrame:NSMakeRect(0,0,200,200) textContainer:original];
    CHECK(v&&v.textContainer==original&&v.layoutManager==m&&v.textStorage==s&&original.textView==v&&m.textContainers.count==2);
    CHECK([v.string isEqual:@"external document"]);
    NSArray *snapshot=[[m.textContainers retain] autorelease];
    NSTextContainer *replacement=[[NSTextContainer alloc]initWithSize:NSMakeSize(160,200)];
    BOOL rejected=NO;@try{[v replaceTextContainer:(NSTextContainer *)(id)nil];}@catch(NSException *e){rejected=[e.name isEqual:NSInvalidArgumentException];}
    CHECK(rejected&&v.textContainer==original&&m.textContainers[0]==original);
    [v replaceTextContainer:replacement];
    CHECK(v.textStorage==s&&v.layoutManager==m&&v.textContainer==replacement&&replacement.textView==v&&replacement.layoutManager==m);
    CHECK(m.textContainers.count==2&&m.textContainers[0]==replacement&&m.textContainers[1]==spare);
    CHECK(original.textView==nil&&original.layoutManager==nil&&snapshot[0]==original);
    v.string=@"same graph";CHECK([s.string isEqual:@"same graph"]);
    [v release];CHECK(replacement.textView==nil&&m.textContainers[0]==replacement);
    [m removeTextContainerAtIndex:0];CHECK(replacement.layoutManager==nil&&m.textContainers.count==1);
    [s removeLayoutManager:m];CHECK(m.textStorage==nil&&s.layoutManagers.count==0);
    [m removeTextContainerAtIndex:0];CHECK(spare.layoutManager==nil);[m release];
    /* Convenience initializer owns its graph; keeping a container alive
     * after that view cannot leave a dangling reverse link. */
    NSTextView *autoView=[[NSTextView alloc]initWithFrame:NSMakeRect(0,0,200,100)];
    NSTextContainer *keep=[autoView.textContainer retain];CHECK(keep.textView==autoView&&keep.layoutManager==autoView.layoutManager);
    [autoView release];CHECK(keep.textView==nil&&keep.layoutManager==nil);
    [keep release];[replacement release];[spare release];[original release];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXTKIT SUPPLIED CONTAINER GRAPH OK");}
#endif
return 0;}
