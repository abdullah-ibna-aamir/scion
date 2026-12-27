/* Public model-only predicates for UI filtering. */
#include <stdio.h>
#include <stdint.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL compound filter line %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
#import <Foundation/Foundation.h>
int main(void) {@autoreleasepool{
    __block NSUInteger goodCalls=0,badCalls=0,lateCalls=0;
    NSPredicate *good=[NSPredicate predicateWithBlock:^BOOL(id object,NSDictionary *vars){(void)object;(void)vars;++goodCalls;return YES;}];
    NSPredicate *bad=[NSPredicate predicateWithBlock:^BOOL(id object,NSDictionary *vars){(void)object;(void)vars;++badCalls;return NO;}];
    NSPredicate *late=[NSPredicate predicateWithBlock:^BOOL(id object,NSDictionary *vars){(void)object;(void)vars;++lateCalls;return YES;}];
    NSMutableArray *children=[NSMutableArray arrayWithArray:@[good,bad,late]];
    NSCompoundPredicate *all=[NSCompoundPredicate andPredicateWithSubpredicates:children];
    CHECK(all.compoundPredicateType==NSAndPredicateType&&all.subpredicates.count==3);
    [children removeAllObjects];CHECK(all.subpredicates.count==3);
    CHECK(![all evaluateWithObject:nil]&&goodCalls==1&&badCalls==1&&lateCalls==0);
    NSCompoundPredicate *any=[NSCompoundPredicate orPredicateWithSubpredicates:@[bad,good,late]];
    CHECK([any evaluateWithObject:nil]&&goodCalls==2&&badCalls==2&&lateCalls==0);
    CHECK([[NSCompoundPredicate notPredicateWithSubpredicate:all]evaluateWithObject:nil]);
    CHECK(goodCalls==3&&badCalls==3&&lateCalls==0);
    CHECK([[NSCompoundPredicate andPredicateWithSubpredicates:@[]]evaluateWithObject:nil]);
    CHECK(![[NSCompoundPredicate orPredicateWithSubpredicates:@[]]evaluateWithObject:nil]);
    NSPredicate *match=[NSPredicate predicateWithFormat:@"SELF == $selected"];
    NSPredicate *varsMatch=[NSPredicate predicateWithBlock:^BOOL(id object,NSDictionary *vars){
        return [object isEqual:vars[@"selected"]];
    }];
    NSCompoundPredicate *nested=[NSCompoundPredicate andPredicateWithSubpredicates:@[
        match,[NSCompoundPredicate orPredicateWithSubpredicates:@[[NSPredicate predicateWithValue:NO],varsMatch]]
    ]];
    CHECK([nested evaluateWithObject:@"blue" substitutionVariables:@{@"selected":@"blue"}]);
    CHECK(![nested evaluateWithObject:@"green" substitutionVariables:@{@"selected":@"blue"}]);
    NSPredicate *notGreen=[NSCompoundPredicate notPredicateWithSubpredicate:[NSPredicate predicateWithFormat:@"SELF == 'green'"]];
    NSPredicate *redOrBlue=[NSCompoundPredicate orPredicateWithSubpredicates:@[
        [NSPredicate predicateWithFormat:@"SELF == 'red'"],[NSPredicate predicateWithFormat:@"SELF == 'blue'"]
    ]];
    NSArray *items=@[@"green",@"red",@"blue",@"white",@"blue"];
    NSCompoundPredicate *filter=[NSCompoundPredicate andPredicateWithSubpredicates:@[notGreen,redOrBlue]];
    CHECK([[items filteredArrayUsingPredicate:filter]isEqual:@[@"red",@"blue",@"blue"]]);
    NSMutableArray *m=[items mutableCopy]; [m filterUsingPredicate:filter];
    CHECK([m isEqual:@[@"red",@"blue",@"blue"]]);[m release];
    NSPredicate *copy=[[filter copy]autorelease];CHECK([copy evaluateWithObject:@"blue"]&&![copy evaluateWithObject:@"green"]);
    CHECK([filter.predicateFormat rangeOfString:@" AND "].location!=NSNotFound);
    CHECK([filter.predicateFormat rangeOfString:@" OR "].location!=NSNotFound);
    BOOL failed=NO;
    @try{[[[NSCompoundPredicate alloc]initWithType:NSNotPredicateType subpredicates:@[good,bad]]autorelease];}
    @catch(NSException *e){failed=[e.name isEqual:NSInvalidArgumentException];}CHECK(failed);
    failed=NO;
    @try{[[[NSCompoundPredicate alloc]initWithType:(NSCompoundPredicateType)77 subpredicates:@[]]autorelease];}
    @catch(NSException *e){failed=[e.name isEqual:NSInvalidArgumentException];}CHECK(failed);
    puts("PASS foundation-compound-filter-model");return 0;
}}
#else
#include "../../src/foundation/compoundpredicate.h"
typedef struct {uint32_t bits;size_t calls;bool order;} Truth;
static bool truth(void *c,size_t i){Truth *t=c;if(i!=t->calls)t->order=false;++t->calls;return ((t->bits>>i)&1u)!=0;}
typedef struct {Truth left,right; size_t calls;bool order;size_t width;} Nested;
static bool nested(void *c,size_t i) {
   Nested *n=c;if(i!=n->calls)n->order=false;++n->calls;bool out=false;
   Truth *t=i?&n->right:&n->left;
   if(!mw_compound_evaluate(i?MWPredicateOr:MWPredicateAnd,n->width,truth,t,&out))n->order=false;
   return out;
}
int main(void) {
    unsigned long checks=0;
    for(size_t n=0;n<=16;++n) {
        uint32_t full=(1u<<n)-1;
        for(uint32_t mask=0;mask<=full;++mask) {
            for(unsigned type=MWPredicateAnd;type<=MWPredicateOr;++type) {
                Truth t={mask,0,true};bool out=false;
                bool expected=type==MWPredicateAnd?mask==full:mask!=0;
                size_t visited=n;
                for(size_t k=0;k<n;++k)if(((mask>>k)&1u)!=(unsigned)(type==MWPredicateAnd)){visited=k+1;break;}
                CHECK(mw_compound_evaluate(type,n,truth,&t,&out));
                CHECK(out==expected&&t.calls==visited&&t.order);++checks;
            }
        }
    }
    for(unsigned bit=0;bit<=1;++bit){
        Truth t={bit,0,true};bool out=false;
        CHECK(mw_compound_evaluate(MWPredicateNot,1,truth,&t,&out)&&out==!bit&&t.calls==1);++checks;
    }
    for(unsigned a=0;a<16;++a)for(unsigned b=0;b<16;++b){
        Nested n={{a,0,true},{b,0,true},0,true,4};bool out=false;
        CHECK(mw_compound_evaluate(MWPredicateAnd,2,nested,&n,&out));
        CHECK(out==(a==15&&b!=0)&&n.order&&n.left.order&&n.right.order);
        CHECK(n.calls==(a==15?2u:1u)&&((a==15)||(n.right.calls==0)));++checks;
    }
    Truth t={0,0,true};bool result=false;
    CHECK(!mw_compound_evaluate(MWPredicateNot,0,truth,&t,&result));
    CHECK(!mw_compound_evaluate(MWPredicateNot,2,truth,&t,&result));
    CHECK(!mw_compound_evaluate(9,1,truth,&t,&result));
    CHECK(t.calls==0);
    printf("PASS foundation-compound-filter-model host: %lu exhaustive truth table, ordering and nested short-circuit comparisons\n",checks);return 0;
}
#endif
