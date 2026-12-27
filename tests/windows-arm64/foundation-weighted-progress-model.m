/* Ordinary user-visible progress model; no thread, timer or transport. */
#include <stdio.h>
#include <stdint.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL weighted progress line %d\n",__LINE__);return 1;}}while(0)
#define NEAR(a,b) (__builtin_fabs((a)-(b))<1e-10)
#ifdef __OBJC__
#import <Foundation/Foundation.h>
int main(void){@autoreleasepool{
    NSProgress *parent=[NSProgress discreteProgressWithTotalUnitCount:100];
    NSProgress *first=[NSProgress progressWithTotalUnitCount:10 parent:parent pendingUnitCount:40];
    NSProgress *second=[NSProgress discreteProgressWithTotalUnitCount:5];
    [parent addChild:second withPendingUnitCount:50];
    parent.completedUnitCount=5;first.completedUnitCount=5;second.completedUnitCount=2;
    CHECK(parent.completedUnitCount==5&&NEAR(parent.fractionCompleted,.45)&&!parent.finished);
    first.completedUnitCount=10;
    CHECK(parent.completedUnitCount==45&&NEAR(parent.fractionCompleted,.65));
    parent.completedUnitCount=50;
    CHECK(parent.completedUnitCount==50&&NEAR(parent.fractionCompleted,.70));
    second.completedUnitCount=5;
    CHECK(parent.completedUnitCount==100&&NEAR(parent.fractionCompleted,1)&&parent.finished);
    NSProgress *nested=[NSProgress discreteProgressWithTotalUnitCount:20];
    NSProgress *branch=[NSProgress progressWithTotalUnitCount:10 parent:nested pendingUnitCount:20];
    NSProgress *leaf=[NSProgress progressWithTotalUnitCount:8 parent:branch pendingUnitCount:10];
    leaf.completedUnitCount=4;
    CHECK(nested.completedUnitCount==0&&NEAR(nested.fractionCompleted,.5));
    leaf.completedUnitCount=8;
    CHECK(nested.completedUnitCount==20&&nested.finished);
    // 64 unfinished nested nodes, so exponential subtree re-visits
    // could not complete this ordinary model query.
    NSProgress *deep=[NSProgress discreteProgressWithTotalUnitCount:2],*tail=deep;
    for(unsigned i=0;i<64;++i)tail=[NSProgress progressWithTotalUnitCount:2 parent:tail pendingUnitCount:2];
    tail.completedUnitCount=1;
    CHECK(deep.completedUnitCount==0&&NEAR(deep.fractionCompleted,.5)&&!deep.finished);
    tail.completedUnitCount=2;CHECK(deep.completedUnitCount==2&&deep.finished);
    NSProgress *empty=[NSProgress discreteProgressWithTotalUnitCount:0];
    CHECK(empty.indeterminate&&!empty.finished&&NEAR(empty.fractionCompleted,0));
    empty.totalUnitCount=7;empty.completedUnitCount=-1;
    CHECK(empty.indeterminate&&!empty.finished&&NEAR(empty.fractionCompleted,0));
    empty.totalUnitCount=-1;empty.completedUnitCount=2;
    CHECK(empty.indeterminate&&!empty.finished&&NEAR(empty.fractionCompleted,0));
    NSProgress *separate=[NSProgress discreteProgressWithTotalUnitCount:10];
    BOOL rejected=NO;
    @try{[separate addChild:leaf withPendingUnitCount:1];}
    @catch(NSException *e){rejected=[e.name isEqual:NSInvalidArgumentException];}CHECK(rejected);
    rejected=NO;
    @try{[leaf addChild:nested withPendingUnitCount:1];}
    @catch(NSException *e){rejected=[e.name isEqual:NSInvalidArgumentException];}CHECK(rejected);
    CHECK(nested.completedUnitCount==20&&nested.finished);
    NSProgress *survivor=[[NSProgress alloc]init];survivor.totalUnitCount=5;
    NSProgress *temporary=[[NSProgress alloc]init];temporary.totalUnitCount=7;
    [temporary addChild:survivor withPendingUnitCount:7];[temporary release];
    [separate addChild:survivor withPendingUnitCount:10];survivor.completedUnitCount=5;
    CHECK(separate.finished&&separate.completedUnitCount==10);[survivor release];
    puts("PASS foundation-weighted-progress-model");return 0;
}}
#else
#include "../../src/foundation/progressaggregate.h"
int main(void) {
    unsigned long comparisons=0;
    for(int64_t total=1;total<=20;++total)for(int64_t direct=0;direct<=total;++direct)
      for(int64_t w1=0;w1<=total-direct;++w1)for(int64_t w2=0;w2<=total-direct-w1;++w2)
        for(int64_t a=0;a<=4;++a)for(int64_t b=0;b<=7;++b){
            MWProgressWeight w={0,0};
            mw_progress_weight(&w,w1,(double)a/4,a==4);
            mw_progress_weight(&w,w2,(double)b/7,b==7);
            MWProgressSnapshot snap=mw_progress_snapshot(total,direct,w);
            int64_t expected=direct+(a==4?w1:0)+(b==7?w2:0);
            // Independent rational formula using denominator 28.
            double fraction=(double)(direct*28+w1*a*7+w2*b*4)/(total*28);
            CHECK(snap.completed==expected&&NEAR(snap.fraction,fraction));
            CHECK(!snap.indeterminate&&snap.finished==(expected>=total));
            ++comparisons;
        }
    CHECK(mw_progress_add(INT64_MAX-2,10)==INT64_MAX);
    CHECK(mw_progress_add(INT64_MIN+2,-10)==INT64_MIN);
    CHECK(mw_progress_subtract_weight(INT64_MIN+2,10)==INT64_MIN);
    CHECK(mw_progress_subtract_weight(50,40)==10);
    CHECK(mw_progress_indeterminate(-1,2)&&mw_progress_indeterminate(3,-1)&&mw_progress_indeterminate(0,0));
    CHECK(mw_progress_fraction(0,0,0)==0&&mw_progress_fraction(5,-1,2)==0);
    MWProgressWeight w={0,0};mw_progress_weight(&w,INT64_MAX,1,true);mw_progress_weight(&w,10,1,true);CHECK(w.finished==INT64_MAX);
    printf("PASS foundation-weighted-progress-model host: %lu independent rational weighted progress comparisons, signed boundary checks\n",comparisons);return 0;
}
#endif
