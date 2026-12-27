/* Hierarchical immutable selection model for ordinary collection/outline UIs. */
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(v) do{if(!(v)){fprintf(stderr,"foundation-hierarchical-index-path:%d %s\n",__LINE__,#v);return 1;}}while(0)
int main(void){@autoreleasepool{
    NSUInteger nodes[]={2,0,5,9};
    NSIndexPath *root=[[[NSIndexPath alloc]init]autorelease];
    CHECK(root.length==0&&[root indexAtPosition:0]==NSNotFound);
    NSIndexPath *detail=[NSIndexPath indexPathWithIndexes:nodes length:4];nodes[0]=99;
    CHECK(detail.length==4&&[detail indexAtPosition:0]==2&&[detail indexAtPosition:3]==9);
    NSIndexPath *p=[detail indexPathByRemovingLastIndex],*child=[p indexPathByAddingIndex:9];
    CHECK(p.length==3&&[p indexAtPosition:3]==NSNotFound&&[child isEqual:detail]&&child.hash==detail.hash);
    CHECK([[root indexPathByRemovingLastIndex] length]==0&&[[[root indexPathByAddingIndex:4] indexPathByRemovingLastIndex] isEqual:root]);
    CHECK([detail compare:p]==NSOrderedDescending&&[p compare:detail]==NSOrderedAscending&&[child compare:detail]==NSOrderedSame);
    NSIndexPath *sibling=[p indexPathByAddingIndex:12];CHECK([detail compare:sibling]==NSOrderedAscending);
    NSUInteger a[]={42,42,42,42,42,42};
    [detail getIndexes:a+1 range:NSMakeRange(1,2)];
    CHECK(a[0]==42&&a[1]==0&&a[2]==5&&a[3]==42);
    [detail getIndexes:a range:NSMakeRange(4,0)];CHECK(a[0]==42);
    [detail getIndexes:a];CHECK(a[0]==2&&a[1]==0&&a[2]==5&&a[3]==9&&a[4]==42);
    BOOL rangeError=NO;
    @try{[detail getIndexes:a range:NSMakeRange(3,2)];}@catch(NSException *ex){rangeError=[ex.name isEqualToString:NSRangeException];}
    CHECK(rangeError&&a[0]==2&&a[1]==0);
    rangeError=NO;@try{[detail getIndexes:a range:NSMakeRange(NSUIntegerMax,2)];}@catch(NSException *ex){rangeError=[ex.name isEqualToString:NSRangeException];}
    CHECK(rangeError&&a[0]==2);
    CHECK(([[NSSet setWithObjects:detail,child,sibling,nil] count]==2));
    NSIndexPath *snapshot=[detail copy];CHECK([snapshot isEqual:detail]);[snapshot release];
    NSIndexPath *deep=root;
    for(NSUInteger i=0;i<128;i++)deep=[deep indexPathByAddingIndex:i];
    CHECK(deep.length==128&&[deep indexAtPosition:127]==127);
    for(NSUInteger i=0;i<128;i++)deep=[deep indexPathByRemovingLastIndex];
    CHECK([deep isEqual:root]);
    // A path is an ordinary node location; it can address a hierarchy independently of AppKit.
    NSArray *tree=@[@[@"A",@"B"],@[@"C",@"D",@"E"]];NSUInteger pair[]={1,2};
    NSIndexPath *selection=[NSIndexPath indexPathWithIndexes:pair length:2];id selected=tree;
    for(NSUInteger pos=0;pos<selection.length;pos++)selected=[selected objectAtIndex:[selection indexAtPosition:pos]];
    CHECK([selected isEqual:@"E"]);
    puts("PASS foundation-hierarchical-index-path: immutable hierarchical nodes, bounded extraction, ordering and values");return 0;
}}
#else
#include "../../src/foundation/indexpathmodel.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define N 1093
struct path {size_t a[6],n;}; static struct path ps[N];static size_t count;
static void walk(struct path p){
    ps[count++]=p;
    if(p.n==6)return;
    const size_t digits[]={0,3,SIZE_MAX};
    for(size_t x=0;x<3;x++){struct path q=p;q.a[q.n++]=digits[x];walk(q);}
}
static size_t get_node(void *ctx,size_t pos){return ((struct path*)ctx)->a[pos];}
int main(void){
    struct path p={{0},0};walk(p);if(count!=N)return 1;
    size_t checks=0;
    // DFS pre-order of a sorted tree independently defines lexicographic path order.
    for(size_t i=0;i<count;i++)for(size_t j=0;j<count;j++){
        int expect=i==j?0:i<j?-1:1;
        if(mw_path_order(ps[i].a,ps[i].n,ps[j].n,get_node,&ps[j])!=expect)return 2;
        checks++;
    }
    for(size_t i=0;i<count;i++){
        for(size_t a=0;a<=8;a++)for(size_t b=0;b<=8;b++){
            bool expect=a+b<=ps[i].n;
            if(mw_path_valid_range(ps[i].n,a,b)!=expect)return 3;
            checks++;
        }
        if(mw_path_valid_range(ps[i].n,SIZE_MAX,2)||mw_path_valid_range(ps[i].n,0,SIZE_MAX))return 4;
        size_t bytes=99;
        if(!mw_path_storage(ps[i].n,&bytes)||bytes!=ps[i].n*sizeof(size_t))return 5;
        checks+=3;
    }
    size_t bytes=0;
    if(mw_path_storage(SIZE_MAX,&bytes)||mw_path_storage(SIZE_MAX/sizeof(size_t)+1,&bytes))return 6;
    printf("PASS foundation-hierarchical-index-path host: %zu DFS order/range/storage oracle comparisons\n",checks+2);return 0;
}
#endif
