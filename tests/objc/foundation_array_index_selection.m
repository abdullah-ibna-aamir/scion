/* Host: runs the actual traversal core against a separate ordinal/bit-mask
 * oracle. Guest: exercises all public array-selection forms, real NSIndexSet
 * and callback semantics without reading files or opening an application. */
#include <stddef.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/arrayselect.h"
#endif
#define DONE ((size_t)-1)
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
enum { ENUMERATE, FIRST_MATCH, ALL_MATCHES };
static const int values[]={3,7,2,7,9,4};
typedef struct {
    size_t n; unsigned selected, predicate, mode, stopAfter;
    bool sparse, reverse;
} Scenario;
typedef struct {
    size_t visited[6], visits, first;
    unsigned matches;
    bool wrong;
} Observed;

static bool test_value(unsigned p, int value) {
    switch(p) { case 0:return false; case 1:return !(value&1); case 2:return value==7; default:return true; }
}
/* Independently tabulated match bitsets for the six literal values above. */
static Observed reference(Scenario s) {
    static const unsigned mask[]={0, (1u<<2)|(1u<<5), (1u<<1)|(1u<<3), 63};
    Observed out={{0},0,DONE,0,false};
    for(size_t p=0;p<s.n;p++) {
        size_t i=s.reverse?s.n-1-p:p;
        if (!(s.selected & (1u<<i))) continue;
        out.visited[out.visits++]=i;
        if(s.mode!=ENUMERATE && (mask[s.predicate]&(1u<<i))) {
            if(s.mode==FIRST_MATCH) {out.first=i;break;}
            out.matches|=1u<<i;
        }
        if(s.stopAfter && out.visits==s.stopAfter)break;
    }
    return out;
}
static bool equal_out(Observed a, Observed b) {
    if(a.wrong || a.visits!=b.visits || a.first!=b.first || a.matches!=b.matches)return false;
    for(size_t i=0;i<a.visits;i++) if(a.visited[i]!=b.visited[i])return false;
    return true;
}

#ifndef __OBJC__
typedef struct { Scenario s; Observed out; } HostCase;
static size_t pick(void *p,size_t c,bool reverse) {
    HostCase *x=p;
    for(size_t i=c;i<x->s.n;) {
        if(x->s.selected&(1u<<i))return i;
        if(reverse && !i)break;
        i=reverse?i-1:i+1;
    }
    return DONE;
}
static MWArrayDecision visit(void *p,size_t i) {
    HostCase *x=p;
    if(i>=x->s.n || x->out.visits>=6)abort();
    x->out.visited[x->out.visits++]=i;
    bool match=x->s.mode!=ENUMERATE && test_value(x->s.predicate,values[i]);
    bool stop=x->s.stopAfter && x->out.visits==x->s.stopAfter;
    return (MWArrayDecision){match,stop};
}
static void collect(void *p,size_t i) { ((HostCase *)p)->out.matches|=1u<<i; }
static Observed run_case(Scenario s) {
    HostCase x={s,{{0},0,DONE,0,false}};
    x.out.first=mw_array_select(&x,s.n,s.reverse,s.mode==FIRST_MATCH,
        s.sparse?pick:NULL,visit,s.mode==ALL_MATCHES?collect:NULL);
    return x.out;
}
#else
static Observed run_case(Scenario s) {
    @autoreleasepool {
        NSMutableArray *builder=[NSMutableArray array];
        NSMutableIndexSet *selected=[NSMutableIndexSet indexSet];
        for(size_t i=0;i<s.n;i++) {
            [builder addObject:[NSNumber numberWithInt:values[i]]];
            if(s.selected&(1u<<i))[selected addIndex:i];
        }
        NSArray *a=[NSArray arrayWithArray:builder];
        __block Observed out={{0},0,DONE,0,false};
        BOOL (^predicate)(id,NSUInteger,BOOL *)=^BOOL(id obj,NSUInteger i,BOOL *stop) {
            if(i>=s.n || out.visits>=6 || [obj intValue]!=values[i]) {out.wrong=true; *stop=YES; return NO;}
            out.visited[out.visits++]=i;
            if(s.stopAfter && out.visits==s.stopAfter)*stop=YES;
            return s.mode!=ENUMERATE && test_value(s.predicate,[obj intValue]);
        };
        void (^enumerator)(id,NSUInteger,BOOL *)=^(id obj,NSUInteger i,BOOL *stop) {
            (void)predicate(obj,i,stop);
        };
        NSEnumerationOptions opts=s.reverse?NSEnumerationReverse:0;
        if(s.mode==ENUMERATE) {
            if(s.sparse)[a enumerateObjectsAtIndexes:selected options:opts usingBlock:enumerator];
            else if(opts)[a enumerateObjectsWithOptions:opts usingBlock:enumerator];
            else [a enumerateObjectsUsingBlock:enumerator];
        } else if(s.mode==FIRST_MATCH) {
            NSUInteger found=s.sparse?[a indexOfObjectAtIndexes:selected options:opts passingTest:predicate]:
                opts?[a indexOfObjectWithOptions:opts passingTest:predicate]:[a indexOfObjectPassingTest:predicate];
            out.first=found==NSNotFound?DONE:found;
        } else {
            NSIndexSet *hits=s.sparse?[a indexesOfObjectsAtIndexes:selected options:opts passingTest:predicate]:
                opts?[a indexesOfObjectsWithOptions:opts passingTest:predicate]:[a indexesOfObjectsPassingTest:predicate];
            if(!hits || [hits isKindOfClass:[NSMutableIndexSet class]])out.wrong=true;
            NSUInteger n=0;
            for(NSUInteger i=[hits firstIndex];i!=NSNotFound;i=[hits indexGreaterThanIndex:i]) {
                if(i>=s.n || ++n>6){out.wrong=true;break;}
                out.matches|=1u<<i;
            }
            if([hits count]!=n)out.wrong=true;
        }
        return out;
    }
}
#endif

static int matrix(void) {
    unsigned tested=0;
    const unsigned stops[]={0,1,3};
    for(size_t n=0;n<=6;n++) {
        unsigned limit=1u<<n;
        for(unsigned sparse=0;sparse<=1;sparse++)
        for(unsigned selection=0;selection<limit;selection++) {
            if(!sparse && selection!=limit-1)continue;
            for(unsigned rev=0;rev<2;rev++) for(unsigned t=0;t<3;t++)
            for(unsigned mode=0;mode<3;mode++) for(unsigned pred=0;pred<(mode==ENUMERATE?1u:4u);pred++) {
                Scenario s={n,selection,pred,mode,stops[t],sparse,rev};
                if(!equal_out(run_case(s),reference(s))) {
                    printf("FAIL n=%zu mask=%u sparse=%u reverse=%u stop=%u mode=%u predicate=%u\n",
                        n,selection,sparse,rev,stops[t],mode,pred);
                    return 1;
                }
                ++tested;
            }
        }
    }
    printf("PASS %u array-selection scenarios across sparse/full indexes, order, predicate and stop\n",tested);
    return 0;
}
#ifdef __OBJC__
@interface SelectionSubclass : NSArray { @public NSUInteger reads; }
@end
@implementation SelectionSubclass
- (NSUInteger)count { return 12; }
- (id)objectAtIndex:(NSUInteger)i { ++reads; return [NSNumber numberWithUnsignedInteger:i*3+1]; }
@end
static int additional(void) {
    SelectionSubclass *a=[[[SelectionSubclass alloc] init] autorelease];
    NSMutableIndexSet *s=[NSMutableIndexSet indexSet];
    [s addIndex:2];[s addIndex:7];[s addIndex:9];
    NSUInteger found=[a indexOfObjectAtIndexes:s options:0 passingTest:^BOOL(id obj,NSUInteger i,BOOL *stop) {
        if(i==7)*stop=YES;
        return [obj unsignedIntegerValue]==22;
    }];
    CHECK(found==7 && a->reads==2);
    a->reads=0;
    NSIndexSet *both=[a indexesOfObjectsAtIndexes:s options:NSEnumerationConcurrent|NSEnumerationReverse
        passingTest:^BOOL(id obj,NSUInteger i,BOOL *stop){return i!=2;}];
    CHECK([both count]==2 && [both containsIndex:7] && [both containsIndex:9] && a->reads==3);
    __block NSUInteger callbacks=0;
    [a enumerateObjectsAtIndexes:s options:NSEnumerationReverse usingBlock:^(id obj,NSUInteger i,BOOL *stop) {
        callbacks++; if(i==9)*stop=YES;
    }];
    CHECK(callbacks==1);
    puts("PASS subclass primitives and concurrent hint serial fallback");
    NSArray *x=@[@1,@2,@3];
    BOOL (^pred)(id,NSUInteger,BOOL *)=^BOOL(id obj,NSUInteger i,BOOL *stop){return YES;};
    unsigned caught=0;
    @try { [x indexOfObjectAtIndexes:nil options:0 passingTest:pred]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught; }
    @try { [x indexesOfObjectsWithOptions:0 passingTest:nil]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught; }
    @try { [x enumerateObjectsUsingBlock:nil]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSInvalidArgumentException"])++caught; }
    @try { [x indexesOfObjectsAtIndexes:[NSIndexSet indexSetWithIndex:3] options:0 passingTest:pred]; }
    @catch(NSException *e) { if([[e name] isEqualToString:@"NSRangeException"])++caught; }
    CHECK(caught==4);
    puts("PASS 4 public invalid-input cases");
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool {
        if(matrix()||additional())return 1;
        puts("PASS foundation-array-index-selection");
    }
#else
    if(matrix())return 1;
    puts("PASS array-selection host traversal");
#endif
    return 0;
}
