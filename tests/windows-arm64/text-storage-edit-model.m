#include "../../src/appkit/textkit_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
/* Independent model: maintain edit marks on boundaries of a tiny document,
 * propagate boundary markers through replacement, fill the hull. */
static void oracle(unsigned char b[],size_t n,size_t p,size_t old,size_t add){
    unsigned char after[40]={0};
    for(size_t i=0;i<=n;i++)if(b[i]){
        if(i<p)after[i]=1;
        else if(i>p+old)after[i-old+add]=1;
        else {after[p]=1;after[p+add]=1;}
    }
    after[p]=after[p+add]=1;
    for(size_t i=0;i<=n-old+add;i++)b[i]=after[i];
}
static int host(void){
    unsigned cases=0;
    for(size_t n=0;n<10;n++)for(size_t p=0;p<=n;p++)for(size_t old=0;old<=n-p;old++)for(size_t add=0;add<=4;add++){
        size_t n2=n-old+add;MWTKEdit first={0};CHECK(mw_tk_record_edit(&first,2,(MWTKRange){p,old},add,n2));
        unsigned char marks[40]={0};oracle(marks,n,p,old,add);
        for(size_t q=0;q<=n2;q++)for(size_t del=0;del<=n2-q;del++)for(size_t ins=0;ins<=3;ins++){
            size_t n3=n2-del+ins;MWTKEdit e=first;unsigned char current[40];
            for(size_t i=0;i<40;i++)current[i]=marks[i];
            oracle(current,n2,q,del,ins);
            size_t lo=0,hi=n3;while(!current[lo])lo++;while(!current[hi])hi--;
            CHECK(mw_tk_record_edit(&e,2,(MWTKRange){q,del},ins,n3));
            CHECK(e.start==lo&&e.end==hi&&e.delta==(ptrdiff_t)n3-(ptrdiff_t)n&&e.mask==2);cases++;
        }
    }
    MWTKEdit e={0};CHECK(mw_tk_record_edit(&e,1,(MWTKRange){2,4},4,12));CHECK(mw_tk_record_edit(&e,2,(MWTKRange){1,1},0,11));
    CHECK(e.start==1&&e.end==5&&e.mask==3&&e.delta==-1);
    CHECK(!mw_tk_record_edit(&e,2,(MWTKRange){12,1},0,11));
    printf("PASS %u two-edit marker-oracle cases and mask/bounds tests\n",cases);return 0;
}
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
static int guest(void){
    NSTextStorage *s=[[NSTextStorage alloc]initWithString:@"abcdefghij"];
    CHECK(s.editedMask==0&&s.changeInLength==0);
    [s beginEditing];
    [s replaceCharactersInRange:NSMakeRange(2,1) withString:@"XYZ"];
    CHECK(s.editedMask==NSTextStorageEditedCharacters&&NSEqualRanges(s.editedRange,NSMakeRange(2,3))&&s.changeInLength==2);
    [s beginEditing];
    [s addAttribute:@"TestAttribute" value:@42 range:NSMakeRange(8,2)];
    CHECK(s.editedMask==(NSTextStorageEditedAttributes|NSTextStorageEditedCharacters)&&NSEqualRanges(s.editedRange,NSMakeRange(2,8))&&s.changeInLength==2);
    [s replaceCharactersInRange:NSMakeRange(0,1) withString:@""];
    CHECK(NSEqualRanges(s.editedRange,NSMakeRange(0,9))&&s.changeInLength==1);
    [s endEditing];CHECK(s.editedMask==3&&s.changeInLength==1);
    [s endEditing];CHECK(s.editedMask==0&&s.changeInLength==0);
    CHECK([s.string isEqual:@"bXYZdefghij"]&&[[s attribute:@"TestAttribute" atIndex:7 effectiveRange:NULL] isEqual:@42]);
    [s beginEditing];
    [s.mutableString appendString:@"!"];CHECK(s.editedMask==2&&NSEqualRanges(s.editedRange,NSMakeRange(11,1))&&s.changeInLength==1);
    [s replaceCharactersInRange:NSMakeRange(11,1) withString:@""];
    CHECK(NSEqualRanges(s.editedRange,NSMakeRange(11,0))&&s.changeInLength==0);
    [s endEditing];[s release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
@autoreleasepool{if(guest())return 1;puts("TEXT STORAGE EDIT MODEL OK");}
#endif
return 0;}
