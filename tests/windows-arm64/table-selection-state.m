/* Independent scalar permutation oracle; guest exercises public table selection state. */
#include <stdio.h>
#include "../../src/appkit/table_selection_index.h"
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
static int indexMaps(void) {
    unsigned moves=0, removals=0;
    for (ptrdiff_t n=1;n<=20;n++) for(ptrdiff_t from=0;from<n;from++) {
        ptrdiff_t reduced[20],k=0;
        for(ptrdiff_t j=0;j<n;j++)if(j!=from)reduced[k++]=j;
        for(ptrdiff_t i=-1;i<n;i++) {
            ptrdiff_t expected=-1;
            for(ptrdiff_t j=0;j<k;j++)if(reduced[j]==i)expected=j;
            if(mw_table_index_after_remove(i,from)!=expected) return 1;
            ++removals;
        }
        for(ptrdiff_t to=0;to<n;to++) {
            ptrdiff_t permutation[20],cursor=0;
            for(ptrdiff_t j=0;j<n;j++)permutation[j]=(j==to)?from:reduced[cursor++];
            for(ptrdiff_t i=-1;i<n;i++) {
                ptrdiff_t expected=-1;
                for(ptrdiff_t j=0;j<n;j++)if(permutation[j]==i)expected=j;
                if(mw_table_index_after_move(i,from,to)!=expected) return 1;
                ++moves;
            }
        }
    }
    printf("PASS %u column-index move and %u removal cases\n",moves,removals);
    return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface TableSelectionWitness : NSObject <NSTableViewDataSource,NSTableViewDelegate>
@property NSUInteger changes, vetoQueries;
@property BOOL allow;
@property(assign) NSTableView *table;
@property BOOL coherent;
@end
@implementation TableSelectionWitness
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return 6; }
- (BOOL)selectionShouldChangeInTableView:(NSTableView *)t { ++_vetoQueries; return _allow; }
- (void)tableViewSelectionDidChange:(NSNotification *)note {
    ++_changes;
    NSTableView *t=note.object;
    _coherent=t==_table && (!t.numberOfSelectedRows || !t.numberOfSelectedColumns) &&
        t.numberOfSelectedRows==(NSInteger)t.selectedRowIndexes.count &&
        t.numberOfSelectedColumns==(NSInteger)t.selectedColumnIndexes.count &&
        (t.selectedRow<0 ? t.numberOfSelectedRows==0 : [t isRowSelected:t.selectedRow]) &&
        (t.selectedColumn<0 ? t.numberOfSelectedColumns==0 : [t isColumnSelected:t.selectedColumn]);
}
@end
static NSIndexSet *one(NSUInteger i) { return [NSIndexSet indexSetWithIndex:i]; }
static NSIndexSet *pair(NSUInteger a,NSUInteger b) {
    NSMutableIndexSet *s=[NSMutableIndexSet indexSet]; [s addIndex:a]; [s addIndex:b]; return s;
}
static int selection(void) {
    NSTableView *t=[[NSTableView alloc] initWithFrame:NSMakeRect(0,0,400,150)];
    TableSelectionWitness *w=[[TableSelectionWitness alloc] init]; w.table=t; w.allow=YES;
    t.dataSource=w; t.delegate=w;
    NSTableColumn *a=[[NSTableColumn alloc] initWithIdentifier:@"A"];
    NSTableColumn *b=[[NSTableColumn alloc] initWithIdentifier:@"B"];
    NSTableColumn *c=[[NSTableColumn alloc] initWithIdentifier:@"C"];
    NSTableColumn *d=[[NSTableColumn alloc] initWithIdentifier:@"D"];
    for (NSTableColumn *col in @[a,b,c,d]) [t addTableColumn:col];
    CHECK("initial row and column selections empty",t.selectedRow==-1 && t.selectedColumn==-1 &&
          t.numberOfSelectedRows==0 && t.numberOfSelectedColumns==0);
    CHECK("defaults disallow user multiple and column selection",!t.allowsMultipleSelection && !t.allowsColumnSelection);
    [t selectColumnIndexes:pair(1,3) byExtendingSelection:NO];
    CHECK("programmatic multi-column selection ignores UI-only flags", t.numberOfSelectedColumns==2 &&
          t.selectedColumn==3 && [t isColumnSelected:1] && [t isColumnSelected:3] && ![t isColumnSelected:0]);
    CHECK("change notification sees coherent committed indexes",w.changes==1 && w.coherent && w.vetoQueries==0);
    NSIndexSet *snapshot=t.selectedColumnIndexes;
    [t selectColumn:0 byExtendingSelection:YES];
    CHECK("extension preserves old selection and last added lower index",t.selectedColumn==0 &&
          t.numberOfSelectedColumns==3 && [snapshot isEqualToIndexSet:pair(1,3)]);
    NSUInteger before=w.changes;
    [t selectColumn:0 byExtendingSelection:YES];
    CHECK("already-selected column extension does not create duplicate change",w.changes==before && t.selectedColumn==0);
    [t deselectColumn:0];
    CHECK("nearest existing index is selected after removing last",t.selectedColumn==1 &&
          [t.selectedColumnIndexes isEqualToIndexSet:pair(1,3)]);
    [t selectColumn:2 byExtendingSelection:YES]; [t deselectColumn:2];
    CHECK("deselect tie goes to column on left",t.selectedColumn==1);
    t.allowsEmptySelection=NO; [t selectColumn:1 byExtendingSelection:NO];
    before=w.changes; [t deselectAll:nil];
    CHECK("deselectAll honors nonempty-selection setting",w.changes==before && t.selectedColumn==1);
    [t deselectColumn:1];
    CHECK("explicit deselectColumn may empty selection",t.selectedColumn==-1 && t.numberOfSelectedColumns==0 && w.coherent);
    [t selectColumn:1 byExtendingSelection:NO]; [t selectColumn:3 byExtendingSelection:YES];
    [t moveColumn:3 toColumn:0];
    CHECK("column selection follows original moved objects",t.tableColumns[0]==d && t.tableColumns[2]==b &&
          [t.selectedColumnIndexes isEqualToIndexSet:pair(0,2)] && t.selectedColumn==0 && w.coherent);
    [t removeTableColumn:d];
    CHECK("removing selected column retains selection of surviving neighbor object",
          t.tableColumns[1]==b && [t.selectedColumnIndexes isEqualToIndexSet:one(1)] &&
          t.selectedColumn==1 && d.tableView==nil && w.coherent);
    [t removeTableColumn:a];
    CHECK("removing unselected preceding column updates index not identity",
          t.tableColumns[0]==b && t.selectedColumn==0 && [t isColumnSelected:0]);
    t.allowsMultipleSelection=YES; t.allowsEmptySelection=YES;
    w.allow=NO; before=w.changes;
    [t selectAll:nil];
    CHECK("selectAll action checks delegate",w.vetoQueries==1 && w.changes==before && t.numberOfSelectedColumns==1);
    w.allow=YES; [t selectAll:nil];
    CHECK("selectAll respects most recent column mode",t.numberOfSelectedColumns==2 && t.numberOfSelectedRows==0 &&
          t.selectedColumn==1 && w.vetoQueries==2);
    w.allow=NO; before=w.changes; [t deselectAll:nil];
    CHECK("deselectAll consults delegate when permitted",w.vetoQueries==3 && w.changes==before);
    w.allow=YES; [t deselectAll:nil];
    CHECK("accepted deselectAll clears columns and posts change",t.selectedColumn==-1 && t.numberOfSelectedColumns==0 &&
          w.changes==before+1 && w.coherent);
    [t selectAll:nil];
    CHECK("bulk selection remembers most recent nonempty column mode",t.numberOfSelectedColumns==2);
    t.allowsMultipleSelection=NO;
    [t selectRow:3 byExtendingSelection:NO];
    CHECK("row selection replaces column selection",t.selectedRow==3 && t.selectedColumn==-1 &&
          t.numberOfSelectedRows==1 && t.numberOfSelectedColumns==0 && w.coherent);
    [t selectRow:1 byExtendingSelection:YES];
    CHECK("direct row selection may extend despite user multi-selection restriction",t.selectedRow==1 &&
          [t.selectedRowIndexes isEqualToIndexSet:pair(1,3)]);
    [t selectRow:2 byExtendingSelection:YES]; [t deselectRow:2];
    CHECK("row deselection selects nearest prior row on tie",t.selectedRow==1);
    before=w.changes; [t selectAll:nil];
    CHECK("bulk selectAll does not ignore user multiple-selection restriction",w.changes==before &&
          t.numberOfSelectedRows==2);
    t.allowsMultipleSelection=YES; [t selectAll:nil];
    CHECK("selectAll now uses row mode",t.numberOfSelectedRows==6 && t.numberOfSelectedColumns==0);
    t.allowsEmptySelection=NO; [t selectRow:4 byExtendingSelection:NO]; [t deselectRow:4];
    CHECK("direct row deselection may leave no rows despite nonempty setting",t.selectedRow==-1 &&
          t.numberOfSelectedRows==0 && w.coherent);
    CHECK("out-of-range selection queries are false",![t isColumnSelected:-1] && ![t isColumnSelected:999] &&
          ![t isRowSelected:-1] && ![t isRowSelected:999]);
    t.delegate=nil; t.dataSource=nil;
    [t release]; [a release]; [b release]; [c release]; [d release]; [w release];
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(indexMaps() || selection())return 1; puts("TABLE SELECTION STATE OK"); }
#else
    if(indexMaps())return 1;
    puts("TABLE SELECTION INDEX HOST OK");
#endif
    return 0;
}
