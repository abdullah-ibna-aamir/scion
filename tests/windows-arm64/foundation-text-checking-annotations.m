/* Ordinary rich-text spell/grammar/replacement and search result models. */
#include <stdio.h>
#include <stdint.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL text annotations line %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
#import <Foundation/Foundation.h>
int main(void){@autoreleasepool{
    NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:@"(?<first>a)(?<second>b)?" options:0 error:NULL];
    CHECK(re!=nil&&re.numberOfCaptureGroups==2);
    NSRange raw[]={NSMakeRange(3,1),NSMakeRange(3,1),NSMakeRange(NSNotFound,0)};
    NSTextCheckingResult *match=[NSTextCheckingResult regularExpressionCheckingResultWithRanges:raw count:3 regularExpression:re];
    raw[0]=NSMakeRange(100,10);
    CHECK(match.resultType==NSTextCheckingTypeRegularExpression&&match.regularExpression==re&&match.numberOfRanges==3);
    CHECK(NSEqualRanges(match.range,NSMakeRange(3,1))&&NSEqualRanges([match rangeAtIndex:1],NSMakeRange(3,1)));
    CHECK([match rangeAtIndex:2].location==NSNotFound&&[match rangeWithName:@"second"].location==NSNotFound);
    CHECK(NSEqualRanges([match rangeWithName:@"first"],NSMakeRange(3,1)));
    NSTextCheckingResult *shift=[match resultByAdjustingRangesWithOffset:9];
    CHECK(shift!=match&&NSEqualRanges(shift.range,NSMakeRange(12,1))&&NSEqualRanges([shift rangeAtIndex:1],NSMakeRange(12,1)));
    CHECK([shift rangeAtIndex:2].location==NSNotFound&&shift.regularExpression==re);
    CHECK(NSEqualRanges([[shift resultByAdjustingRangesWithOffset:-9]range],match.range));
    NSTextCheckingResult *nativeModel=[re firstMatchInString:@"xa" options:0 range:NSMakeRange(0,2)];
    CHECK(nativeModel.resultType==NSTextCheckingTypeRegularExpression&&NSEqualRanges(nativeModel.range,NSMakeRange(1,1)));
    CHECK([nativeModel rangeAtIndex:2].location==NSNotFound);
    NSMutableString *replacement=[NSMutableString stringWithString:@"new"];
    NSTextCheckingResult *edit=[NSTextCheckingResult replacementCheckingResultWithRange:NSMakeRange(2,4) replacementString:replacement];
    [replacement appendString:@"er"];
    CHECK(edit.resultType==NSTextCheckingTypeReplacement&&[edit.replacementString isEqual:@"new"]&&edit.regularExpression==nil);
    NSTextCheckingResult *movedEdit=[edit resultByAdjustingRangesWithOffset:-2];
    CHECK(NSEqualRanges(movedEdit.range,NSMakeRange(0,4))&&movedEdit.resultType==NSTextCheckingTypeReplacement&&[movedEdit.replacementString isEqual:@"new"]);
    NSTextCheckingResult *spelling=[NSTextCheckingResult spellCheckingResultWithRange:NSMakeRange(12,3)];
    CHECK(spelling.resultType==NSTextCheckingTypeSpelling&&spelling.numberOfRanges==1&&spelling.replacementString==nil);
    CHECK([[spelling resultByAdjustingRangesWithOffset:3] resultType]==NSTextCheckingTypeSpelling);
    NSMutableString *message=[NSMutableString stringWithString:@"Wrong tense"];
    NSMutableString *word=[NSMutableString stringWithString:@"are"];
    NSMutableArray *corrections=[NSMutableArray arrayWithObject:word];
    NSMutableDictionary *detail=[NSMutableDictionary dictionaryWithDictionary:@{
        NSGrammarRange:[NSValue valueWithRange:NSMakeRange(2,3)],NSGrammarUserDescription:message,NSGrammarCorrections:corrections}];
    NSMutableArray *details=[NSMutableArray arrayWithObject:detail];
    NSTextCheckingResult *grammar=[NSTextCheckingResult grammarCheckingResultWithRange:NSMakeRange(6,10) details:details];
    [message appendString:@"!"];[word appendString:@"!"];[corrections removeAllObjects];[detail removeAllObjects];[details removeAllObjects];
    CHECK(grammar.resultType==NSTextCheckingTypeGrammar&&grammar.grammarDetails.count==1);
    NSDictionary *d=grammar.grammarDetails[0];
    CHECK([d[NSGrammarUserDescription]isEqual:@"Wrong tense"]&&[d[NSGrammarCorrections]isEqual:@[@"are"]]);
    CHECK(NSEqualRanges([d[NSGrammarRange]rangeValue],NSMakeRange(2,3)));
    NSTextCheckingResult *g2=[grammar resultByAdjustingRangesWithOffset:20];
    CHECK(NSEqualRanges(g2.range,NSMakeRange(26,10))&&g2.resultType==NSTextCheckingTypeGrammar);
    CHECK([g2.grammarDetails isEqual:grammar.grammarDetails]&&NSEqualRanges([g2.grammarDetails[0][NSGrammarRange]rangeValue],NSMakeRange(2,3)));
    BOOL rejected=NO;
    @try{[match resultByAdjustingRangesWithOffset:-4];}@catch(NSException *e){rejected=[e.name isEqual:NSRangeException];}
    CHECK(rejected&&NSEqualRanges(match.range,NSMakeRange(3,1)));
    rejected=NO;
    @try{[match resultByAdjustingRangesWithOffset:NSIntegerMax];}@catch(NSException *e){rejected=[e.name isEqual:NSRangeException];}
    CHECK(rejected);
    rejected=NO;
    @try{[match rangeAtIndex:3];}@catch(NSException *e){rejected=[e.name isEqual:NSRangeException];}CHECK(rejected);
    puts("PASS foundation-text-checking-annotations");return 0;
}}
#else
#include "../../src/foundation/textcheckingrange.h"
/* Compare using a wider signed arithmetic reference, independent of the
 * product's branchwise checked subtraction/addition. */
static uint64_t state=0xe992d91b04fd383dULL;
static uint64_t random64(void) {state^=state<<13;state^=state>>7;state^=state<<17;return state;}
static bool oracle(MWCheckingRange r,ptrdiff_t offset,size_t missing,bool allow,MWCheckingRange *out) {
    if(r.location==missing) {if(!allow||r.length)return false;*out=r;return true;}
    __int128 start=r.location,end=start+r.length,limit=missing;
    __int128 moved=start+offset;
    if(start>=limit||end>limit||moved<0||moved>=limit||moved+r.length>limit)return false;
    *out=(MWCheckingRange){(size_t)moved,r.length};return true;
}
static bool compare(MWCheckingRange input,ptrdiff_t delta,bool allow,size_t missing){
    MWCheckingRange expect={0,0},actual={0,0};
    bool a=oracle(input,delta,missing,allow,&expect),b=mw_checking_shift(input,delta,missing,allow,&actual);
    return a==b&&(!a||(actual.location==expect.location&&actual.length==expect.length));
}
int main(void){
    const size_t missing=(size_t)PTRDIFF_MAX;
    const size_t samples[]={0,1,2,10,100,missing-2,missing-1,missing,missing+1,SIZE_MAX-1,SIZE_MAX};
    const ptrdiff_t deltas[]={PTRDIFF_MIN,PTRDIFF_MIN+1,-100,-10,-2,-1,0,1,2,10,100,PTRDIFF_MAX-1,PTRDIFF_MAX};
    unsigned long checks=0;
    for(size_t a=0;a<sizeof samples/sizeof samples[0];++a)for(size_t b=0;b<sizeof samples/sizeof samples[0];++b)
      for(size_t d=0;d<sizeof deltas/sizeof deltas[0];++d)for(unsigned allow=0;allow<2;++allow){
        CHECK(compare((MWCheckingRange){samples[a],samples[b]},deltas[d],allow,missing));++checks;
      }
    for(size_t loc=0;loc<32;++loc)for(size_t len=0;len<32;++len)for(ptrdiff_t delta=-48;delta<=48;++delta){
       CHECK(compare((MWCheckingRange){loc,len},delta,true,missing));++checks;
    }
    for(unsigned i=0;i<1000000;++i){
       size_t loc=(i&3)?(size_t)(random64()%1048576):(size_t)random64();
       size_t len=(i&4)?(size_t)(random64()%1048576):(size_t)random64();
       ptrdiff_t delta=(i&8)?(ptrdiff_t)(random64()%2097152)-1048576:(ptrdiff_t)random64();
       CHECK(compare((MWCheckingRange){loc,len},delta,(i&16)!=0,missing));++checks;
    }
    printf("PASS foundation-text-checking-annotations host: %lu wider-arithmetic range shift comparisons (missing captures and signed boundaries)\n",checks);return 0;
}
#endif
