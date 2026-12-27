/* Detached hierarchical outline: selection follows visible object identities. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
@interface Node : NSObject
@property(retain) NSMutableArray *children;
@end
@implementation Node
- (void)dealloc {[_children release];[super dealloc];}
@end
static Node *node(NSArray *children) {
 Node *n=[[[Node alloc]init]autorelease];n.children=[NSMutableArray arrayWithArray:children];return n;
}
@interface OutlineSource : NSObject <NSOutlineViewDataSource>
@property(retain) NSMutableArray *roots;
@property NSUInteger changes;
@property BOOL coherent;
- (void)changed:(NSNotification *)n;
@end
@implementation OutlineSource
- (void)dealloc {[_roots release];[super dealloc];}
- (NSArray *)items:(id)item {return item?[(Node*)item children]:_roots;}
- (NSInteger)outlineView:(NSOutlineView *)v numberOfChildrenOfItem:(id)i{return [self items:i].count;}
- (id)outlineView:(NSOutlineView *)v child:(NSInteger)j ofItem:(id)i{return [self items:i][(NSUInteger)j];}
- (BOOL)outlineView:(NSOutlineView *)v isItemExpandable:(id)i{return [self items:i].count>0;}
- (void)changed:(NSNotification *)n {
 NSOutlineView *v=n.object;_changes++;
 _coherent=v.selectedRow<0?!v.numberOfSelectedRows:([v isRowSelected:v.selectedRow]&&[v itemAtRow:v.selectedRow]!=nil);
}
@end
static int guest(void){
 Node *a1=node(@[]),*a2=node(@[]),*b1=node(@[]),*a=node(@[a1,a2]),*b=node(@[b1]),*c=node(@[]);
 OutlineSource *src=[OutlineSource new];src.roots=[NSMutableArray arrayWithArray:@[a,b,c]];
 NSOutlineView *v=[[NSOutlineView alloc]initWithFrame:NSMakeRect(0,0,240,200)];v.dataSource=src;
 NSNotificationCenter *nc=[NSNotificationCenter defaultCenter];[nc addObserver:src selector:@selector(changed:) name:NSOutlineViewSelectionDidChangeNotification object:v];
 CHECK(v.numberOfRows==3);
 [v selectRow:2 byExtendingSelection:NO];
 CHECK(v.selectedRow==2&&[v itemAtRow:2]==c&&src.changes==1);
 [v expandItem:a];CHECK(v.numberOfRows==5&&v.selectedRow==4&&[v itemAtRow:4]==c&&src.changes==1);
 [v expandItem:b];CHECK(v.numberOfRows==6&&v.selectedRow==5&&[v itemAtRow:5]==c);
 [v selectRow:2 byExtendingSelection:YES];
 CHECK(v.numberOfSelectedRows==2&&v.selectedRow==2&&[v itemAtRow:2]==a2&&src.changes==2);
 [v collapseItem:a];
 CHECK(v.numberOfRows==4&&v.numberOfSelectedRows==1&&v.selectedRow==3&&[v itemAtRow:3]==c&&src.changes==3&&src.coherent);
 [v expandItem:a];CHECK(v.numberOfRows==6&&v.numberOfSelectedRows==1&&v.selectedRow==5&&![v isRowSelected:2]&&src.changes==3);
 [src.roots insertObject:node(@[]) atIndex:0];[v reloadData];
 CHECK(v.numberOfRows==7&&[v itemAtRow:v.selectedRow]==c&&v.selectedRow==6&&src.changes==3);
 [v selectRow:[v rowForItem:a1] byExtendingSelection:NO];NSUInteger before=src.changes;
 [a.children removeObjectIdenticalTo:a1];[v reloadItem:a reloadChildren:YES];
 CHECK(v.numberOfRows==6&&v.selectedRow==-1&&v.numberOfSelectedRows==0&&src.changes==before+1&&src.coherent);
 NSTableColumn *column=[[NSTableColumn alloc]initWithIdentifier:@"tree"];[v addTableColumn:column];[column release];[v selectColumn:0 byExtendingSelection:NO];before=src.changes;
 [v collapseItem:b];CHECK(v.selectedColumn==0&&v.numberOfSelectedRows==0&&v.numberOfRows==5&&src.changes==before);
 [nc removeObserver:src];v.dataSource=nil;[v release];[src release];return 0;
}
int main(void){@autoreleasepool{if(guest())return 1;puts("OUTLINE VISIBLE SELECTION OK");}return 0;}
