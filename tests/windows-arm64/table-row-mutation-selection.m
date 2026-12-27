/* Queue-style insertion/removal/move selection: host identity-map oracle and detached guest. */
#include <stdio.h>
#include "../../src/appkit/table_selection_index.h"
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void) {
 unsigned long ins=0,del=0,moves=0;
 for(ptrdiff_t n=0;n<9;n++)for(unsigned mask=0;mask<(1u<<n);mask++){
    ptrdiff_t model[9],old=0,count=0;
    for(ptrdiff_t j=0;j<n;j++)model[j]=(mask&(1u<<j))?-2:old++;
    for(ptrdiff_t i=-1;i<old;i++){
        ptrdiff_t actual=i,expected=-1;
        for(ptrdiff_t j=0;j<n;j++){if(model[j]==i)expected=j;if(model[j]==-2)actual=mw_table_index_after_insert(actual,j);}
        CHECK(actual==expected);ins++;
    }
    for(ptrdiff_t j=0;j<n;j++)if(!(mask&(1u<<j)))model[count++]=j;
    for(ptrdiff_t i=-1;i<n;i++){
        ptrdiff_t actual=i,expected=-1;
        for(ptrdiff_t j=n;j>0;j--)if(mask&(1u<<(j-1)))actual=mw_table_index_after_remove(actual,j-1);
        for(ptrdiff_t j=0;j<count;j++)if(model[j]==i)expected=j;
        ptrdiff_t preceding=0;for(ptrdiff_t j=0;j<i;j++)if(mask&(1u<<j))preceding++;
        int removed=i>=0 && (mask&(1u<<i));
        CHECK(actual==expected && mw_table_index_after_remove_count(i,preceding,removed)==expected);del++;
    }
    for(ptrdiff_t from=0;from<count;from++)for(ptrdiff_t to=0;to<count;to++){
        ptrdiff_t remaining[9],permuted[9],k=0,v=0;
        for(ptrdiff_t j=0;j<count;j++)if(j!=from)remaining[k++]=model[j];
        for(ptrdiff_t j=0;j<count;j++)permuted[j]=j==to?model[from]:remaining[v++];
        for(ptrdiff_t i=0;i<count;i++){
            ptrdiff_t dest=mw_table_index_after_move(i,from,to);
            CHECK(dest>=0&&dest<count&&permuted[dest]==model[i]);moves++;
        }
    }
 }
 printf("PASS %lu bulk insert, %lu bulk remove, %lu composed move index cases\n",ins,del,moves);
 return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface QueueSource : NSObject <NSTableViewDataSource,NSTableViewDelegate>
@property(retain) NSMutableArray *items;
@property NSUInteger notices;
@property BOOL coherent;
@end
@implementation QueueSource
- (void)dealloc { [_items release];[super dealloc]; }
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t {return _items.count;}
- (void)tableViewSelectionDidChange:(NSNotification *)n {
    NSTableView *t=n.object;_notices++;_coherent=(t.selectedRow<0?!t.numberOfSelectedRows:[t isRowSelected:t.selectedRow]);
}
@end
static NSIndexSet *pair(NSUInteger a,NSUInteger b){NSMutableIndexSet *s=[NSMutableIndexSet indexSetWithIndex:a];[s addIndex:b];return s;}
static int guest(void){
 NSTableView *t=[[NSTableView alloc]initWithFrame:NSMakeRect(0,0,200,180)];
 QueueSource *q=[QueueSource new];q.items=[NSMutableArray arrayWithArray:@[@"A",@"B",@"C",@"D",@"E",@"F"]];
 t.dataSource=q;t.delegate=q;[t selectRow:4 byExtendingSelection:NO];[t selectRow:1 byExtendingSelection:YES];
 CHECK(t.selectedRow==1&&q.notices==2);
 NSIndexSet *initial=t.selectedRowIndexes;
 [q.items insertObject:@"X" atIndex:0];[q.items insertObject:@"Y" atIndex:3];[t insertRowsAtIndexes:pair(0,3) withAnimation:0];
 CHECK(t.numberOfRows==8&&[t.selectedRowIndexes isEqualToIndexSet:pair(2,6)]&&t.selectedRow==2&&[q.items[(NSUInteger)t.selectedRow] isEqual:@"B"]&&q.notices==2);
 CHECK([initial isEqualToIndexSet:pair(1,4)]);
 [t beginUpdates];[t beginUpdates];
 id item=[[q.items[6] retain] autorelease];[q.items removeObjectAtIndex:6];[q.items insertObject:item atIndex:1];[t moveRowAtIndex:6 toIndex:1];
 CHECK(t.numberOfRows==8&&[t.selectedRowIndexes isEqualToIndexSet:pair(1,3)]&&t.selectedRow==3);
 [q.items removeObjectAtIndex:5];[q.items removeObjectAtIndex:0];[t removeRowsAtIndexes:pair(0,5) withAnimation:0];
 CHECK(t.numberOfRows==6&&[t.selectedRowIndexes isEqualToIndexSet:pair(0,2)]&&t.selectedRow==2&&q.notices==2);
 [q.items removeObjectAtIndex:2];[t removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:2] withAnimation:0];
 CHECK(t.numberOfRows==5&&t.selectedRow==0&&t.numberOfSelectedRows==1&&[q.items[0] isEqual:@"E"]&&q.notices==3&&q.coherent);
 [t endUpdates];[t endUpdates];CHECK(t.numberOfRows==5&&t.selectedRow==0&&q.notices==3);
 NSTableColumn *c=[[NSTableColumn alloc]initWithIdentifier:@"col"];[t addTableColumn:c];[c release];
 [t selectColumn:0 byExtendingSelection:NO];NSUInteger before=q.notices;
 [q.items addObject:@"Z"];[t insertRowsAtIndexes:[NSIndexSet indexSetWithIndex:5] withAnimation:0];
 CHECK(t.numberOfRows==6&&t.selectedColumn==0&&t.numberOfSelectedRows==0&&q.notices==before);
 BOOL raised=NO;@try{[t removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:6] withAnimation:0];}@catch(NSException *e){raised=[e.name isEqual:NSRangeException];}
 CHECK(raised&&t.numberOfRows==6&&t.selectedColumn==0);
 t.delegate=nil;t.dataSource=nil;[t release];[q release];return 0;
}
#endif
int main(void){
 if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("TABLE ROW MUTATION SELECTION OK");}
#endif
 return 0;
}
