/* Ordinary detached grid model and layout; no native window or actual app. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
@interface GridTenPointView : NSView @end
@implementation GridTenPointView
- (NSSize)intrinsicContentSize { return NSMakeSize(10,10); }
@end
static NSView *tile(void) { return [[[GridTenPointView alloc] initWithFrame:NSMakeRect(0,0,10,10)] autorelease]; }
static BOOL tileAt(NSGridView *g, NSView *v, NSInteger col, NSInteger row) {
    NSGridCell *cell=[g cellAtColumnIndex:col rowIndex:row];
    return cell.contentView==v && cell.column==[g columnAtIndex:col] && cell.row==[g rowAtIndex:row] &&
           [g cellForView:v]==cell && v.superview==g;
}
static BOOL positioned(NSView *v,CGFloat x,CGFloat y) {
    NSRect f=v.frame; return fabs(f.origin.x-x)<1e-8 && fabs(f.origin.y-y)<1e-8 &&
        f.size.width==10 && f.size.height==10;
}
int main(void) { @autoreleasepool {
    NSView *a=tile(), *b=tile(), *c=tile(), *d=tile(), *e=tile(), *f=tile(), *g=tile(), *h=tile();
    NSView *nested=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,3,3)] autorelease];
    [a addSubview:nested];
    NSGridView *grid=[NSGridView gridViewWithViews:@[@[a,b],@[c,d]]];
    grid.rowSpacing=6; grid.columnSpacing=6;
    NSGridRow *r0=[grid rowAtIndex:0], *r1=[grid rowAtIndex:1];
    NSGridColumn *c0=[grid columnAtIndex:0], *c1=[grid columnAtIndex:1];
    NSGridCell *ca=[grid cellAtColumnIndex:0 rowIndex:0], *cb=[grid cellAtColumnIndex:1 rowIndex:0];
    CHECK("initial 2x2 grid identifies public row and column objects",
          grid.numberOfRows==2 && grid.numberOfColumns==2 && tileAt(grid,a,0,0) && tileAt(grid,d,1,1));
    CHECK("cellForView finds nested descendants of content view", [grid cellForView:nested]==ca);
    CHECK("cellForView does not match unrelated view, grid itself or nil",
          [grid cellForView:e]==nil && [grid cellForView:grid]==nil && [grid cellForView:nil]==nil);
    [grid layoutSubtreeIfNeeded];
    CHECK("baseline grid layout places both axes",positioned(a,0,0)&&positioned(d,16,16));
    NSGridColumn *inserted=[grid insertColumnAtIndex:1 withViews:@[e,f]];
    CHECK("middle column insertion preserves original columns and memberships",
          grid.numberOfColumns==3 && [grid columnAtIndex:0]==c0 && [grid columnAtIndex:1]==inserted &&
          [grid columnAtIndex:2]==c1 && [grid indexOfColumn:inserted]==1 && inserted.numberOfCells==2);
    CHECK("new column holds specified views and both previous cells remain identical",
          tileAt(grid,e,1,0)&&tileAt(grid,f,1,1)&&[grid cellAtColumnIndex:0 rowIndex:0]==ca &&
          [grid cellAtColumnIndex:2 rowIndex:0]==cb && [inserted cellAtIndex:1].contentView==f);
    [grid moveColumnAtIndex:2 toIndex:0];
    CHECK("moving last column to first shifts existing cells without re-creating",
          [grid columnAtIndex:0]==c1 && [grid columnAtIndex:1]==c0 && [grid columnAtIndex:2]==inserted &&
          [grid cellAtColumnIndex:0 rowIndex:0]==cb && [grid cellAtColumnIndex:1 rowIndex:0]==ca &&
          tileAt(grid,d,0,1)&&tileAt(grid,c,1,1)&&tileAt(grid,e,2,0));
    [grid moveRowAtIndex:0 toIndex:1];
    CHECK("moving a row preserves row identity, cell identity and nested view lookup",
          [grid rowAtIndex:0]==r1 && [grid rowAtIndex:1]==r0 &&
          [grid indexOfRow:r0]==1 && [grid cellAtColumnIndex:1 rowIndex:1]==ca &&
          [grid cellForView:nested]==ca && [r0 cellAtIndex:0]==cb);
    [grid layoutSubtreeIfNeeded];
    CHECK("new cell frames reflect reordered logical dimensions",
          positioned(d,0,0)&&positioned(c,16,0)&&positioned(f,32,0)&&
          positioned(b,0,16)&&positioned(a,16,16)&&positioned(e,32,16));
    [grid moveRowAtIndex:1 toIndex:1]; [grid moveColumnAtIndex:1 toIndex:1];
    CHECK("same-index moves leave identities and order intact",
          [grid rowAtIndex:1]==r0 && [grid columnAtIndex:1]==c0 && [grid cellAtColumnIndex:1 rowIndex:1]==ca);
    NSView *empty=[NSGridCell emptyContentView];
    NSGridRow *middle=[grid insertRowAtIndex:1 withViews:@[g,empty,h]];
    NSGridCell *removedRowCell=[grid cellAtColumnIndex:0 rowIndex:1];
    CHECK("inserting row with empty sentinel creates real cells and no sentinel subview",
          grid.numberOfRows==3 && [grid rowAtIndex:1]==middle && tileAt(grid,g,0,1)&&tileAt(grid,h,2,1)&&
          [grid cellAtColumnIndex:1 rowIndex:1].contentView==nil && empty.superview==nil &&
          [grid cellForView:empty]==nil);
    [grid removeColumnAtIndex:1];
    CHECK("column removal detaches its views and stale cell containers",
          grid.numberOfColumns==2 && c0.numberOfCells==0 && ca.row==nil && ca.column==nil &&
          a.superview==nil && c.superview==nil && [grid cellForView:nested]==nil);
    CHECK("remaining cells stay mapped to same rows and columns after removal",
          [grid columnAtIndex:0]==c1 && [grid columnAtIndex:1]==inserted &&
          tileAt(grid,d,0,0) && tileAt(grid,f,1,0) && tileAt(grid,b,0,2) && tileAt(grid,e,1,2));
    [grid removeRowAtIndex:1];
    CHECK("removing row detaches its views and row model without dangling membership",
          grid.numberOfRows==2 && middle.numberOfCells==0 && removedRowCell.row==nil && removedRowCell.column==nil &&
          g.superview==nil && h.superview==nil && [grid cellForView:g]==nil);
    CHECK("row removal preserves remaining cell/view objects", [grid rowAtIndex:1]==r0 &&
          [grid cellAtColumnIndex:0 rowIndex:1]==cb && tileAt(grid,e,1,1));
    NSView *i=tile(),*j=tile(),*k=tile();
    NSGridColumn *third=[grid addColumnWithViews:@[i,j,k]];
    CHECK("column addition expands rows to hold all provided views",
          grid.numberOfRows==3 && grid.numberOfColumns==3 && third.numberOfCells==3 &&
          tileAt(grid,i,2,0)&&tileAt(grid,j,2,1)&&tileAt(grid,k,2,2));
    CHECK("new orthogonal row has empty cells in prior columns",
          [grid cellAtColumnIndex:0 rowIndex:2].contentView==nil && [grid cellAtColumnIndex:1 rowIndex:2].contentView==nil);
    [grid moveColumnAtIndex:0 toIndex:2]; [grid moveRowAtIndex:2 toIndex:0];
    CHECK("subsequent opposite-direction moves retain empty and populated cell matrix",
          [grid columnAtIndex:2]==c1 && tileAt(grid,k,1,0)&&tileAt(grid,d,2,1)&&tileAt(grid,b,2,2)&&
          [grid cellAtColumnIndex:0 rowIndex:0].contentView==nil);
    BOOL caught=NO;
    @try { [grid moveColumnAtIndex:0 toIndex:3]; }
    @catch(NSException *x) { caught=[x.name isEqualToString:NSRangeException]; }
    CHECK("invalid destination is rejected before partial matrix mutation",caught && grid.numberOfColumns==3 &&
          [grid columnAtIndex:2]==c1 && tileAt(grid,k,1,0));
    NSGridView *fresh=[NSGridView gridViewWithNumberOfColumns:0 rows:0];
    [fresh insertColumnAtIndex:0 withViews:@[tile(),tile()]];
    CHECK("insertion into empty grid creates all required row cells",
          fresh.numberOfRows==2 && fresh.numberOfColumns==1 &&
          [fresh cellAtColumnIndex:0 rowIndex:0].contentView!=nil && [fresh cellAtColumnIndex:0 rowIndex:1].contentView!=nil);
    puts("GRID VIEW MUTATION OK"); return 0;
} }
